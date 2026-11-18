.libPaths(c(".R-library", .libPaths()))
source("task3/task3_B/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_B/plot_helpers.R", encoding = "UTF-8")
comparison <- readRDS("task3/task3_B/model_comparison/experiment_A/model_comparison.rds")
cfg <- comparison$cfg
out <- "task3/task3_B/new_season"
make_output(out)

# The cached data have no retrieval timestamp. Use the explicit observation
# cutoff, not the last creation date or the snapshot filename.
new_as_of <- cfg$new_as_of
label_snapshot <- function(raw, as_of, start, end) {
  d <- as.data.frame(raw)
  d$created_day <- as.Date(d$created_date, tz = tz_ny)
  d <- d[d$created_day >= start & d$created_day <= end &
           d$created_date < as_of, ]
  elapsed <- as.numeric(difftime(d$closed_date, d$created_date, units = "hours"))
  closed <- !is.na(d$closed_date) & d$closed_date <= as_of
  within72 <- closed & !is.na(elapsed) & elapsed >= 0 & elapsed <= 72
  mature <- d$created_date + 72 * 3600 <= as_of
  d$closed_3d <- ifelse(within72, 1L, ifelse(mature, 0L, NA_integer_))
  d
}

raw <- readRDS("task3/shared_data/new_season_complaints.rds")
daily <- readRDS("task3/shared_data/new_season_daily_counts.rds")
weather <- readRDS("task3/shared_data/new_season_weather.rds")
new_end <- min(as.Date(new_as_of, tz = tz_ny) - 1L, max(daily$created_day), max(weather$date))
new_labels <- label_snapshot(raw, new_as_of, cfg$new_start, new_end)
old_raw <- readRDS("shared_data/complaints_full.rds")
old_labels <- label_snapshot(old_raw, cfg$old_as_of, cfg$origin, cfg$season_end)

# Preserve shared helpers and all other tasks; explicitly apply snapshot labels here.
prepare_season <- function(labels, daily, weather, cutoff, start, end) {
  d <- prepare_data(labels, daily, weather, cutoff, start = start, end = end,
                    season_start = start, mature_only = FALSE)
  d$closed_3d <- labels$closed_3d[match(d$unique_key, labels$unique_key)]
  d[!is.na(d$closed_3d), ]
}
d <- prepare_season(new_labels, daily, weather, new_as_of, cfg$new_start, new_end)
train <- prepare_season(old_labels, readRDS("shared_data/daily_counts.rds"),
  readRDS("shared_data/weather_daily.rds"), cfg$old_as_of, cfg$origin, cfg$season_end)

# One baseline: last season's same calendar month and borough, with no new labels.
old_known <- old_labels[!is.na(old_labels$closed_3d), ]
old_known$month <- format(old_known$created_day, "%m")
naive <- aggregate(closed_3d ~ month + borough, old_known, mean)
names(naive)[3] <- "predicted"
naive_p <- naive$predicted[match(paste(format(d$created_day, "%m"), d$borough),
                                paste(naive$month, naive$borough))]
write_result(naive, "seasonal_naive_rates")

# Reuse the original fixed January Logistic without changing its coefficients.
stopifnot(comparison$best_model == "Logistic")
short_fit <- comparison$selected$first_fit
stopifnot(inherits(short_fit, "glm"), short_fit$family$family == "binomial",
          identical(attr(terms(short_fit), "term.labels"), predictor_names("Logistic")))
# Only the supplementary October-May model is refitted.
long_fit <- fit_model("Logistic", train, cfg$old_as_of)
short_p <- predict_probability(short_fit, d, "Logistic")
long_p <- predict_probability(long_fit, d, "Logistic")
valid <- is.finite(short_p) & is.finite(long_p) & is.finite(naive_p)
write_result(data.frame(n_initial = nrow(new_labels),
  n_unknown_72h = sum(is.na(new_labels$closed_3d)),
  n_missing_predictors = sum(!is.na(new_labels$closed_3d)) - nrow(d),
  n_missing_predictions = sum(!valid), n_used = sum(valid),
  as_of = format(new_as_of, tz = tz_ny), test_end = new_end), "sample_flow")
d <- d[valid, ]
stopifnot(nrow(d) > 0L, !anyNA(d$closed_3d), !anyDuplicated(d$unique_key),
          all(d$day_index == as.integer(d$created_day - cfg$new_start)))
pred <- rbind(prediction_rows(d, short_p[valid], "Logistic Train Oct-Jan"),
              prediction_rows(d, long_p[valid], "Logistic Train Oct-May"),
              prediction_rows(d, naive_p[valid], "Seasonal Naive"))
write_result(data.frame(model = c("Logistic Train Oct-Jan", "Logistic Train Oct-May"),
  train_start = cfg$origin, train_end = c(as.Date("2026-01-31"), cfg$season_end),
  outcome_cutoff = c(format(cfg$selection_cutoff, tz = tz_ny), format(cfg$old_as_of, tz = tz_ny)),
  n_train = c(nobs(short_fit), nobs(long_fit)), refitted = c(FALSE, TRUE)), "training_windows")
keep_metrics <- c("model", "test_month", "n", "actual_rate", "predicted_rate", "BCE", "Brier", "AUC")
stats <- list(overall = metrics(pred), by_month = metrics(pred, c("model", "test_month")))
stats <- lapply(stats, function(x) x[intersect(keep_metrics, names(x))])
export_metrics(pred, stats = stats)
save_figure(monthly_plot(stats$by_month), "metrics_by_month", height = 9)

# Overall monthly outcomes include all known labels, without predictor filtering.
monthly_rates <- function(labels, season) {
  known <- labels[!is.na(labels$closed_3d), ]
  parts <- split(known, format(known$created_day, "%Y-%m"))
  do.call(rbind, lapply(parts, function(z) data.frame(season = season,
    month = format(z$created_day[1], "%m"), calendar_month = format(z$created_day[1], "%Y-%m"),
    n = nrow(z), actual_rate = mean(z$closed_3d))))
}
rates <- rbind(monthly_rates(old_labels, "2025-2026"), monthly_rates(new_labels, "2026-2027"))
rates$month <- factor(rates$month, levels = c("10", "11", "12", "01", "02", "03", "04", "05"))
write_result(rates, "actual_closure_by_month")
p <- ggplot(rates, aes(month, actual_rate, color = season, group = season)) +
  geom_line(linewidth = .8) + geom_point(size = 2) +
  labs(x = "Heating-season month", y = "Actual 72-hour closure rate",
       caption = "Known outcomes only; the latest new-season month is partial.") + theme_deck
save_figure(p, "actual_closure_by_month")

# Match calendar month-days with available model inputs in both seasons.
# The old season lacks September lag history, so October 1-7 are unavailable.
common_days <- intersect(format(train$created_day, "%m-%d"),
                         format(d$created_day, "%m-%d"))
old_shift <- train[format(train$created_day, "%m-%d") %in% common_days, ]
new_shift <- d[format(d$created_day, "%m-%d") %in% common_days, ]
stopifnot(nrow(old_shift) > 0L, nrow(new_shift) > 0L,
          setequal(format(old_shift$created_day, "%m-%d"),
                   format(new_shift$created_day, "%m-%d")))
shift <- rbind(data.frame(season = "2025-2026", old_shift[c("temp_mean", "n_lag1", "city_n_lag7_mean")]),
               data.frame(season = "2026-2027", new_shift[c("temp_mean", "n_lag1", "city_n_lag7_mean")]))
shift_windows <- data.frame(season = c("2025-2026", "2026-2027"),
  start = c(min(old_shift$created_day), min(new_shift$created_day)),
  end = c(max(old_shift$created_day), max(new_shift$created_day)))
variables <- c(temp_mean = "Mean temperature (F)", n_lag1 = "Borough complaints: previous day",
               city_n_lag7_mean = "City complaints: previous 7-day mean")
shift_long <- do.call(rbind, lapply(names(variables), function(v)
  data.frame(season = shift$season, variable = variables[[v]], value = shift[[v]])))
parts <- split(shift_long, interaction(shift_long$season, shift_long$variable, drop = TRUE))
summary <- do.call(rbind, lapply(parts, function(z) data.frame(season = z$season[1],
  start = shift_windows$start[match(z$season[1], shift_windows$season)],
  end = shift_windows$end[match(z$season[1], shift_windows$season)],
  variable = z$variable[1], n_days = length(common_days),
  n = nrow(z), mean = mean(z$value), sd = sd(z$value),
  p25 = unname(quantile(z$value, .25)), median = median(z$value), p75 = unname(quantile(z$value, .75)))))
write_result(summary, "distribution_shift")
p <- ggplot(shift_long, aes(value, color = season)) + stat_ecdf(linewidth = .8) +
  facet_wrap(~ variable, scales = "free_x", ncol = 1) +
  labs(x = NULL, y = "Cumulative proportion",
       caption = paste("Complaint-level model inputs; matched calendar dates:",
         paste(shift_windows$start, "to", shift_windows$end, collapse = " vs. "))) + theme_deck
save_figure(p, "distribution_shift", height = 9)

print(stats$overall)
