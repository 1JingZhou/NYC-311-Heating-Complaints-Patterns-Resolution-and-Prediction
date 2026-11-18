.libPaths(c(".R-library", .libPaths()))
library(survival)
library(ranger)
source("task3/task3_B/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_B/plot_helpers.R", encoding = "UTF-8")
cfg <- default_settings()
tuned <- read.csv("task3/task3_B/rf_tuning/selected_parameters.csv")
cfg$ntree <- tuned$ntree[1]
cfg$rf_mtry <- tuned$mtry[1]
cfg$rf_nodesize <- tuned$nodesize[1]
out <- "task3/task3_B/model_comparison/experiment_A"
make_output(out)
complaints <- load_old_data()
write_result(attr(complaints, "audit"), "sample_flow")

### Core model comparison: identical information and mature training samples.
models <- c("Cox_piecewise", "Logistic", "RF")
core <- setNames(lapply(models, function(model) rolling(complaints, model)), models)
pred <- do.call(rbind, lapply(core, function(x) x$pred))
stats <- summarize_metrics(pred)
write_result(pred, "predictions_test")
for (name in setdiff(names(stats), "overall")) {
  write_result(stats[[name]], paste0("metrics_", name))
}
worst <- aggregate(BCE ~ model, stats$by_month, max)
names(worst)[2] <- "worst_month_BCE"
comparison <- merge(stats$overall, worst, by = "model")
comparison <- comparison[order(comparison$BCE, comparison$Brier, comparison$model), ]
best_model <- comparison$model[1]
write_result(comparison, "core_model_comparison")
training_log <- do.call(rbind, lapply(core, function(x) x$training_log))
write_result(training_log, "training_windows")
save_figure(monthly_plot(stats$by_month), "metrics_by_month", height = 9)
save_calibration(pred)
actual_rates <- stats$by_month[stats$by_month$model == best_model, c("test_month", "n", "actual_rate")]
p_rate <- ggplot(actual_rates, aes(test_month, actual_rate, group = 1)) +
  geom_line() + geom_point() +
  labs(x = "Prediction month", y = "Actual 72-hour closure rate") + theme_deck
save_figure(p_rate, "actual_closure_rate")
print(comparison)
cat("Selected by pooled out-of-sample BCE:", best_model, "\n")
# Only the selected model's first fit and monthly results are needed downstream.
selected <- core[[best_model]][c("first_fit", "pred")]
selected$stats <- lapply(stats, function(x) x[x$model == best_model, ])
saveRDS(list(cfg = cfg, complaints = complaints, selected = selected, best_model = best_model),
        file.path(out, "model_comparison.rds"))
