# Run from the Project root:
# Rscript --vanilla task3/task3_B/model_comparison/experiment_A/monthly_closure_rates.R
# Read-only reuse of Experiment A's prepared analysis sample and saved rolling
# predictions. No models are fitted, and no existing analysis scripts are sourced.
.libPaths(c(".R-library", .libPaths()))
library(ggplot2)

source_dir <- "task3/task3_B/model_comparison/experiment_A"
output_dir <- file.path(source_dir, "monthly_closure_rates")
comparison <- readRDS(file.path(source_dir, "model_comparison.rds"))
complaints <- comparison$complaints
predictions <- read.csv(file.path(source_dir, "results", "predictions_test.csv"),
                        colClasses = c(unique_key = "character"))
models <- c(Cox = "Cox_piecewise", Logistic = "Logistic", RF = "RF")
months <- format(seq(as.Date("2025-10-01"), as.Date("2026-05-01"),
                     by = "month"), "%Y-%m")
test_months <- months[5:8]
complaints$month <- format(as.Date(complaints$created_day), "%Y-%m")
complaints <- complaints[complaints$month %in% months, ]

# One row per creation month. Rates/probabilities are on the 0-1 scale;
# prediction columns remain NA before the saved test period.
monthly <- do.call(rbind, lapply(months, function(month) {
  d <- complaints[complaints$month == month, ]
  data.frame(month = month, n_actual = nrow(d),
             n_closed_72h = sum(d$closed_3d),
             actual_rate = mean(d$closed_3d))
}))
for (label in names(models)) {
  p <- predictions[predictions$model == models[[label]], ]
  monthly[[paste0(label, "_n")]] <- vapply(months, function(month) {
    n <- sum(p$test_month == month)
    if (n == 0L) NA_integer_ else n
  }, integer(1))
  monthly[[paste0(label, "_mean_probability")]] <- vapply(months, function(month) {
    values <- p$predicted[p$test_month == month]
    if (length(values) == 0L) NA_real_ else mean(values)
  }, numeric(1))
}

plot_data <- data.frame(month = monthly$month, series = "Actual",
                        rate = monthly$actual_rate)
for (label in names(models)) {
  plot_data <- rbind(plot_data, data.frame(month = monthly$month,
    series = label, rate = monthly[[paste0(label, "_mean_probability")]]))
}
plot_data <- plot_data[!is.na(plot_data$rate), ]
plot_data$date <- as.Date(paste0(plot_data$month, "-01"))
plot_data$series <- factor(plot_data$series, levels = c("Actual", names(models)))
month_dates <- as.Date(paste0(months, "-01"))

p <- ggplot(plot_data, aes(date, rate, color = series, linetype = series,
                          shape = series, group = series)) +
  geom_line(linewidth = 0.9) +
  geom_point(size = 2.8) +
  scale_color_manual(values = c(Actual = "#222222", Cox = "#0072B2",
                               Logistic = "#D55E00", RF = "#009E73")) +
  scale_linetype_manual(values = c(Actual = "solid", Cox = "dashed",
                                  Logistic = "dotdash", RF = "longdash")) +
  scale_shape_manual(values = c(Actual = 16, Cox = 17, Logistic = 15, RF = 18)) +
  scale_x_date(breaks = month_dates,
               labels = c("Oct 2025", "Nov", "Dec", "Jan 2026", "Feb", "Mar", "Apr", "May")) +
  scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.1),
                     labels = function(x) paste0(round(x * 100), "%")) +
  labs(title = "Monthly 72-hour closure rates",
       subtitle = "Actual outcomes: Oct 2025-May 2026 | Mean predictions: Feb-May 2026",
       x = "Complaint creation month", y = "Closure rate / predicted probability",
       color = NULL, linetype = NULL, shape = NULL,
       caption = paste("Source: Task 3B Experiment A; Cox = piecewise Cox. Complaint-weighted monthly means.",
         "Actuals use the saved eligible analysis sample; outcomes observed as of June 1, 2026.",
         sep = "\n")) +
  theme_minimal(base_size = 12) +
  theme(panel.grid.minor = element_blank(), legend.position = "top",
        plot.title = element_text(face = "bold"),
        plot.caption = element_text(hjust = 0, size = 9))

dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
write.csv(monthly, file.path(output_dir, "monthly_summary.csv"),
          row.names = FALSE, na = "")
ggsave(file.path(output_dir, "monthly_closure_rates.png"), p,
       width = 11, height = 6.5, dpi = 200, bg = "white")
print(monthly, row.names = FALSE)
cat("Saved plot and monthly summary to", output_dir, "\n")
