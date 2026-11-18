# Run from the Project root.
.libPaths(c(".R-library", .libPaths()))
library(MASS)
library(randomForest)
library(ggplot2)
source("task3/task3_A/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_A/plot_helpers.R", encoding = "UTF-8")


### Load model comparison and recent-volume selection
comparison <- readRDS("task3/task3_A/model_comparison/model_comparison.rds")
cfg <- comparison$cfg
daily <- comparison$daily
core <- comparison$core
training_log <- comparison$training_log
recent <- readRDS("task3/task3_A/recent_volume/recent_volume.rds")
best_model <- recent$best_model
selected_base <- recent$selected_base
selected_recent <- recent$selected_recent
decision <- recent$decision
keep_recent <- decision$keep_recent
training_log <- rbind(training_log, selected_base$training_log, selected_recent$training_log)
cfg$best_model <- best_model
cfg$keep_recent <- keep_recent
out <- "task3/task3_A/model_followup"
dir.create(file.path(out, "results"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "figures"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "models"), recursive = TRUE, showWarnings = FALSE)


### Compare fixed training with monthly updates
final_train_start <- if (keep_recent) cfg$recent_train_start else cfg$origin
# Reuse the monthly fits from the selected model.
monthly_fit <- if (keep_recent) selected_recent else core[[best_model]]
monthly_fit$pred$model <- "Monthly update"
monthly_fit$training_log$model <- "Monthly update"
fixed_fit <- rolling(daily, best_model, recent = keep_recent,
  train_start = final_train_start, fixed = TRUE, label = "Fixed January")
strategy_pred <- rbind(monthly_fit$pred, fixed_fit$pred)


### Evaluation
strategy_stats <- export_metrics(strategy_pred, "strategy_")
strategy_monthly_errors <- strategy_stats$monthly_errors
strategy_monthly_errors$months_since_january <- match(strategy_monthly_errors$test_month, format(cfg$months, "%Y-%m"))
write_result(strategy_monthly_errors, "strategy_metrics_by_month")

# Monthly MAE improvement from retraining.
strategy_gain <- merge(strategy_monthly_errors[strategy_monthly_errors$model == "Fixed January", c("test_month", "MAE")],
  strategy_monthly_errors[strategy_monthly_errors$model == "Monthly update", c("test_month", "MAE")],
  by = "test_month", suffixes = c("_fixed", "_monthly"))
strategy_gain$MAE_improvement <- strategy_gain$MAE_fixed - strategy_gain$MAE_monthly
write_result(strategy_gain, "retraining_gain")
training_log <- rbind(training_log, monthly_fit$training_log, fixed_fit$training_log)
write_result(training_log, "training_windows")
cat("\n=== Fixed versus monthly retraining ===\n")
print(strategy_monthly_errors)


### Save the final model for new-season prediction
# Refit using all eligible data from the previous heating season.
final_train <- daily[daily$created_day >= final_train_start & daily$created_day <= cfg$season_end, ]
final_model <- fit_model(best_model, final_train, keep_recent)
saveRDS(list(model = final_model, model_type = best_model, recent = keep_recent,
  origin = cfg$origin, train_end = cfg$season_end, config = cfg),
  file.path(out, "models", "final_model.rds"))


### Save plot and summary
# Compare MAE, RMSE, and bias with separate y-axis scales.
strategy_long <- do.call(rbind, lapply(c("MAE", "RMSE", "Bias"), function(metric) {
  data.frame(test_month = strategy_monthly_errors$test_month, model = strategy_monthly_errors$model,
    metric = metric, value = strategy_monthly_errors[[metric]])
}))
p_strategy <- ggplot(strategy_long, aes(test_month, value, group = model, color = model)) +
  geom_line() + geom_point(size = 2) + facet_wrap(~metric, scales = "free_y", ncol = 1) +
  labs(title = paste(best_model, if (keep_recent) "with recent volume" else "without recent volume"),
    x = "Test month", y = "Error per borough-day") + theme_deck
save_figure(p_strategy, "fixed_vs_monthly_update", height = 8)

results <- list("Manual model settings" = decision, "Retraining comparison" = strategy_monthly_errors)
capture.output(print(results), file = file.path(out, "results", "analysis_summary.txt"))
