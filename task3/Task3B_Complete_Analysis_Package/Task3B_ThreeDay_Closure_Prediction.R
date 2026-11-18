options(stringsAsFactors = FALSE)
set.seed(2026)

required_packages <- c("glmnet", "ranger", "pROC")
missing_packages <- required_packages[!vapply(required_packages, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing_packages) > 0) {
  install.packages(missing_packages, repos = "https://cloud.r-project.org")
}
for (pkg in required_packages) {
  if (!requireNamespace(pkg, quietly = TRUE)) stop(paste("Package not available:", pkg))
}

args <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(args) > 0) args[1] else getwd()
out_dir <- file.path(data_dir, "Task3B_Results")
if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)

cat("\n========== TASK 3B: THREE-DAY CLOSURE PREDICTION ==========\n")
cat("\n1. Data preparation and target variable\n")

sample_file <- file.path(data_dir, "complaints_sample.csv")
daily_file <- file.path(data_dir, "daily_counts.csv")
weather_file <- file.path(data_dir, "weather_daily.csv")
for (f in c(sample_file, daily_file, weather_file)) {
  if (!file.exists(f)) stop(paste("Missing input file:", f))
}

complaints <- read.csv(sample_file, check.names = FALSE)
daily <- read.csv(daily_file, check.names = FALSE)
weather <- read.csv(weather_file, check.names = FALSE)

stopifnot(nrow(complaints) == 50000L)
stopifnot(!anyDuplicated(complaints$unique_key))
stopifnot(all(c("unique_key", "created_date", "created_day", "borough",
                "event", "time_hours", "closed_3d", "dow",
                "day_index") %in% names(complaints)))
stopifnot(all(c("created_day", "borough", "n_lag1", "n_lag7_mean",
                "city_n_lag1", "city_n_lag7_mean") %in% names(daily)))
stopifnot(all(c("date", "temp_mean", "precip") %in% names(weather)))

complaints$created_day <- as.Date(complaints$created_day)
# Legacy fixed-window analysis; shared data do not prescribe training/evaluation windows.
complaints$split <- ifelse(complaints$created_day <= as.Date("2026-01-31"), "train", "test")
daily$created_day <- as.Date(daily$created_day)
weather$date <- as.Date(weather$date)
complaints$hour <- as.integer(substr(complaints$created_date, 12, 13))

computed_target <- as.integer(complaints$event == 1 & complaints$time_hours <= 72)
stopifnot(!anyNA(computed_target))
stopifnot(identical(as.integer(complaints$closed_3d), computed_target))
complaints$closed_3d <- computed_target

join_keys_daily <- paste(daily$borough, daily$created_day, sep = "||")
stopifnot(!anyDuplicated(join_keys_daily))
join_keys_sample <- paste(complaints$borough, complaints$created_day, sep = "||")
matched_daily <- match(join_keys_sample, join_keys_daily)
stopifnot(!anyNA(matched_daily))

lag_columns <- c("n_lag1", "n_lag7_mean", "city_n_lag1", "city_n_lag7_mean")
for (name in lag_columns) {
  complaints[[name]] <- daily[[name]][matched_daily]
  complaints[[paste0("log_", name)]] <- log1p(complaints[[name]])
}

matched_weather <- match(complaints$created_day - 1L, weather$date)
complaints$temp_prev_mean <- weather$temp_mean[matched_weather]
complaints$precip_prev <- weather$precip[matched_weather]

predictor_names <- c(
  "borough", "dow", "hour", "day_index", "temp_prev_mean", "precip_prev",
  "log_n_lag1", "log_n_lag7_mean", "log_city_n_lag1", "log_city_n_lag7_mean"
)

n_initial <- nrow(complaints)
complaints <- complaints[complete.cases(complaints[, predictor_names]), , drop = FALSE]
row.names(complaints) <- NULL

complaints$borough <- factor(
  complaints$borough,
  levels = c("BRONX", "BROOKLYN", "MANHATTAN", "QUEENS", "STATEN ISLAND")
)
complaints$dow <- factor(
  complaints$dow,
  levels = c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
)
stopifnot(!anyNA(complaints$borough), !anyNA(complaints$dow))

id_train <- which(complaints$split == "train")
id_test <- which(complaints$split == "test")
id_preval <- which(complaints$split == "train" &
                     complaints$created_day < as.Date("2026-01-01"))
id_val <- which(complaints$split == "train" &
                  complaints$created_day >= as.Date("2026-01-01"))
train <- complaints[id_train, , drop = FALSE]
test <- complaints[id_test, , drop = FALSE]

sample_summary <- data.frame(
  group = c("Original sample", "Excluded for unavailable lags", "Modeling sample",
            "Training (Oct-Jan)", "LASSO development (Oct-Dec)",
            "LASSO validation (Jan)", "Test (Feb-May)"),
  n = c(n_initial, n_initial - nrow(complaints), nrow(complaints),
        length(id_train), length(id_preval), length(id_val), length(id_test))
)
write.csv(sample_summary, file.path(out_dir, "sample_summary.csv"), row.names = FALSE)
print(sample_summary, row.names = FALSE)
cat(sprintf("Train 3-day closure rate: %.2f%%\n", 100 * mean(train$closed_3d)))
cat(sprintf("Test 3-day closure rate: %.2f%%\n", 100 * mean(test$closed_3d)))

borough_rates <- aggregate(closed_3d ~ borough + split, data = complaints,
                           FUN = function(x) c(n = length(x), closure_rate = mean(x)))
borough_rates <- data.frame(
  borough = borough_rates$borough,
  split = borough_rates$split,
  n = borough_rates$closed_3d[, "n"],
  closure_rate = borough_rates$closed_3d[, "closure_rate"]
)
write.csv(borough_rates, file.path(out_dir, "borough_closure_rates.csv"), row.names = FALSE)

model_formula <- closed_3d ~ borough + dow + hour + day_index +
  temp_prev_mean + precip_prev + log_n_lag1 + log_n_lag7_mean +
  log_city_n_lag1 + log_city_n_lag7_mean

cat("\n2. Baseline logistic regression\n")
logistic_model <- glm(model_formula, data = train, family = binomial(link = "logit"))
p_logistic <- as.numeric(predict(logistic_model, newdata = test, type = "response"))
logistic_terms <- summary(logistic_model)$coefficients
logistic_coef <- data.frame(
  term = row.names(logistic_terms),
  estimate = logistic_terms[, "Estimate"],
  std_error = logistic_terms[, "Std. Error"],
  odds_ratio = exp(logistic_terms[, "Estimate"]),
  OR_CI_lower = exp(logistic_terms[, "Estimate"] - 1.96 * logistic_terms[, "Std. Error"]),
  OR_CI_upper = exp(logistic_terms[, "Estimate"] + 1.96 * logistic_terms[, "Std. Error"]),
  p_value = logistic_terms[, "Pr(>|z|)"],
  row.names = NULL
)
write.csv(logistic_coef, file.path(out_dir, "logistic_coefficients.csv"), row.names = FALSE)
print(logistic_coef[, c("term", "odds_ratio", "p_value")], row.names = FALSE)

cat("\n3. LASSO logistic regression with strictly chronological tuning\n")
feature_formula <- ~ borough + dow + hour + day_index +
  temp_prev_mean + precip_prev + log_n_lag1 + log_n_lag7_mean +
  log_city_n_lag1 + log_city_n_lag7_mean
x_all <- model.matrix(feature_formula, data = complaints)[, -1, drop = FALSE]
y_all <- complaints$closed_3d
x_pre <- x_all[id_preval, , drop = FALSE]
x_val <- x_all[id_val, , drop = FALSE]
x_train <- x_all[id_train, , drop = FALSE]
x_test <- x_all[id_test, , drop = FALSE]

lasso_tuning_fit <- glmnet::glmnet(
  x = x_pre, y = y_all[id_preval], family = "binomial", alpha = 1,
  standardize = TRUE, nlambda = 100, lambda.min.ratio = 0.001,
  maxit = 100000
)
validation_predictions <- as.matrix(predict(
  lasso_tuning_fit, newx = x_val, type = "response"
))
eps <- 1e-12
validation_log_loss <- apply(validation_predictions, 2, function(prob) {
  prob <- pmax(pmin(prob, 1 - eps), eps)
  -mean(y_all[id_val] * log(prob) + (1 - y_all[id_val]) * log(1 - prob))
})
best_position <- which.min(validation_log_loss)
best_lambda <- lasso_tuning_fit$lambda[best_position]
lasso_tuning <- data.frame(
  lambda = lasso_tuning_fit$lambda,
  jan_validation_log_loss = validation_log_loss
)
write.csv(lasso_tuning, file.path(out_dir, "lasso_validation_tuning.csv"), row.names = FALSE)
cat(sprintf("Selected LASSO lambda using January 2026 validation: %.8f\n", best_lambda))

lasso_model <- glmnet::glmnet(
  x = x_train, y = y_all[id_train], family = "binomial", alpha = 1,
  lambda = lasso_tuning_fit$lambda, standardize = TRUE, maxit = 100000
)
p_lasso <- as.numeric(predict(
  lasso_model, newx = x_test, s = best_lambda, type = "response"
))
lasso_coef_matrix <- as.matrix(coef(lasso_model, s = best_lambda))
lasso_selected <- data.frame(
  term = row.names(lasso_coef_matrix),
  coefficient = as.numeric(lasso_coef_matrix[, 1]),
  row.names = NULL
)
lasso_selected <- subset(lasso_selected, term != "(Intercept)" & abs(coefficient) > 1e-8)
write.csv(lasso_selected, file.path(out_dir, "lasso_selected_features.csv"), row.names = FALSE)
print(lasso_selected, row.names = FALSE)

cat("\n4. Random forest classification\n")
rf_train <- data.frame(
  y_factor = factor(y_all[id_train], levels = c(0, 1)),
  x_train,
  check.names = TRUE
)
rf_test <- data.frame(x_test, check.names = TRUE)
stopifnot(identical(names(rf_train)[-1], names(rf_test)))

rf_model <- ranger::ranger(
  y_factor ~ ., data = rf_train,
  probability = TRUE, num.trees = 300, mtry = 4,
  min.node.size = 30, replace = TRUE,
  seed = 2026, num.threads = 2
)
p_rf <- as.numeric(predict(rf_model, data = rf_test)$predictions[, "1"])

cat("\n5. Out-of-sample model comparison (February-May 2026)\n")
auc <- function(y, p) {
  as.numeric(pROC::auc(pROC::roc(y, p, levels = c(0, 1),
                                  direction = "<", quiet = TRUE)))
}
log_loss <- function(y, p) {
  p <- pmin(pmax(p, eps), 1 - eps)
  -mean(y * log(p) + (1 - y) * log(1 - p))
}
score_model <- function(model, p) {
  y <- test$closed_3d
  prediction <- as.integer(p >= 0.5)
  data.frame(
    model = model,
    AUC = auc(y, p),
    log_loss = log_loss(y, p),
    Brier = mean((y - p)^2),
    accuracy_0_5 = mean(prediction == y),
    sensitivity_0_5 = mean(prediction[y == 1] == 1),
    specificity_0_5 = mean(prediction[y == 0] == 0)
  )
}
comparison <- rbind(
  score_model("Logistic", p_logistic),
  score_model("LASSO", p_lasso),
  score_model("Random Forest", p_rf)
)
write.csv(comparison, file.path(out_dir, "model_comparison.csv"), row.names = FALSE)
print(comparison, row.names = FALSE)

predictions <- data.frame(
  unique_key = test$unique_key,
  created_date = test$created_date,
  created_day = test$created_day,
  borough = test$borough,
  actual_closed_3d = test$closed_3d,
  prob_logistic = p_logistic,
  prob_lasso = p_lasso,
  prob_random_forest = p_rf
)
write.csv(predictions, file.path(out_dir, "test_predictions.csv"), row.names = FALSE)

cat("\n6. Random forest grouped permutation importance on the test set\n")
rf_columns <- names(rf_test)
feature_groups <- list(
  borough = grep("^borough", rf_columns, value = TRUE),
  dow = grep("^dow", rf_columns, value = TRUE),
  hour = "hour",
  day_index = "day_index",
  temp_prev_mean = "temp_prev_mean",
  precip_prev = "precip_prev",
  log_n_lag1 = "log_n_lag1",
  log_n_lag7_mean = "log_n_lag7_mean",
  log_city_n_lag1 = "log_city_n_lag1",
  log_city_n_lag7_mean = "log_city_n_lag7_mean"
)
stopifnot(all(vapply(feature_groups, function(z) all(z %in% rf_columns) && length(z) > 0,
                     logical(1))))

set.seed(2026)
original_auc <- auc(test$closed_3d, p_rf)
importance_values <- vapply(names(feature_groups), function(group) {
  selected_cols <- feature_groups[[group]]
  permuted_auc <- replicate(2, {
    shuffled <- rf_test
    reorder <- sample.int(nrow(rf_test))
    shuffled[, selected_cols] <- rf_test[reorder, selected_cols, drop = FALSE]
    permuted_prob <- as.numeric(predict(rf_model, data = shuffled)$predictions[, "1"])
    auc(test$closed_3d, permuted_prob)
  })
  original_auc - mean(permuted_auc)
}, numeric(1))
importance <- data.frame(
  feature = names(importance_values),
  test_AUC_drop = as.numeric(importance_values),
  row.names = NULL
)
importance <- importance[order(importance$test_AUC_drop, decreasing = TRUE), ]
write.csv(importance, file.path(out_dir, "rf_permutation_importance.csv"), row.names = FALSE)
print(importance, row.names = FALSE)

cat("\n7. ROC curves and feature importance figures\n")
roc_objects <- list(
  Logistic = pROC::roc(test$closed_3d, p_logistic,
                       levels = c(0, 1), direction = "<", quiet = TRUE),
  LASSO = pROC::roc(test$closed_3d, p_lasso,
                    levels = c(0, 1), direction = "<", quiet = TRUE),
  `Random Forest` = pROC::roc(test$closed_3d, p_rf,
                              levels = c(0, 1), direction = "<", quiet = TRUE)
)
plot_colors <- c("#326AA6", "#D28B34", "#218A70")
png(file.path(out_dir, "ROC_Curves.png"), width = 1400, height = 1000, res = 160)
plot(roc_objects[[1]], col = plot_colors[1], lwd = 3,
     legacy.axes = TRUE, main = "Task 3B: Test-Set ROC Curves")
for (i in 2:3) lines(roc_objects[[i]], col = plot_colors[i], lwd = 3)
legend("bottomright", legend = sprintf("%s (AUC = %.3f)",
       names(roc_objects), comparison$AUC),
       col = plot_colors, lwd = 3, bty = "n")
dev.off()

png(file.path(out_dir, "RF_Feature_Importance.png"), width = 1450, height = 950, res = 160)
par(mar = c(5, 15, 4, 2))
barplot(rev(importance$test_AUC_drop), names.arg = rev(importance$feature),
        horiz = TRUE, las = 1, col = "#218A70",
        xlab = "Decrease in held-out AUC after feature permutation",
        main = "Random Forest: Grouped Permutation Importance")
abline(v = 0, col = "gray45")
dev.off()

cat("\n8. Date-block bootstrap confidence intervals for test AUC\n")
set.seed(7326)
probability_matrix <- cbind(p_logistic, p_lasso, p_rf)
indices_by_day <- split(seq_len(nrow(test)), as.character(test$created_day))
all_days <- names(indices_by_day)
bootstrap_results <- matrix(NA_real_, nrow = 400, ncol = 4)
colnames(bootstrap_results) <- c("Logistic AUC", "LASSO AUC",
                                 "Random Forest AUC", "RF minus Logistic AUC")
for (b in seq_len(nrow(bootstrap_results))) {
  drawn_days <- sample(all_days, length(all_days), replace = TRUE)
  ids <- unlist(indices_by_day[drawn_days], use.names = FALSE)
  response_b <- test$closed_3d[ids]
  if (length(unique(response_b)) < 2) next
  auc_b <- vapply(seq_len(3), function(j) auc(response_b, probability_matrix[ids, j]),
                  numeric(1))
  bootstrap_results[b, ] <- c(auc_b, auc_b[3] - auc_b[1])
}
ci <- t(apply(bootstrap_results, 2, quantile, probs = c(0.025, 0.975), na.rm = TRUE))
bootstrap_ci <- data.frame(
  metric = rownames(ci), lower_95 = ci[, 1], upper_95 = ci[, 2],
  row.names = NULL
)
write.csv(bootstrap_ci, file.path(out_dir, "day_block_bootstrap_CI.csv"), row.names = FALSE)
print(bootstrap_ci, row.names = FALSE)

cat("\n9. Automatically generated English results summary\n")
report <- c(
  "Task 3B: Three-Day Closure Prediction - Results and Interpretation",
  "",
  sprintf("The cleaned 50,000-request sample retained %s complaints after excluding %s records with unavailable historical predictors. The training set contained %s requests (October 2025-January 2026), and the untouched test set contained %s requests (February-May 2026).",
          format(nrow(complaints), big.mark = ","), n_initial - nrow(complaints),
          format(nrow(train), big.mark = ","), format(nrow(test), big.mark = ",")),
  sprintf("The three-day closure rate was %.1f%% in training and %.1f%% in testing.",
          100 * mean(train$closed_3d), 100 * mean(test$closed_3d)),
  "",
  "The binary outcome equals one if a request was closed within 72 hours after creation, and zero otherwise. All input features were available at request creation: borough, weekday, creation hour, time index, prior-day weather, and historical complaint volume. The final closure status, closing time, and same-day complete weather summaries were excluded as predictors.",
  "",
  sprintf("On the held-out test period, the logistic regression, LASSO logistic regression, and random forest achieved AUCs of %.3f, %.3f, and %.3f, respectively.", comparison$AUC[1], comparison$AUC[2], comparison$AUC[3]),
  sprintf("The corresponding log losses were %.3f, %.3f, and %.3f, respectively. Higher AUC indicates better ranking of closures; lower log loss indicates better probability predictions.", comparison$log_loss[1], comparison$log_loss[2], comparison$log_loss[3]),
  sprintf("At a 0.50 classification threshold, logistic regression specificity was %.1f%%, compared with %.1f%% for the random forest. The test-set majority-class baseline accuracy was %.1f%%.",
          100 * comparison$specificity_0_5[1], 100 * comparison$specificity_0_5[3],
          100 * max(mean(test$closed_3d), 1 - mean(test$closed_3d))),
  "",
  sprintf("The largest decreases in random-forest AUC after permutation were for %s, %s, and %s. This measures predictive importance, not causal effects.",
          importance$feature[1], importance$feature[2], importance$feature[3]),
  sprintf("A date-block bootstrap yielded a 95%% interval of [%.3f, %.3f] for random-forest AUC and [%.3f, %.3f] for its AUC difference relative to logistic regression.",
          bootstrap_ci$lower_95[3], bootstrap_ci$upper_95[3],
          bootstrap_ci$lower_95[4], bootstrap_ci$upper_95[4]),
  "",
  "Limitations: The observational data do not support causal interpretations. Closing timestamps may reflect administrative actions rather than repairs. Multiple requests can originate from the same building, and borough housing stock differs. The single weather source covers Central Park only. Temporal changes in closure rates may reduce transportability. The 50,000-row input is a fixed sample; findings should be described as sample-based.",
  "",
  "All performance values in this file are calculated by running this R script; they supersede preliminary estimates obtained from other statistical software."
)
writeLines(report, file.path(out_dir, "Task3B_English_Results.txt"))
cat(paste(report, collapse = "\n"), "\n")
cat("\nFinished. Results saved to:", normalizePath(out_dir), "\n")

