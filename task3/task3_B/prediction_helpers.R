# Settings (reference borough: BRONX).
boroughs <- c("BRONX", "MANHATTAN", "BROOKLYN", "QUEENS", "STATEN ISLAND")
tz_ny <- "America/New_York"
at_midnight <- function(day) as.POSIXct(as.character(day), tz = tz_ny)

default_settings <- function() list(
  seed = 2026L, ntree = 500L, rf_mtry = 2L, rf_nodesize = 20L,
  origin = as.Date("2025-10-01"), season_end = as.Date("2026-05-31"),
  months = as.Date(c("2026-02-01", "2026-03-01", "2026-04-01", "2026-05-01")),
  selection_cutoff = at_midnight("2026-02-01"),
  old_as_of = at_midnight("2026-06-01"),
  new_start = as.Date("2026-10-01"),
  # Observation cutoff.
  new_as_of = at_midnight("2026-11-11")
)

make_output <- function(path) {
  dir.create(file.path(path, "results"), recursive = TRUE, showWarnings = FALSE)
  dir.create(file.path(path, "figures"), recursive = TRUE, showWarnings = FALSE)
}

write_result <- function(x, name) {
  write.csv(x, file.path(out, "results", paste0(name, ".csv")),
            row.names = FALSE, fileEncoding = "UTF-8", na = "")
}

label_known <- function(d, cutoff) {
  d$created_date < cutoff & (d$mature_at <= cutoff |
    (!is.na(d$closed_date) & d$closed_date <= cutoff))
}

# Prepare data with known 72-hour outcomes.
prepare_data <- function(raw, daily, weather, as_of, start = cfg$origin,
                         end = cfg$season_end, season_start = cfg$origin,
                         mature_only = TRUE) {
  d <- as.data.frame(raw)
  d$created_day <- as.Date(d$created_date, tz = tz_ny)
  d <- d[d$created_day >= start & d$created_day <= end, ]
  n_initial <- nrow(d)

  d$borough <- factor(d$borough, levels = boroughs)
  d$dow <- factor(as.integer(format(d$created_day, "%u")), levels = 1:7,
                  labels = c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"))
  # Days since season start.
  d$day_index <- as.integer(d$created_day - season_start)

  keys <- paste(daily$borough, daily$created_day)
  idx <- match(paste(d$borough, d$created_day), keys)
  d$n_lag1 <- daily$n_lag1[idx]
  d$city_n_lag7_mean <- daily$city_n_lag7_mean[idx]
  d$log_n_lag1 <- log1p(d$n_lag1)
  d$log_city_n_lag7_mean <- log1p(d$city_n_lag7_mean)
  # Same-day mean temperature (F).
  d$temp_mean <- weather$temp_mean[match(d$created_day, weather$date)]

  d$mature_at <- d$created_date + 72 * 3600  # Elapsed hours.
  elapsed <- as.numeric(difftime(d$closed_date, d$created_date, units = "hours"))
  observed <- !is.na(d$closed_date) & d$closed_date <= as_of
  d$closed_3d <- as.integer(observed & !is.na(elapsed) & elapsed <= 72)
  d$time72 <- ifelse(d$closed_3d == 1L, elapsed, 72)

  mature <- label_known(d, as_of)
  eligible <- if (mature_only) mature else d$created_date < as_of
  available <- complete.cases(d[c("borough", "dow", "day_index", "temp_mean",
                                  "n_lag1", "city_n_lag7_mean")])
  audit <- data.frame(n_initial = n_initial, n_immature = sum(!mature),
    n_missing_predictors_after_maturity = sum(mature & !available),
    n_used = sum(eligible & available), as_of = format(as_of, tz = tz_ny))
  d <- d[eligible & available, ]
  rownames(d) <- NULL
  attr(d, "audit") <- audit
  d
}

load_old_data <- function(as_of = cfg$old_as_of, mature_only = TRUE) prepare_data(readRDS("shared_data/complaints_full.rds"),
  readRDS("shared_data/daily_counts.rds"), readRDS("shared_data/weather_daily.rds"), as_of,
  mature_only = mature_only)

predictor_names <- function(model) c("borough", "dow", "day_index", "temp_mean",
  if (model == "RF") c("n_lag1", "city_n_lag7_mean") else c("log_n_lag1", "log_city_n_lag7_mean"))

# Borough indicators by period.
cox_rows <- function(d, period) {
  for (j in seq_along(boroughs[-1])) {
    d[[paste0("b", j, "_early")]] <- as.integer(d$borough == boroughs[j + 1] & period == 1L)
    d[[paste0("b", j, "_late")]] <- as.integer(d$borough == boroughs[j + 1] & period == 2L)
  }
  d
}

fit_model <- function(model, train, cutoff, seed = cfg$seed, mature_only = TRUE) {
  # Reconstruct outcomes using only follow-up known at this fit's cutoff.
  keep <- if (mature_only) label_known(train, cutoff) else train$created_date < cutoff
  train <- train[keep, ]
  elapsed <- as.numeric(difftime(train$closed_date, train$created_date, units = "hours"))
  observed <- !is.na(train$closed_date) & train$closed_date <= cutoff
  train$closed_3d <- as.integer(observed & !is.na(elapsed) & elapsed <= 72)
  followup <- pmin(72, as.numeric(difftime(cutoff, train$created_date, units = "hours")))
  train$time72 <- ifelse(train$closed_3d == 1L, elapsed, followup)
  set.seed(seed)
  f <- reformulate(predictor_names(model), response = "closed_3d", env = baseenv())

  if (model == "RF") {
    train$closed_3d <- factor(train$closed_3d, levels = 0:1)
    return(ranger::ranger(f, data = train, probability = TRUE, num.trees = cfg$ntree,
      mtry = cfg$rf_mtry, min.node.size = cfg$rf_nodesize, replace = TRUE,
      seed = seed, num.threads = 2, na.action = "na.fail"))
  }

  if (model == "Logistic") {
    fit <- glm(f, data = train, family = binomial(), na.action = na.fail)
    return(fit)
  }

  # Split follow-up at 24 hours.
  early <- cox_rows(train, 1L)
  early$tstart <- 0
  early$tstop <- pmin(early$time72, 24)
  early$event_split <- as.integer(early$closed_3d == 1 & early$time72 <= 24)

  late <- cox_rows(train[train$time72 > 24, ], 2L)
  late$tstart <- 24
  late$tstop <- late$time72
  late$event_split <- late$closed_3d
  long <- rbind(early, late)

  terms <- c(setdiff(predictor_names(model), "borough"),
             as.vector(outer(paste0("b", 1:4), c("_early", "_late"), paste0)))
  f <- reformulate(terms, response = "survival::Surv(tstart, tstop, event_split)", env = baseenv())
  fit <- survival::coxph(f, data = long, ties = "efron", na.action = na.fail, x = TRUE,
                        control = survival::coxph.control(iter.max = 50))

  # Match centering with prediction.
  bh <- survival::basehaz(fit, centered = TRUE)
  hazard_at <- function(t) if (any(bh$time <= t)) tail(bh$hazard[bh$time <= t], 1) else 0
  list(fit = fit, H24 = hazard_at(24), H72 = hazard_at(72))
}

predict_probability <- function(fit, d, model) {
  if (model == "RF") p <- predict(fit, data = d)$predictions[, "1"]
  else if (model == "Logistic") p <- predict(fit, newdata = d, type = "response")
  else {
    lp1 <- predict(fit$fit, newdata = cox_rows(d, 1L), type = "lp", reference = "sample")
    lp2 <- predict(fit$fit, newdata = cox_rows(d, 2L), type = "lp", reference = "sample")
    H <- exp(lp1) * fit$H24 + exp(lp2) * (fit$H72 - fit$H24)
    p <- -expm1(-H)
  }

  as.numeric(p)
}

prediction_rows <- function(d, p, label) data.frame(
  unique_key = d$unique_key, borough = d$borough, created_day = d$created_day,
  test_month = format(d$created_day, "%Y-%m"), closed_3d = d$closed_3d,
  model = label, predicted = p)

# Monthly rolling predictions.
rolling <- function(d, model) {
  predictions <- logs <- list()

  for (i in seq_along(cfg$months)) {
    start <- cfg$months[i]
    end <- seq(start, by = "month", length.out = 2)[2]
    cutoff <- at_midnight(start)
    train <- d[label_known(d, cutoff), ]
    test <- d[d$created_day >= start & d$created_day < end, ]

    fit <- fit_model(model, train, cutoff, cfg$seed + i)
    if (i == 1L) first_fit <- fit  # Fixed-model comparison.
    predictions[[i]] <- prediction_rows(test, predict_probability(fit, test, model), model)

    logs[[i]] <- data.frame(model = model, test_month = format(start, "%Y-%m"),
      cutoff = format(cutoff, tz = tz_ny), train_start = min(train$created_day),
      train_end = max(train$created_day), n_train = nrow(train), n_test = nrow(test))
  }

  list(pred = do.call(rbind, predictions), first_fit = first_fit,
       training_log = do.call(rbind, logs))
}

# Evaluation and export. BCE = binary cross entropy.
bce <- function(y, p) {
  p <- pmin(pmax(p, 1e-12), 1 - 1e-12)
  -mean(y * log(p) + (1 - y) * log1p(-p))
}

metrics <- function(pred, groups = "model") {
  parts <- split(pred, interaction(pred[groups], drop = TRUE, lex.order = TRUE))
  result <- do.call(rbind, lapply(parts, function(z) {
    y <- z$closed_3d
    p <- z$predicted
    positive <- p >= .5
    n1 <- sum(y == 1)
    n0 <- sum(y == 0)

    # Rank-based AUC; ties count as half.
    auc <- if (n1 > 0 && n0 > 0) (sum(rank(p)[y == 1]) - n1 * (n1 + 1) / 2) / (as.double(n1) * n0) else NA_real_

    cbind(z[1, groups, drop = FALSE], data.frame(n = nrow(z),
      actual_rate = mean(y), predicted_rate = mean(p), BCE = bce(y, p),
      Brier = mean((p - y)^2), AUC = auc, Accuracy = mean(positive == y),
      Sensitivity = if (n1 > 0) mean(positive[y == 1]) else NA_real_,
      Specificity = if (n0 > 0) mean(!positive[y == 0]) else NA_real_))
  }))

  rownames(result) <- NULL
  result
}

summarize_metrics <- function(pred) {
  groups <- list(overall = "model", by_month = c("model", "test_month"),
    by_borough = c("model", "borough"), by_month_borough = c("model", "test_month", "borough"))
  lapply(groups, function(group) metrics(pred, group))
}

export_metrics <- function(pred, prefix = "", stats = summarize_metrics(pred)) {
  write_result(pred, paste0(prefix, "predictions_test"))
  for (name in names(stats)) write_result(stats[[name]], paste0(prefix, "metrics_", name))
  stats
}
