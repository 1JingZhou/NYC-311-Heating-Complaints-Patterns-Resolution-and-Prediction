# Plot and save results, using the same presentation style as Task 3A.
library(ggplot2)
theme_deck <- theme_minimal(base_size = 12) +
  theme(panel.grid.minor = element_blank(), legend.position = "top",
        legend.title = element_blank(), strip.text = element_text(face = "bold"))
save_figure <- function(p, filename, width = 10, height = 6) {
  ggsave(file.path(out, "figures", paste0(filename, ".png")), p,
         width = width, height = height, dpi = 200)
}
monthly_plot <- function(m) {
  long <- do.call(rbind, lapply(c("BCE", "Brier", "AUC"), function(metric)
    data.frame(m[c("model", "test_month")], metric = metric, value = m[[metric]])))
  ggplot(long, aes(test_month, value, color = model, group = model)) +
    geom_line(linewidth = .8) + geom_point(size = 2) +
    facet_wrap(~ metric, scales = "free_y", ncol = 1) +
    labs(x = "Prediction month", y = NULL) + theme_deck
}
calibration_table <- function(pred) {
  pred$bin <- pmin(floor(pred$predicted * 10), 9L)
  parts <- split(pred, interaction(pred$model, pred$bin, drop = TRUE))
  do.call(rbind, lapply(parts, function(z) data.frame(model = z$model[1],
    bin = z$bin[1], n = nrow(z), predicted = mean(z$predicted), actual = mean(z$closed_3d))))
}
save_calibration <- function(pred, prefix = "") {
  cal <- calibration_table(pred)
  write_result(cal, paste0(prefix, "calibration"))
  p <- ggplot(cal, aes(predicted, actual, color = model)) +
    geom_abline(slope = 1, intercept = 0, linetype = "dashed", color = "grey50") +
    geom_line() + geom_point(aes(size = n)) + coord_equal(xlim = c(0, 1), ylim = c(0, 1)) +
    labs(x = "Mean predicted probability", y = "Observed 72-hour closure rate",
         caption = "Fixed probability bins of width 0.1; point size shows complaint count.") + theme_deck
  save_figure(p, paste0(prefix, "calibration"))
}
