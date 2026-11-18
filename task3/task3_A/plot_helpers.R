### Functions for plotting and saving results

library(ggplot2)
theme_deck <- theme_minimal(base_size = 12) +
  theme(panel.grid.minor = element_blank(), legend.position = "top",
        legend.title = element_blank(), strip.text = element_text(face = "bold"))
save_figure <- function(p, filename, width = 10, height = 6) {
  ggsave(file.path(out, "figures", paste0(filename, ".png")), p, width = width, height = height, dpi = 200)
}
borough_plot <- function(p) {
  # Keep borough-day predictions; share the y-axis across models within each borough.
  p$borough <- factor(p$borough, levels = boroughs)
  ggplot(p, aes(created_day)) +
    geom_line(aes(y = n_complaints, color = "Actual"), linewidth = .55) +
    geom_line(aes(y = predicted, color = "Predicted"), linewidth = .65) +
    facet_grid(borough ~ model, scales = "free_y") +
    scale_color_manual(values = c(Actual = "#1F2A3C", Predicted = "#009690")) +
    scale_x_date(date_breaks = "1 month", date_labels = "%b\n%Y") +
    labs(x = NULL, y = "Complaints per day in each borough") + theme_deck
}
