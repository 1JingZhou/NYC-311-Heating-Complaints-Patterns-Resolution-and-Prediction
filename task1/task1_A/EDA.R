# Resolve project paths when running from Project/ or Project/task1_A/.
project_root <- if (file.exists("shared_data/daily_counts.rds")) {
  normalizePath(".")
} else if (file.exists("../shared_data/daily_counts.rds")) {
  normalizePath("..")
}
.libPaths(c(file.path(project_root, ".R-library"), .libPaths()))
library(dplyr)
library(tidyr)
library(ggplot2)


borough_levels <- c("MANHATTAN", "BRONX", "BROOKLYN", "QUEENS", "STATEN ISLAND")
dow_levels <- c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

output_dir <- file.path(project_root, "task1_A", "eda_output")
dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
theme_set(theme_minimal(base_size = 12))


daily <- readRDS(file.path(project_root, "shared_data", "daily_counts.rds"))


# Processing data to match the modeling requirements: factor levels, temp10, and ordering by borough and date.
daily <- daily %>%
  mutate(borough = factor(borough, levels = borough_levels),
         dow = factor(dow, levels = dow_levels),
         temp10 = temp_mean / 10) %>%
  arrange(borough, created_day)


### Plots
# function for plot
save_plot <- function(plot, filename, width = 9, height = 5) {
  # Save directly to PNG without opening R's default graphics device.
  ggsave(file.path(output_dir, filename), plot = plot,
         width = width, height = height, dpi = 300, bg = "white")
}

# Scatterplot: borough complaints ~ temperature, overlaid in one panel
p_scatter <- ggplot(daily, aes(temp10, n_complaints, color = borough)) +
  geom_point(alpha = 0.35, size = 1.5) +
  geom_smooth(method = "loess", formula = y ~ x, se = FALSE,
              linewidth = 0.9) +
  labs(title = "Daily complaints versus temperature by borough",
       subtitle = "Each point represents one borough-day; curves: borough-specific LOESS",
       x = "Daily mean temperature / 10 (10 F units)",
       y = "Borough daily complaints", color = "Borough")
save_plot(p_scatter, "temperature_scatter.png")

# Time plots: borough complaints ~ time; temperature ~ time
time_data <- bind_rows(
  daily %>% transmute(created_day, borough,
                      measure = "n_complaints", value = n_complaints),
  daily %>% distinct(created_day, temp_mean) %>%
    transmute(created_day, measure = "temp_mean", value = temp_mean)
) %>%
  mutate(measure = factor(measure,
                         levels = c("n_complaints", "temp_mean"),
                         labels = c("Daily complaints (count)",
                                    "Daily mean temperature (F)")))
p_time <- ggplot(time_data, aes(created_day, value)) +
  geom_line(data = filter(time_data, measure == "Daily complaints (count)"),
            aes(color = borough), linewidth = 0.5) +
  geom_line(data = filter(time_data, measure == "Daily mean temperature (F)"),
            color = "#666666", linewidth = 0.5) +
  facet_wrap(~measure, ncol = 1, scales = "free_y") +
  scale_x_date(date_breaks = "1 month", date_labels = "%b %Y") +
  labs(title = "Daily heating/hot-water complaints by borough and temperature",
       subtitle = "Borough curves overlaid; daily temperature is shared by all five boroughs",
       x = NULL, y = NULL, color = "Borough")
save_plot(p_time, "time_series.png", height = 7)

# Time plots: one plot per borough, with seven curves for Monday through Sunday.
# Each curve connects the observed daily complaint counts for the same day of week.
# X-axis: week index (Monday-start weeks); Y-axis: complaints on that day.
# Keep observed days in partial weeks; week 1 contains the first observation date.
weekly <- daily %>%
  mutate(
    week_start = lubridate::floor_date(created_day, "week", week_start = 1),
    week = as.integer(week_start - min(week_start)) %/% 7L + 1L
  ) %>%
  arrange(borough, dow, week)

weekly_plots <- setNames(vector("list", length(borough_levels)), borough_levels)
for (borough_name in borough_levels) {
  borough_weekly <- filter(weekly, borough == borough_name)
  p_weekly <- ggplot(borough_weekly,
                     aes(week, n_complaints, color = dow, group = dow)) +
    geom_line(linewidth = 0.8) +
    geom_point(size = 1.3) +
    scale_color_brewer(palette = "Dark2", drop = FALSE) +
    scale_x_continuous(breaks = seq.int(1L, max(weekly$week), by = 2L)) +
    labs(title = paste("Daily complaints by day of week:", borough_name),
         subtitle = paste("Week 1 starts", min(weekly$week_start),
                          "(Monday); each point is an observed day's count"),
         x = "Week", y = "Daily complaints", color = "Day of week")
  weekly_plots[[borough_name]] <- p_weekly
  save_plot(p_weekly,
            paste0("weekly_day_of_week_", tolower(gsub(" ", "_", borough_name)), ".png"),
            width = 12, height = 6)
}
