.libPaths(c(".R-library", .libPaths()))
library(MASS)
library(randomForest)
library(ggplot2)
source("task3/task3_A/prediction_helpers.R", encoding = "UTF-8")
source("task3/task3_A/plot_helpers.R", encoding = "UTF-8")

# Read the fitted model
saved_model <- readRDS("task3/task3_A/model_followup/models/final_model.rds")
final_model <- saved_model$model
cfg <- saved_model$config

out <- "task3/task3_A/new_season"
dir.create(file.path(out, "results"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(out, "figures"), recursive = TRUE, showWarnings = FALSE)

# Prepare new heating season data
new_raw <- readRDS(cfg$new_data)
complete_through <- attr(new_raw, "complete_through")
new_daily <- prepare_data(new_raw, season_start = as.Date("2026-10-01"))
new_test <- new_daily[new_daily$created_day >= as.Date("2026-10-01"), ]
new_pred <- prediction_rows(final_model, new_test, "Train Oct-May")

# Additional frozen fit with the same model settings, trained through January.
old_daily <- prepare_data(readRDS("shared_data/daily_counts.rds"))
train_start <- if (saved_model$recent) cfg$recent_train_start else cfg$origin
short_train <- old_daily[old_daily$created_day >= train_start &
                          old_daily$created_day <= as.Date("2026-01-31"), ]
short_model <- fit_model(saved_model$model_type, short_train, saved_model$recent)
short_pred <- prediction_rows(short_model, new_test, "Train Oct-Jan")
write_result(data.frame(model = c("Train Oct-May", "Train Oct-Jan"),
  train_start = train_start,
  train_end = c(saved_model$train_end, as.Date("2026-01-31"))), "training_windows")
saveRDS(list(model = short_model, model_type = saved_model$model_type,
  recent = saved_model$recent, train_start = train_start,
  train_end = as.Date("2026-01-31"), config = cfg), file.path(out, "january_model.rds"))


# Predict today's count using yesterday's actual count.
naive_pred <- new_pred
naive_pred$model <- "Naive (yesterday)"
naive_pred$predicted <- new_test$n_lag1
naive_pred$error <- naive_pred$predicted - naive_pred$n_complaints
new_pred <- rbind(new_pred, short_pred, naive_pred)
write_result(new_pred, "new_season_predictions_test")
overall_metrics <- metrics(new_pred)
write_result(overall_metrics, "new_season_metrics_overall")
write_result(metrics(new_pred, c("model", "borough")), "new_season_metrics_by_borough")
write_result(metrics(new_pred, c("model", "test_month")), "new_season_metrics_by_month")
new_status <- paste("Evaluated through", complete_through, "with frozen parameters.")
save_figure(borough_plot(new_pred), "new_season_forecast", width = 14, height = 12)

# Compare squared prediction errors for each borough-day without aggregation.
squared_errors <- new_pred
squared_errors$squared_error <- squared_errors$error^2
squared_errors$borough <- factor(squared_errors$borough, levels = boroughs)
squared_errors$method <- squared_errors$model
squared_error_plot <- ggplot(squared_errors,
                            aes(created_day, squared_error, color = method)) +
  geom_line(linewidth = .65) +
  facet_wrap(~borough, ncol = 1, scales = "free_y") +
  scale_color_manual(values = c("Train Oct-May" = "#009690",
                               "Train Oct-Jan" = "#0072B2", "Naive (yesterday)" = "#D55E00")) +
  scale_x_date(date_breaks = "1 week", date_labels = "%b %d") +
  scale_y_continuous(labels = scales::label_number(big.mark = ",")) +
  labs(title = "Daily Squared Error Comparison",
       subtitle = "New heating season | Each borough-day: (predicted - actual)^2",
       x = NULL, y = "Squared error (complaints squared)",
       caption = "Lower is better. Vertical scales vary by borough.") +
  theme_deck
save_figure(squared_error_plot, "new_season_daily_squared_error_comparison",
            width = 12, height = 12)

results <- list("Model" = saved_model$model_type, "Recent volume" = saved_model$recent,
  "New season status" = new_status, "New season errors" = overall_metrics)
print(results)
