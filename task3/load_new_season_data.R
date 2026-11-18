# Load packages (run from the project root)
.libPaths(c(".R-library", .libPaths()))
library(dplyr)
library(tidyr)
library(readr)
library(stringr)
library(lubridate)

options(scipen = 999)
options(timeout = max(300, getOption("timeout")))

# Settings
START_DATE    <- as.Date("2026-09-24")  # Seven days of lag history
SEASON_START  <- as.Date("2026-10-01")
TZ_NY         <- "America/New_York"
REQUESTED_END <- as.Date("2026-11-10")  # Fixed analysis cutoff
BOROUGHS      <- c("BRONX", "BROOKLYN", "MANHATTAN", "QUEENS", "STATEN ISLAND")

raw_dir    <- "task3/data"
shared_dir <- "task3/shared_data"
dir.create(raw_dir, showWarnings = FALSE)
dir.create(shared_dir, showWarnings = FALSE)
stopifnot(REQUESTED_END >= SEASON_START)

# Download 311 data if not cached
snapshot_path <- file.path(raw_dir, paste0("new_season_snapshot_", REQUESTED_END, ".rds"))

# Reuse an existing snapshot covering the cutoff; downstream filtering enforces it.
if (!file.exists(snapshot_path)) {
  cached_paths <- sort(list.files(raw_dir, pattern = "^new_season_snapshot_.*\\.rds$", full.names = TRUE))
  for (cached_path in cached_paths) {
    cached <- readRDS(cached_path)
    if (cached$end_date >= REQUESTED_END) {
      snapshot_path <- cached_path
      break
    }
  }
}

if (!file.exists(snapshot_path)) {
  base <- "https://data.cityofnewyork.us/resource/erm2-nwe9.csv"
  enc <- function(x) URLencode(x, reserved = TRUE)
  scope <- "agency='HPD' AND complaint_type='HEAT/HOT WATER'"

  # Exclude today and the latest source day, which may be incomplete.
  latest_url <- paste0(base, "?$select=", enc("max(created_date) AS latest"),
                       "&$where=", enc(scope))
  latest <- read_csv(latest_url, col_types = cols(.default = "c"))
  END_DATE <- min(REQUESTED_END, as.Date(substr(latest$latest[1], 1, 10)) - 1)
  stopifnot(!is.na(END_DATE), END_DATE >= SEASON_START)

  select <- "unique_key,created_date,closed_date,agency,complaint_type,borough,status"
  where <- paste0(scope, sprintf(
    " AND created_date >= '%sT00:00:00' AND created_date < '%sT00:00:00'",
    START_DATE, END_DATE + 1
  ))
  page_size <- 50000
  pages <- list()
  offset <- 0

  repeat {
    url <- paste0(base, "?$select=", enc(select), "&$where=", enc(where),
                  "&$order=unique_key&$limit=", page_size, "&$offset=", offset)
    df <- read_csv(url, col_types = cols(.default = "c"), progress = FALSE)
    stopifnot(all(strsplit(select, ",", fixed = TRUE)[[1]] %in% names(df)))
    pages[[length(pages) + 1]] <- df
    message("Downloaded rows: ", offset + nrow(df))
    if (nrow(df) < page_size) break
    offset <- offset + page_size
  }
  saveRDS(list(raw = bind_rows(pages), end_date = END_DATE), snapshot_path)
}

snapshot <- readRDS(snapshot_path)
raw <- snapshot$raw
END_DATE <- min(snapshot$end_date, REQUESTED_END)
cat("Raw rows:", nrow(raw), "\n")

# Missing source days must not become zero-complaint days.
raw_days <- as.Date(substr(raw$created_date, 1, 10))
stopifnot(all(seq(START_DATE, END_DATE, by = "day") %in% raw_days))

# Clean dates, remove duplicates and invalid records
d <- raw %>%
  mutate(
    created_date = ymd_hms(created_date, tz = TZ_NY),
    closed_date  = ymd_hms(closed_date, tz = TZ_NY),
    borough      = str_to_upper(str_trim(borough)),
    status       = str_to_title(status),
    created_day  = as.Date(created_date, tz = TZ_NY)
  ) %>%
  distinct(unique_key, .keep_all = TRUE) %>%
  filter(
    !is.na(created_date),
    borough %in% BOROUGHS,
    is.na(closed_date) | closed_date > created_date,
    created_day >= START_DATE, created_day <= END_DATE
  )

# Load daily weather for Central Park
weather_path <- file.path(raw_dir, paste0("weather_new_season_", START_DATE, "_", END_DATE, ".csv"))

if (!file.exists(weather_path)) {
  w_url <- paste0(
    "https://archive-api.open-meteo.com/v1/archive",
    "?latitude=40.7794&longitude=-73.9632",
    "&start_date=", START_DATE, "&end_date=", END_DATE,
    "&daily=temperature_2m_mean,temperature_2m_min,temperature_2m_max,precipitation_sum",
    "&temperature_unit=fahrenheit&precipitation_unit=inch",
    "&timezone=America%2FNew_York&format=csv"
  )
  # Download separately so R's timeout applies instead of readr's URL connection.
  # Cache only a successfully parsed response; interrupted downloads stay temporary.
  download_weather <- function(url, cache_path, attempts = 3L) {
    temp_path <- tempfile(fileext = ".csv")
    on.exit(unlink(temp_path), add = TRUE)
    required <- c("time", "temperature_2m_mean", "temperature_2m_min",
                  "temperature_2m_max", "precipitation_sum")
    for (attempt in seq_len(attempts)) {
      result <- tryCatch({
        status <- download.file(url, temp_path, method = "libcurl",
                                mode = "wb", quiet = TRUE)
        if (status != 0L) stop("Weather download failed.")
        downloaded <- read_csv(temp_path, skip = 3, show_col_types = FALSE)
        columns <- sub(" \\(.*\\)$", "", names(downloaded))
        if (nrow(downloaded) == 0L || !all(required %in% columns)) {
          stop("Weather response is empty or missing required columns.")
        }
        downloaded
      }, error = function(e) e)
      if (!inherits(result, "error")) {
        write_csv(result, cache_path)
        return(invisible(NULL))
      }
      message("Weather download attempt ", attempt, "/", attempts,
              " failed: ", conditionMessage(result))
      if (attempt < attempts) Sys.sleep(2 * attempt)
    }
    stop("Unable to download weather after ", attempts,
         " attempts. The 311 snapshot is cached; rerun this script to retry.\n",
         "Last error: ", conditionMessage(result), call. = FALSE)
  }
  download_weather(w_url, weather_path)
}

weather_raw <- read_csv(weather_path, show_col_types = FALSE)
names(weather_raw) <- sub(" \\(.*\\)$", "", names(weather_raw))
weather <- weather_raw %>%
  transmute(
    date      = as.Date(time),
    temp_mean = temperature_2m_mean,  # Fahrenheit
    temp_min  = temperature_2m_min,
    temp_max  = temperature_2m_max,
    precip    = precipitation_sum   # Inches
  ) %>%
  filter(if_all(c(temp_mean, temp_min, temp_max, precip), is.finite))

# Weather may lag: trim trailing days and require a continuous calendar.
stopifnot(nrow(weather) > 0, !anyDuplicated(weather$date))
END_DATE <- min(END_DATE, max(weather$date))
stopifnot(END_DATE >= SEASON_START,
          all(seq(START_DATE, END_DATE, by = "day") %in% weather$date))
weather <- weather %>% filter(date >= START_DATE, date <= END_DATE)
d <- d %>% filter(created_day <= END_DATE)
cat("Clean rows:", nrow(d), " Complete through:", as.character(END_DATE), "\n")

# Daily counts and lags from all cleaned complaints
lag_mean <- function(x, k = 7) {
  # Previous k days, excluding today
  vapply(seq_along(x),
         function(i) if (i <= k) NA_real_ else mean(x[(i - k):(i - 1)]),
         numeric(1))
}

daily_counts <- d %>%
  count(borough, created_day, name = "n_complaints") %>%
  complete(borough = BOROUGHS,
           created_day = seq(START_DATE, END_DATE, by = "day"),
           fill = list(n_complaints = 0L)) %>%
  arrange(borough, created_day) %>%
  group_by(borough) %>%
  mutate(n_lag1      = dplyr::lag(n_complaints, 1),
         n_lag7_mean = lag_mean(n_complaints, 7)) %>%
  ungroup()

city_daily <- daily_counts %>%
  group_by(created_day) %>%
  summarise(city_n = sum(n_complaints), .groups = "drop") %>%
  arrange(created_day) %>%
  mutate(city_n_lag1      = dplyr::lag(city_n, 1),
         city_n_lag7_mean = lag_mean(city_n, 7)) %>%
  select(-city_n)

dow_labels <- c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
daily_counts <- daily_counts %>%
  left_join(city_daily, by = "created_day") %>%
  left_join(weather, by = c("created_day" = "date")) %>%
  mutate(
    borough   = factor(borough, levels = BOROUGHS),
    dow       = factor(wday(created_day, week_start = 1), levels = 1:7, labels = dow_labels),
    # Days since this heating season began; lag-history dates are negative.
    day_index = as.integer(created_day - SEASON_START),
    split     = if_else(created_day < SEASON_START, "lag_history", "new_season")
  )
attr(daily_counts, "complete_through") <- END_DATE
stopifnot(!anyNA(daily_counts$temp_mean),
          !anyNA(daily_counts$n_lag7_mean[daily_counts$created_day >= SEASON_START]))

# Save CSV and RDS files
complaints <- d %>% left_join(weather, by = c("created_day" = "date"))

save_both <- function(df, name) {
  saveRDS(df, file.path(shared_dir, paste0(name, ".rds")))
  df <- df %>% mutate(across(where(is.POSIXct), ~ format(.x, "%Y-%m-%d %H:%M:%S", tz = TZ_NY)))
  write_csv(df, file.path(shared_dir, paste0(name, ".csv")), na = "")
}

save_both(daily_counts, "new_season_daily_counts")
save_both(complaints,   "new_season_complaints")
save_both(weather,      "new_season_weather")
cat("\nFiles written to", shared_dir, "\n")
