# Run from the Project root.
.libPaths(c(".R-library", .libPaths()))
library(MASS)
library(randomForest)
library(ggplot2)
source("task3/task3_A/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_A/plot_helpers.R", encoding = "UTF-8")

# Analysis settings
cfg <- list(
  seed = 2026L,
  ntree = 500L,
  rf_mtry = 4L,
  rf_nodesize = 5L,
  origin = as.Date("2025-10-01"),  # start day of the heating season 
  recent_train_start = as.Date("2025-10-08"),  # Seven days of lag history are available.
  season_end = as.Date("2026-05-31"),
  months = as.Date(c("2026-02-01", "2026-03-01", "2026-04-01", "2026-05-01")),
  new_data = "task3/shared_data/new_season_daily_counts.rds"
)

tuned <- read.csv("task3/task3_A/rf_tuning/selected_parameters.csv")
cfg$ntree <- tuned$ntree[1]
cfg$rf_mtry <- tuned$mtry[1]
cfg$rf_nodesize <- tuned$nodesize[1]

out <- "task3/task3_A/model_comparison"
dir.create(file.path(out, "results"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "figures"), recursive = TRUE, showWarnings = FALSE)

# Compare the three core models.

daily <- prepare_data(readRDS("shared_data/daily_counts.rds"))


### Basic model comparison: use findings in task 1
### Baseline: NB main effects; Model 1: NB with a 50 F hinge; Model 2: RF.

## Expanding window training and testing
core <- lapply(c("NB_baseline", "NB_hinge50", "RF"), function(model) rolling(daily, model))
names(core) <- c("NB_baseline", "NB_hinge50", "RF")
pred <- do.call(rbind, lapply(core, function(x) x$pred))

## Evaluation for manual model selection
core_errors <- metrics(pred)
core_monthly_errors <- metrics(pred, c("model", "test_month"))
write_result(pred, "predictions_test")
write_result(core_monthly_errors, "metrics_by_month")
write_result(metrics(pred, c("model", "borough")), "metrics_by_borough")
write_result(metrics(pred, c("model", "test_month", "borough")), "metrics_by_month_borough")
# Pooled WAPE uses all test counts; worst-month WAPE highlights seasonal weakness.
worst_monthly_errors <- aggregate(cbind(MAE, WAPE) ~ model, core_monthly_errors, max)
names(worst_monthly_errors)[2:3] <- c("worst_month_MAE", "worst_month_WAPE")
core_comparison <- merge(core_errors, worst_monthly_errors, by = "model")
write_result(core_comparison, "core_model_comparison")
cat("\n=== Core models: pooled out-of-sample accuracy ===\n")
print(core_comparison)
training_log <- do.call(rbind, lapply(core, function(x) x$training_log))


## Pair each fitted model's apparent training error with its next-month test error.
# Supplying newdata makes RF use all trees, rather than its default OOB predictions.
train_windows <- lapply(cfg$months, function(start) {
  daily[daily$created_day >= cfg$origin & daily$created_day < start, ]
})
train_pred <- do.call(rbind, lapply(names(core), function(model) {
  stage <- core[[model]]
  do.call(rbind, lapply(seq_along(stage$fits), function(i) {
    train <- train_windows[[i]]
    fit <- stage$fits[[i]]
    mu <- as.numeric(if (model == "RF") predict(fit, newdata = train) else fitted(fit))
    data.frame(borough = train$borough, created_day = train$created_day,
               test_month = stage$training_log$test_month[i], n_complaints = train$n_complaints,
               model = model, predicted = mu, error = mu - train$n_complaints)
  }))
}))
write_result(train_pred, "predictions_train")
train_metrics <- metrics(train_pred, c("model", "test_month"))
generalization_gap <- merge(train_metrics, core_monthly_errors,
                            by = c("model", "test_month"), suffixes = c("_train", "_test"))
generalization_gap <- merge(training_log, generalization_gap,
                            by = c("model", "test_month", "n_train", "n_test"))
generalization_gap$MAE_gap <- generalization_gap$MAE_test - generalization_gap$MAE_train
generalization_gap$RMSE_gap <- generalization_gap$RMSE_test - generalization_gap$RMSE_train
generalization_gap$WAPE_gap <- generalization_gap$WAPE_test - generalization_gap$WAPE_train
write_result(generalization_gap, "generalization_gap_by_month")
# Equal-weight monthly averages: overlapping training windows are not independent samples.
gap_summary <- aggregate(
  generalization_gap[c("MAE_train", "MAE_test", "MAE_gap", "RMSE_train", "RMSE_test", "RMSE_gap",
                       "WAPE_train", "WAPE_test", "WAPE_gap")],
  generalization_gap["model"], mean
)
write_result(gap_summary, "generalization_gap_monthly_average")
cat("\n=== Train/test errors and gaps: equal-weight monthly averages ===\n")
print(gap_summary)

error_plot_data <- do.call(rbind, lapply(c("MAE", "RMSE", "WAPE"), function(metric) {
  do.call(rbind, lapply(c("train", "test"), function(split) {
    data.frame(model = generalization_gap$model, test_month = generalization_gap$test_month,
               metric = metric, split = split,
               value = generalization_gap[[paste(metric, split, sep = "_")]])
  }))
}))
p_train_test <- ggplot(error_plot_data, aes(test_month, value, color = split, group = split)) +
  geom_line(linewidth = .8) + geom_point(size = 2) +
  facet_grid(metric ~ model, scales = "free_y",
             labeller = labeller(metric = c(MAE = "MAE", RMSE = "RMSE", WAPE = "WAPE (%)"))) +
  scale_color_manual(values = c(train = "#0072B2", test = "#D55E00"),
                     breaks = c("train", "test"), labels = c("Train (in-sample)", "Test (next month)")) +
  labs(title = "Training vs. next-month test error", x = "Prediction month", y = "MAE / RMSE: complaints; WAPE: %",
       caption = "Same fitted model per train/test pair; RF training predictions use all trees, not OOB.") +
  theme_deck
save_figure(p_train_test, "train_vs_test_error", width = 12, height = 10)
gap_plot_data <- do.call(rbind, lapply(c("MAE", "RMSE", "WAPE"), function(metric) {
  data.frame(model = generalization_gap$model, test_month = generalization_gap$test_month,
             metric = metric, gap = generalization_gap[[paste0(metric, "_gap")]])
}))
p_gap <- ggplot(gap_plot_data, aes(test_month, gap, color = model, group = model)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey45") +
  geom_line(linewidth = .8) + geom_point(size = 2) +
  facet_wrap(~ metric, scales = "free_y", ncol = 1,
             labeller = labeller(metric = c(MAE = "MAE (complaints)", RMSE = "RMSE (complaints)",
                                            WAPE = "WAPE (percentage points)"))) +
  scale_color_manual(values = c(NB_baseline = "#D55E00", NB_hinge50 = "#0072B2", RF = "#009E73")) +
  labs(title = "Generalization gap: test error minus training error",
       x = "Prediction month", y = "Test - train (units shown in each panel)",
       caption = paste("Positive = higher test error. Gaps reflect both model fitting and temporal/seasonal shifts;",
                       "they do not isolate overfitting. Negative gaps can occur in easier test months.", sep = "\n")) +
  theme_deck + theme(plot.caption = element_text(hjust = 0))
save_figure(p_gap, "generalization_gap", width = 10, height = 10)


# Visualize results
p_forecast <- borough_plot(pred)
save_figure(p_forecast, "forecast_vs_actual", width = 14, height = 12)
p_bias <- ggplot(core_monthly_errors, aes(test_month, Bias, fill = model)) +
  geom_col(position = "dodge") + geom_hline(yintercept = 0) +
  labs(x = NULL, y = "Mean error per borough-day (predicted - actual)") + theme_deck
save_figure(p_bias, "bias_by_month")
p_mae <- ggplot(core_errors, aes(reorder(model, MAE), MAE, fill = model)) +
  geom_col(width = .6) + geom_text(aes(label = round(MAE, 1)), vjust = -.4) +
  labs(x = NULL, y = "Out-of-sample MAE per borough-day") + theme_deck + theme(legend.position = "none")
save_figure(p_mae, "mae_by_model")
p_wape <- ggplot(core_errors, aes(reorder(model, WAPE), WAPE, fill = model)) +
  geom_col(width = .6) + geom_text(aes(label = sprintf("%.1f%%", WAPE)), vjust = -.4) +
  labs(x = NULL, y = "Out-of-sample WAPE (%)",
       subtitle = "Pooled February-May: total absolute error / total actual complaints") +
  theme_deck + theme(legend.position = "none")
save_figure(p_wape, "wape_by_model")

# Save data and fitted models for the subsequent analyses.
saveRDS(list(cfg = cfg, daily = daily, core = core, training_log = training_log,
             train_pred = train_pred,
             generalization_gap = generalization_gap, gap_summary = gap_summary),
  file.path(out, "model_comparison.rds"))

