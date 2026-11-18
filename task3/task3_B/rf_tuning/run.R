.libPaths(c(".R-library", .libPaths()))
library(ranger)
source("task3/task3_B/prediction_helpers.R", encoding = "UTF-8")
cfg <- default_settings()
out <- "task3/task3_B/rf_tuning"
dir.create(out, recursive = TRUE, showWarnings = FALSE)

selection_cutoff <- cfg$selection_cutoff
complaints <- load_old_data(as_of = selection_cutoff)
months <- as.Date(c("2025-12-01", "2026-01-01"))
grid <- expand.grid(mtry = c(2L, 4L, 6L), nodesize = c(10L, 30L, 60L, 100L))
fold_scores <- list()

# Two chronological folds
for (i in seq_along(months)) {
  start <- months[i]
  end <- seq(start, by = "month", length.out = 2)[2]
  cutoff <- at_midnight(start)
  train <- complaints[label_known(complaints, cutoff), ]
  validation <- complaints[complaints$created_day >= start & complaints$created_day < end &
                            label_known(complaints, selection_cutoff), ]
  for (j in seq_len(nrow(grid))) {
    cfg$rf_mtry <- grid$mtry[j]
    cfg$rf_nodesize <- grid$nodesize[j]
    fit <- fit_model("RF", train, cutoff, cfg$seed + i)
    p <- predict_probability(fit, validation, "RF")
    fold_scores[[length(fold_scores) + 1L]] <- data.frame(
      validation_month = format(start, "%Y-%m"), train_start = min(train$created_day),
      train_end = max(train$created_day), validation_end = max(validation$created_day),
      n_train = nrow(train), n_validation = nrow(validation), seed = cfg$seed + i,
      training_cutoff = format(cutoff, tz = tz_ny),
      train_mature_at_max = format(max(train$mature_at), tz = tz_ny),
      selection_cutoff = format(selection_cutoff, tz = tz_ny),
      validation_mature_at_max = format(max(validation$mature_at), tz = tz_ny),
      mtry = cfg$rf_mtry, nodesize = cfg$rf_nodesize,
      bce_sum = nrow(validation) * bce(validation$closed_3d, p),
      brier_sum = sum((p - validation$closed_3d)^2))
    cat("Validation", format(start, "%Y-%m"), "grid", j, "complete\n")
  }
}

fold_scores <- do.call(rbind, fold_scores)
scores <- aggregate(cbind(bce_sum, brier_sum, n_validation) ~ mtry + nodesize,
                    fold_scores, sum)
scores$BCE <- scores$bce_sum / scores$n_validation
scores$Brier <- scores$brier_sum / scores$n_validation
scores <- scores[order(scores$BCE, scores$Brier, scores$mtry, scores$nodesize), ]
best <- data.frame(ntree = cfg$ntree, mtry = scores$mtry[1], nodesize = scores$nodesize[1],
                   validation_BCE = scores$BCE[1], validation_Brier = scores$Brier[1])
write.csv(fold_scores, file.path(out, "validation_folds.csv"), row.names = FALSE)
write.csv(scores, file.path(out, "tuning_scores.csv"), row.names = FALSE)
write.csv(best, file.path(out, "selected_parameters.csv"), row.names = FALSE)
print(best)
