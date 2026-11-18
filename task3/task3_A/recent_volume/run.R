.libPaths(c(".R-library", .libPaths()))
library(MASS)
library(randomForest)
library(ggplot2)
source("task3/task3_A/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_A/plot_helpers.R", encoding = "UTF-8")


best_model <- "NB_baseline"

comparison <- readRDS("task3/task3_A/model_comparison/model_comparison.rds")
cfg <- comparison$cfg
daily <- comparison$daily
core <- comparison$core
training_log <- comparison$training_log
out <- "task3/task3_A/recent_volume"
dir.create(file.path(out, "results"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "figures"), recursive = TRUE, showWarnings = FALSE)


### Compare the best core model with and without recent-volume predictors.
selected_base <- rolling(daily, best_model, train_start = cfg$recent_train_start, label = "Without recent")
selected_recent <- rolling(daily, best_model, recent = TRUE,
  train_start = cfg$recent_train_start, label = "With recent")
recent_pred <- rbind(selected_base$pred, selected_recent$pred)


### Evaluation
recent_stats <- export_metrics(recent_pred, "recent_")
recent_errors <- recent_stats$errors
recent_monthly_errors <- recent_stats$monthly_errors
# MAE comparison
monthly_gain <- merge(recent_monthly_errors[recent_monthly_errors$model == "Without recent", c("test_month", "n", "MAE")],
  recent_monthly_errors[recent_monthly_errors$model == "With recent", c("test_month", "MAE")],
  by = "test_month", suffixes = c("_without", "_with"))
monthly_gain$MAE_improvement <- monthly_gain$MAE_without - monthly_gain$MAE_with
mae_gain <- weighted.mean(monthly_gain$MAE_improvement, monthly_gain$n)
improved_months <- sum(monthly_gain$MAE_improvement > 0)
keep_recent <- mae_gain > 0 && improved_months >= 3
write_result(monthly_gain, "recent_monthly_gain")
# Keep recent volume only when both improvement criteria are met.
decision <- data.frame(selected_core_model = best_model, MAE_improvement = mae_gain,
  improved_months = improved_months, keep_recent = keep_recent,
  selection_method = "Overall MAE improvement > 0 and at least 3 months improved")
write_result(decision, "model_selection")
cat("\n=== Recent-volume comparison ===\n")
print(recent_errors); print(decision)
training_log <- rbind(training_log, selected_base$training_log, selected_recent$training_log)


### save plot and results
p_recent <- ggplot(recent_monthly_errors, aes(test_month, MAE, group = model, color = model)) +
  geom_line() + geom_point(size = 2) +
  labs(title = paste(best_model, "- recent-volume comparison"),
    x = NULL, y = "MAE per borough-day") + theme_deck
save_figure(p_recent, "recent_volume_gain")

saveRDS(list(best_model = best_model, selected_base = selected_base,
  selected_recent = selected_recent, decision = decision),
  file.path(out, "recent_volume.rds"))

results <- list("Recent volume comparison" = recent_errors, "Model choice" = decision)
capture.output(print(results), file = file.path(out, "results", "analysis_summary.txt"))
