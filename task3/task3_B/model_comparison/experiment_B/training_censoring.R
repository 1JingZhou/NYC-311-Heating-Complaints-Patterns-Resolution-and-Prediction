local({
source("task3/task3_B/prediction_helpers.R", local = TRUE, encoding = "UTF-8")
cfg <- readRDS("task3/task3_B/model_comparison/experiment_A/model_comparison.rds")$cfg
out <- "task3/task3_B/model_comparison/experiment_B"
make_output(out)
complaints <- load_old_data(mature_only = FALSE)

counts <- lapply(seq_along(cfg$months), function(i) {
  start <- cfg$months[i]
  cutoff <- at_midnight(start)
  train <- complaints[complaints$created_date < cutoff, ]
  # A closure after the training cutoff is not yet observed.
  unresolved <- is.na(train$closed_date) | train$closed_date > cutoff
  full_followup <- train$mature_at <= cutoff
  n_full <- sum(unresolved & full_followup)
  n_partial <- sum(unresolved & !full_followup)
  data.frame(
    period = paste(format(cfg$origin, "%Y-%m-%d"),
                   format(start - 1, "%Y-%m-%d"), sep = " to "),
    cutoff = format(cutoff, "%Y-%m-%d %H:%M:%S", tz = tz_ny),
    n_train = nrow(train),
    n_unresolved_ge_72h = n_full,
    n_unresolved_lt_72h = n_partial,
    n_unresolved_total = n_full + n_partial)
})
counts <- do.call(rbind, counts)

# Add the A/B sample comparison to the censoring summary only.
a_log <- read.csv("task3/task3_B/model_comparison/experiment_A/results/training_windows.csv")
a_log <- a_log[a_log$model == "Cox_piecewise", ]
a_log <- a_log[match(format(cfg$months, "%Y-%m"), a_log$test_month), ]
counts$n_train_A <- a_log$n_train
names(counts)[names(counts) == "n_train"] <- "n_train_B"
counts$increase_pct <- round(100 * (counts$n_train_B - counts$n_train_A) / counts$n_train_A, 2)
# n_unresolved_lt_72h already gives B's added count; avoid a duplicate column.
counts <- counts[c("period", "cutoff", "n_train_A", "n_train_B", "increase_pct",
                   "n_unresolved_ge_72h", "n_unresolved_lt_72h", "n_unresolved_total")]
write_result(counts, "training_censoring")
print(counts, row.names = FALSE)
})
