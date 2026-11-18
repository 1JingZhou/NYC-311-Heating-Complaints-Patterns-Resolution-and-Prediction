# Run from the Project root.
.libPaths(c(".R-library", .libPaths()))
library(randomForest)
source("task3/task3_A/prediction_helpers.R", encoding = "UTF-8")

# Settings
seed <- 2026L
ntree <- 500L
origin <- as.Date("2025-10-01")
test_start <- as.Date("2026-02-01")
months <- as.Date(c("2025-12-01", "2026-01-01"))
out <- "task3/task3_A/rf_tuning"
dir.create(out, recursive = TRUE, showWarnings = FALSE)

daily <- prepare_data(readRDS("shared_data/daily_counts.rds"))
daily <- daily[daily$created_day >= origin & daily$created_day < test_start, ]
grid <- expand.grid(mtry = 1:4, nodesize = c(5L, 10L, 20L))


# Expanding training windows
fold_scores <- list()
for (i in seq_along(months)) {
  start <- months[i]
  end <- seq(start, by = "month", length.out = 2)[2]
  train <- daily[daily$created_day < start, ]
  validation <- daily[daily$created_day >= start & daily$created_day < end, ]

  for (j in seq_len(nrow(grid))) {
    set.seed(seed + i)
    fit <- randomForest(formula_formula("RF"), data = train,
      ntree = ntree, mtry = grid$mtry[j], nodesize = grid$nodesize[j],
      importance = TRUE, na.action = na.fail)
    error <- as.numeric(predict(fit, newdata = validation)) - validation$n_complaints
    fold_scores[[length(fold_scores) + 1L]] <- data.frame(
      validation_month = format(start, "%Y-%m"),
      train_start = min(train$created_day), train_end = max(train$created_day),
      validation_end = max(validation$created_day), n_train = nrow(train),
      n_validation = nrow(validation), seed = seed + i,
      mtry = grid$mtry[j], nodesize = grid$nodesize[j],
      abs_sum = sum(abs(error)), sq_sum = sum(error^2))
  }
  cat("Completed validation:", format(start, "%Y-%m"), "\n")
}


# Select by pooled borough-day MAE; break ties by RMSE, mtry, then nodesize.
fold_scores <- do.call(rbind, fold_scores)
scores <- aggregate(cbind(abs_sum, sq_sum, n_validation) ~ mtry + nodesize,
  data = fold_scores, FUN = sum)
scores$MAE <- scores$abs_sum / scores$n_validation
scores$RMSE <- sqrt(scores$sq_sum / scores$n_validation)
scores <- scores[order(scores$MAE, scores$RMSE, scores$mtry, scores$nodesize), ]
best <- data.frame(ntree = ntree, mtry = scores$mtry[1],
  nodesize = scores$nodesize[1], validation_MAE = scores$MAE[1],
  validation_RMSE = scores$RMSE[1])
write.csv(fold_scores, file.path(out, "validation_folds.csv"), row.names = FALSE)
write.csv(scores, file.path(out, "tuning_scores.csv"), row.names = FALSE)
write.csv(best, file.path(out, "selected_parameters.csv"), row.names = FALSE)
print(best, row.names = FALSE)
cat("\nTuning complete. Review selected_parameters.csv before model comparison.\n")
