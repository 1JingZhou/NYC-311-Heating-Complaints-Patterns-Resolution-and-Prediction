source("task3/task3_B/prediction_helpers.R", encoding = "UTF-8")
cfg <- default_settings()
out <- "task3/task3_B/model_comparison/experiment_A"
make_output(out)
complaints <- load_old_data(mature_only = FALSE)

counts <- lapply(seq_along(cfg$months), function(i) {
  start <- cfg$months[i]
  cutoff <- at_midnight(start)
  train <- complaints[complaints$created_date < cutoff, ]
  known <- label_known(train, cutoff)
  period <- paste(format(cfg$origin, "%Y-%m-%d"),
                  format(start - 1, "%Y-%m-%d"), sep = " to ")
  row <- data.frame(period = period, "train or test" = "train",
    "deleted month" = format(start - 1, "%Y-%m"),
    n_before = nrow(train), n_removed = sum(!known), n_after = sum(known),
    check.names = FALSE)

  if (i == length(cfg$months)) {
    end <- seq(start, by = "month", length.out = 2)[2]
    test <- complaints[complaints$created_day >= start & complaints$created_day < end, ]
    known_test <- label_known(test, cfg$old_as_of)
    row <- rbind(row, data.frame(period = period, "train or test" = "test",
      "deleted month" = format(start, "%Y-%m"),
      n_before = nrow(test), n_removed = sum(!known_test), n_after = sum(known_test),
      check.names = FALSE))
  }
  row
})
write_result(do.call(rbind, counts), "training_exclusions")
