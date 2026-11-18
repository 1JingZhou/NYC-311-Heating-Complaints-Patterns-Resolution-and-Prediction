.libPaths(c(".R-library", .libPaths()))
library(survival)
library(ranger)
source("task3/task3_B/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_B/plot_helpers.R", encoding = "UTF-8")
comparison <- readRDS("task3/task3_B/model_comparison/experiment_A/model_comparison.rds")
cfg <- comparison$cfg
complaints <- comparison$complaints
best_model <- comparison$best_model
out <- "task3/task3_B/model_followup"
make_output(out)

### Fixed January fit vs. monthly updates, on exactly the same complaints.
monthly <- comparison$selected
monthly$pred$model <- "Monthly update"
# February predictions are identical; only predict March-May with January's fit.
fixed_february <- monthly$pred[monthly$pred$test_month == format(cfg$months[1], "%Y-%m"), ]
fixed_february$model <- "Fixed January"
test <- complaints[match(monthly$pred$unique_key[monthly$pred$test_month !=
                    format(cfg$months[1], "%Y-%m")], complaints$unique_key), ]
fixed <- rbind(fixed_february, prediction_rows(test,
  predict_probability(monthly$first_fit, test, best_model), "Fixed January"))
pred <- rbind(fixed, monthly$pred)
# Reuse the selected model's metrics instead of recalculating monthly-update results.
monthly_stats <- lapply(monthly$stats, function(x) { x$model <- "Monthly update"; x })
stats <- Map(rbind, summarize_metrics(fixed), monthly_stats)
export_metrics(pred, "strategy_", stats)
gain <- merge(stats$by_month[stats$by_month$model == "Fixed January", ],
              stats$by_month[stats$by_month$model == "Monthly update", ],
              by = "test_month", suffixes = c("_fixed", "_monthly"))
gain$BCE_improvement <- gain$BCE_fixed - gain$BCE_monthly
gain$Brier_improvement <- gain$Brier_fixed - gain$Brier_monthly
gain$AUC_improvement <- gain$AUC_monthly - gain$AUC_fixed
gain$months_since_january <- match(gain$test_month, format(cfg$months, "%Y-%m"))
write_result(gain, "retraining_gain")
save_figure(monthly_plot(stats$by_month), "fixed_vs_monthly", height = 9)
print(stats$overall)

### Refit on the full old season for the separate cross-season test.
cutoff <- min(cfg$old_as_of, at_midnight(cfg$new_start))
train <- complaints[label_known(complaints, cutoff), ]
fit <- fit_model(best_model, train, cutoff)
naive <- aggregate(closed_3d ~ borough, train, mean)
names(naive)[2] <- "predicted"
write_result(naive, "historical_borough_rates")
saveRDS(list(cfg = cfg, best_model = best_model,
             fit = fit, naive = naive), file.path(out, "final_model.rds"))
