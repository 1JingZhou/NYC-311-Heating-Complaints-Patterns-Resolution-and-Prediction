.libPaths(c(".R-library", .libPaths()))
library(survival)
source("task3/task3_B/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_B/plot_helpers.R", encoding = "UTF-8")
comparison <- readRDS("task3/task3_B/model_comparison/experiment_A/model_comparison.rds")
cfg <- comparison$cfg
out <- "task3/task3_B/model_comparison/experiment_B"
make_output(out)
complaints <- load_old_data(mature_only = FALSE)
write_result(attr(complaints, "audit"), "sample_flow")
a <- read.csv("task3/task3_B/model_comparison/experiment_A/results/predictions_test.csv")
a <- a[a$model == "Cox_piecewise", ]
a$model <- "Cox A"
predictions <- list()

### Cox with all available complaints and cutoff-specific right censoring.
for (i in seq_along(cfg$months)) {
  start <- cfg$months[i]
  cutoff <- at_midnight(start)
  train <- complaints[complaints$created_date < cutoff, ]
  keys <- a$unique_key[a$test_month == format(start, "%Y-%m")]
  test <- comparison$complaints[match(keys, comparison$complaints$unique_key), ]
  fit <- fit_model("Cox_piecewise", train, cutoff, cfg$seed + i, mature_only = FALSE)
  predictions[[i]] <- prediction_rows(test,
    predict_probability(fit, test, "Cox_piecewise"), "Cox B")
}

pred <- do.call(rbind, predictions)
source("task3/task3_B/model_comparison/experiment_B/training_censoring.R", encoding = "UTF-8")
write_result(pred, "predictions_test")
# Borough diagnostics describe Cox B; Cox A diagnostics remain in experiment_A.
write_result(metrics(pred, c("model", "borough")), "metrics_by_borough")
write_result(metrics(pred, c("model", "test_month", "borough")), "metrics_by_month_borough")
both <- rbind(a, pred)
overall <- metrics(both)
monthly <- metrics(both, c("model", "test_month"))
worst <- aggregate(BCE ~ model, monthly, max)
names(worst)[2] <- "worst_month_BCE"
core_comparison <- merge(overall, worst, by = "model")
write_result(core_comparison, "core_model_comparison")
write_result(monthly, "metrics_by_month")
save_figure(monthly_plot(monthly), "cox_A_B_by_month", height = 9)
print(core_comparison)
