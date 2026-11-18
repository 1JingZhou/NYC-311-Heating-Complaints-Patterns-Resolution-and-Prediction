# Load packages
.libPaths(c(".R-library", .libPaths()))
library(tidyverse)
library(lubridate)

options(scipen = 999)
options(timeout = max(300, getOption("timeout")))

# Settings (fields needed)
START_DATE    <- as.Date("2025-10-01")
SEASON_START  <- as.Date("2025-10-01")  # Origin for within-season elapsed days
END_DATE      <- as.Date("2026-05-31")
TZ_NY         <- "America/New_York"
SNAPSHOT_TIME <- ymd_hms("2026-10-30 00:00:00", tz = TZ_NY)
BOROUGHS      <- c("BRONX", "BROOKLYN", "MANHATTAN", "QUEENS", "STATEN ISLAND")

dir.create("data",        showWarnings = FALSE)
dir.create("shared_data", showWarnings = FALSE)

# Download 311 data if not cached
raw_path <- "data/311_heat_raw_snapshot.csv"

if (!file.exists(raw_path)) {
  base   <- "https://data.cityofnewyork.us/resource/erm2-nwe9.csv"
  select <- "unique_key,created_date,closed_date,agency,complaint_type,borough,status"
  where  <- sprintf(
    "agency='HPD' AND complaint_type='HEAT/HOT WATER' AND created_date >= '%sT00:00:00' AND created_date < '%sT00:00:00'",
    START_DATE, END_DATE + 1
  )
  enc  <- function(x) URLencode(x, reserved = TRUE)
  page <- 50000
  page_dir <- file.path("data", paste0("311_pages_", START_DATE, "_", END_DATE))
  dir.create(page_dir, showWarnings = FALSE)

  fetch_page <- function(offset) {
    cache <- file.path(page_dir, paste0("offset_", offset, ".rds"))
    if (file.exists(cache)) return(readRDS(cache))
    url <- paste0(base,
                  "?$select=", enc(select),
                  "&$where=",  enc(where),
                  "&$order=unique_key",
                  "&$limit=",  format(page,   scientific = FALSE),
                  "&$offset=", format(offset, scientific = FALSE))
    result <- read_csv(url, col_types = cols(.default = "c"), progress = FALSE)
    stopifnot(all(strsplit(select, ",", fixed = TRUE)[[1]] %in% names(result)))
    saveRDS(result, cache)
    result
  }

  pages  <- list()
  offset <- 0
  repeat {
    df <- fetch_page(offset)
    pages[[length(pages) + 1]] <- df
    message("downloaded rows: ", offset + nrow(df))
    if (nrow(df) < page) break
    offset <- offset + page
  }
  write_csv(bind_rows(pages), raw_path)
}

raw <- read_csv(raw_path, col_types = cols(.default = "c"), show_col_types = FALSE)
cat("Raw rows:", nrow(raw), "\n")

# Clean dates, remove duplicates and invalid records
d <- raw %>%
  mutate(
    created_date = ymd_hms(created_date, tz = TZ_NY),
    closed_date  = ymd_hms(closed_date,  tz = TZ_NY),
    borough      = str_to_upper(str_trim(borough)),
    status       = str_to_title(status)
  )

n_raw <- nrow(d)

d <- d %>% distinct(unique_key, .keep_all = TRUE)
n_dedup <- nrow(d)

d <- d %>% filter(!is.na(created_date))
n_created <- nrow(d)

d <- d %>% filter(borough %in% BOROUGHS)
n_borough <- nrow(d)

d <- d %>% filter(is.na(closed_date) | closed_date >= created_date)
n_order <- nrow(d)

d <- d %>% filter(is.na(closed_date) | closed_date > created_date)
n_zero <- nrow(d)

d <- d %>% filter(as.Date(created_date, tz = TZ_NY) >= START_DATE,
                  as.Date(created_date, tz = TZ_NY) <= END_DATE)
n_final <- nrow(d)

cleaning_log <- tibble(
  step = c("Raw download",
           "Drop duplicate unique_key",
           "Drop missing created_date",
           "Drop missing/unspecified borough",
           "Drop closed_date earlier than created_date",
           "Drop zero-duration requests",
           "Keep created date within study window"),
  rows_remaining = c(n_raw, n_dedup, n_created, n_borough, n_order, n_zero, n_final)
) %>%
  mutate(rows_removed = lag(rows_remaining, default = first(rows_remaining)) - rows_remaining)

print(cleaning_log)

# Create outcome and time variables
dow_labels <- c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

d <- d %>%
  mutate(
    created_day = as.Date(created_date, tz = TZ_NY),
    event       = as.integer(!is.na(closed_date)),  # 1 = closed, 0 = censored
    end_time    = if_else(event == 1L, closed_date, SNAPSHOT_TIME),  # Open requests followed until snapshot
    time_hours  = as.numeric(difftime(end_time, created_date, units = "hours")),
    time_days   = time_hours / 24,
    log_time    = if_else(event == 1L, log(time_hours), NA_real_),
    closed_3d   = case_when(
      event == 1L & time_days <= 3 ~ 1L,
      time_days > 3                ~ 0L,
      TRUE                         ~ NA_integer_
    ),
    borough     = factor(borough, levels = BOROUGHS),
    dow         = factor(wday(created_day, week_start = 1), levels = 1:7, labels = dow_labels),
    day_index   = as.integer(created_day - SEASON_START)
  )

cat("\nStill open at snapshot:", sum(d$event == 0),
    sprintf("(%.1f%%)\n", 100 * mean(d$event == 0)))
cat("Closing time in hours (closed requests):\n")
print(summary(d$time_hours[d$event == 1]))

# Load daily weather for Central Park
weather_path <- "data/weather_daily.csv"

if (!file.exists(weather_path)) {
  w_url <- paste0(
    "https://archive-api.open-meteo.com/v1/archive",
    "?latitude=40.7794&longitude=-73.9632",
    "&start_date=", START_DATE, "&end_date=", END_DATE,
    "&daily=temperature_2m_mean,temperature_2m_min,temperature_2m_max,precipitation_sum",
    "&temperature_unit=fahrenheit&precipitation_unit=inch",
    "&timezone=America%2FNew_York&format=csv"
  )
  # Skip weather metadata
  write_csv(read_csv(w_url, skip = 3, show_col_types = FALSE), weather_path)
}

weather_raw <- read_csv(weather_path, show_col_types = FALSE)
names(weather_raw) <- sub(" \\(.*\\)$", "", names(weather_raw))

weather <- weather_raw %>%
  transmute(
    date      = as.Date(time),
    temp_mean = temperature_2m_mean,  # Fahrenheit
    temp_min  = temperature_2m_min,
    temp_max  = temperature_2m_max,
    precip    = precipitation_sum  # Inches
  )

cat("\nWeather days:", nrow(weather), " missing values:", sum(is.na(weather)), "\n")

# Merge weather with all cleaned complaints
complaints_full <- d %>%
  left_join(weather, by = c("created_day" = "date")) %>%
  arrange(created_date, unique_key) %>%
  select(unique_key, created_date, closed_date, created_day, borough, status,
         event, time_hours, time_days, log_time, closed_3d,
         dow, day_index, temp_mean, temp_min, temp_max, precip)

stopifnot(!anyNA(complaints_full$temp_mean))

# Daily counts and lags from all cleaned complaints
lag_mean <- function(x, k = 7) {
  # Previous k days, excluding today
  vapply(seq_along(x),
         function(i) if (i <= k) NA_real_ else mean(x[(i - k):(i - 1)]),
         numeric(1))
}

daily_counts <- d %>%
  count(borough, created_day, name = "n_complaints") %>%
  complete(borough,
           created_day = seq(START_DATE, END_DATE, by = "day"),
           fill = list(n_complaints = 0L)) %>%
  arrange(borough, created_day) %>%
  group_by(borough) %>%
  mutate(n_lag1       = dplyr::lag(n_complaints, 1),
         n_lag7_mean  = lag_mean(n_complaints, 7)) %>%
  ungroup()

city_daily <- daily_counts %>%
  group_by(created_day) %>%
  summarise(city_n = sum(n_complaints), .groups = "drop") %>%
  arrange(created_day) %>%
  mutate(city_n_lag1      = dplyr::lag(city_n, 1),
         city_n_lag7_mean = lag_mean(city_n, 7)) %>%
  select(-city_n)

daily_counts <- daily_counts %>%
  left_join(city_daily, by = "created_day") %>%
  left_join(weather, by = c("created_day" = "date")) %>%
  mutate(
    dow       = factor(wday(created_day, week_start = 1), levels = 1:7, labels = dow_labels),
    day_index = as.integer(created_day - SEASON_START)
  )

# Variable descriptions
data_dictionary <- tribble(
  ~dataset,             ~variable,         ~description,
  "complaints_full",       "unique_key",      "311 request ID",
  "complaints_full",       "created_date",    "Request creation time (New York local time)",
  "complaints_full",       "closed_date",     "Request closing time (New York local time); empty if still open at snapshot",
  "complaints_full",       "created_day",     "Calendar date of created_date",
  "complaints_full",       "borough",         "BRONX, BROOKLYN, MANHATTAN, QUEENS, STATEN ISLAND",
  "complaints_full",       "status",          "Request status at snapshot (Closed or Open)",
  "complaints_full",       "event",           "1 = closed (event observed), 0 = still open at snapshot (right-censored)",
  "complaints_full",       "time_hours",      "Hours from creation to closing; for open requests, hours from creation to snapshot (2026-10-30)",
  "complaints_full",       "time_days",       "time_hours / 24",
  "complaints_full",       "log_time",        "log(time_hours) for closed requests; empty for open requests",
  "complaints_full",       "closed_3d",       "Task 3B label: 1 = closed within 3 days, 0 = not",
  "complaints_full",       "dow",             "Day of week of creation (Mon-Sun)",
  "complaints_full",       "day_index",       "Days since the current heating season began (Oct 1 = 0; resets each season)",
  "complaints_full",       "temp_mean",       "Daily mean temperature (deg F), Central Park, Open-Meteo (model-based)",
  "complaints_full",       "temp_min",        "Daily minimum temperature (deg F)",
  "complaints_full",       "temp_max",        "Daily maximum temperature (deg F)",
  "complaints_full",       "precip",          "Daily precipitation (inches)",
  "daily_counts",       "borough",         "Borough",
  "daily_counts",       "created_day",     "Calendar date",
  "daily_counts",       "n_complaints",    "Number of complaints in that borough on that day (0 if none)",
  "daily_counts",       "n_lag1",          "Same borough, previous day count (empty on the first day)",
  "daily_counts",       "n_lag7_mean",     "Same borough, mean count of the previous 7 days (empty for the first 7 days)",
  "daily_counts",       "city_n_lag1",     "Citywide count on the previous day",
  "daily_counts",       "city_n_lag7_mean","Citywide mean count of the previous 7 days",
  "daily_counts",       "temp_mean, temp_min, temp_max, precip", "Same-day weather (same as above)",
  "daily_counts",       "dow, day_index", "Same definitions as above"
)

# Save CSV and RDS files
# Keep New York local time in CSV exports
fmt_dt <- function(df) {
  df %>% mutate(across(where(is.POSIXct), ~ format(.x, "%Y-%m-%d %H:%M:%S", tz = TZ_NY)))
}

save_both <- function(df, name) {
  saveRDS(df, file.path("shared_data", paste0(name, ".rds")))
  write_csv(fmt_dt(df), file.path("shared_data", paste0(name, ".csv")), na = "")
}

save_both(daily_counts,      "daily_counts")
save_both(complaints_full,   "complaints_full")
save_both(weather,           "weather_daily")
write_csv(data_dictionary,   "shared_data/data_dictionary.csv")
write_csv(cleaning_log,      "shared_data/cleaning_log.csv")

# Summarize borough shares
cat("\nBorough shares:\n")
print(daily_counts %>%
        group_by(borough) %>%
        summarise(total = sum(n_complaints), .groups = "drop") %>%
        mutate(share = round(total / sum(total), 4)))

cat("\nFiles written to shared_data/:\n")
print(list.files("shared_data"))
