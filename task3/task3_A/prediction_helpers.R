# Functions: prepare data for task 3A, fit models, make predictions, expanding window / fixed training and testing, and evaluate predictions. 

boroughs <- c("MANHATTAN", "BRONX", "BROOKLYN", "QUEENS", "STATEN ISLAND")
write_result <- function(x, name) {
  write.csv(x, file.path(out, "results", paste0(name, ".csv")),
            row.names = FALSE, fileEncoding = "UTF-8", na = "")
}


# Supply season_start when loading a new season, including legacy cached data.
prepare_data <- function(raw, season_start = NULL) { 
  d <- as.data.frame(raw)
  if (!is.null(season_start)) {
    d$day_index <- as.integer(d$created_day - as.Date(season_start))
  }
  d$borough <- factor(d$borough, levels = boroughs)

  # Slope change above 50 F, in original Fahrenheit units.
  d$hinge50 <- pmax(d$temp_mean - 50, 0)

  d$log_lag1 <- log1p(d$n_lag1)
  d$log_lag7 <- log1p(d$n_lag7_mean)
  d
}


# setup model predictors and formula
formula_formula <- function(model, recent = FALSE) {
  predictors <- c("borough", "temp_mean", "dow", "day_index")
  if (model == "NB_hinge50") predictors <- c(predictors, "hinge50")
  if (recent) {
    lags <- if (model == "RF") c("n_lag1", "n_lag7_mean") else c("log_lag1", "log_lag7")
    predictors <- c(predictors, lags)
  }
  # Keep saved models independent of the calling stage's workspace.
  reformulate(predictors, response = "n_complaints", env = baseenv())
}


# fit model
fit_model <- function(model, train, recent = FALSE, seed = cfg$seed) {
  set.seed(seed)
  f <- formula_formula(model, recent)
  if (model == "RF") return(randomForest::randomForest(f, data = train,
    ntree = cfg$ntree, mtry = cfg$rf_mtry, nodesize = cfg$rf_nodesize,
    importance = TRUE, na.action = na.fail))
  fit <- MASS::glm.nb(f, data = train, na.action = na.fail, control = glm.control(maxit = 100))
  fit
}


# prediction
prediction_rows <- function(fit, test, label) {
  pred <- if (inherits(fit, "glm")) predict(fit, newdata = test, type = "response") else predict(fit, newdata = test)
  pred <- as.numeric(pred)
  data.frame(borough = test$borough, created_day = test$created_day,
    test_month = format(test$created_day, "%Y-%m"), n_complaints = test$n_complaints,
    model = label, predicted = pred, error = pred - test$n_complaints)
}


# Expanding window training and testing
# fixed: train once without monthly retraining
rolling <- function(d, model, recent = FALSE, train_start = cfg$origin,
                    fixed = FALSE, label = model) {
  predictions <- fits <- training_logs <- list()
  for (i in seq_along(cfg$months)) {
    # start and end for test
    start <- cfg$months[i]
    end <- seq(start, by = "month", length.out = 2)[2] - 1
    # end for train
    cutoff <- if (fixed) cfg$months[1] else start

    train <- d[d$created_day < cutoff & d$created_day >= train_start, ]
    test <- d[d$created_day >= start & d$created_day <= end, ]

    # Fit the fixed strategy once and the monthly strategy once per month; use matching seeds for reproducibility.
    fit <- if (fixed && i > 1) fits[[1]] else fit_model(model, train, recent, cfg$seed + i)
    fits[[i]] <- fit
    predictions[[i]] <- prediction_rows(fit, test, label)
    training_logs[[i]] <- data.frame(model = label, test_month = format(start, "%Y-%m"),
      train_start = min(train$created_day), train_end = max(train$created_day),
      n_train = nrow(train), n_test = nrow(test), recent = recent, fixed = fixed)
  }
  list(pred = do.call(rbind, predictions), fits = fits, training_log = do.call(rbind, training_logs))
}


# evaluate predictions
metrics <- function(pred, groups = "model") {
  parts <- split(pred, interaction(pred[groups], drop = TRUE, lex.order = TRUE))
  ans <- lapply(parts, function(z) cbind(z[1, groups, drop = FALSE],
    data.frame(n = nrow(z), RMSE = sqrt(mean(z$error^2)), MAE = mean(abs(z$error)),
      Bias = mean(z$error), mean_actual = mean(z$n_complaints))))
  result <- do.call(rbind, ans)
  # Percentage WAPE = 100 * sum(abs(error)) / sum(actual).
  # Reuse group means; undefined when the group's total count is zero.
  result$WAPE <- 100 * result$MAE / result$mean_actual
  result$WAPE[result$mean_actual == 0] <- NA_real_
  rownames(result) <- NULL
  result
}
export_metrics <- function(pred, prefix) {
  write_result(pred, paste0(prefix, "predictions_test"))
  save_metrics <- function(groups, filename) {
    result <- metrics(pred, groups)
    write_result(result, paste0(prefix, "metrics_", filename))
    result
  }
  # Compute each table once; export and return that same table.
  invisible(list(
  errors = save_metrics("model", "overall"),  # Overall errors for model selection
  monthly_errors = save_metrics(c("model", "test_month"), "by_month"),  # Performance across months
  borough_errors = save_metrics(c("model", "borough"), "by_borough"),  # Performance across boroughs
  monthly_borough_errors = save_metrics(c("model", "test_month", "borough"), "by_month_borough")  # Identify errors by month and borough
  ))
}

