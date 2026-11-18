# Task 3A: daily complaint volume prediction (NB GLM vs random forest)
# Run from the project folder that contains shared_data/

library(tidyverse)
library(MASS)
library(randomForest)

select <- dplyr::select
set.seed(2026)

OUT <- "task3a_outputs"
dir.create(OUT, showWarnings = FALSE)

THRESHOLD <- 50

d <- readRDS("shared_data/daily_counts.rds") %>%
  arrange(borough, created_day) %>%
  group_by(borough) %>%
  mutate(temp_change = temp_mean - lag(temp_mean)) %>%
  ungroup() %>%
  mutate(
    # Legacy fixed-window comparison; the current proposal uses task3_A/ monthly windows.
    split = if_else(created_day <= as.Date("2026-01-31"), "train", "test"),
    cold    = pmax(THRESHOLD - temp_mean, 0),
    warm    = pmax(temp_mean - THRESHOLD, 0),
    log_lag1 = log1p(n_lag1),
    log_lag7 = log1p(n_lag7_mean)
  )

train <- d %>% filter(split == "train", !is.na(n_lag7_mean))
test  <- d %>% filter(split == "test")

cat("Train rows:", nrow(train), " (", n_distinct(train$created_day), "days )\n")
cat("Test rows :", nrow(test),  " (", n_distinct(test$created_day),  "days )\n")
cat("Temperature range  train:", range(train$temp_mean), "  test:", range(test$temp_mean), "\n")

f_nb_A <- n_complaints ~ borough + cold + warm + temp_change + dow
f_rf_A <- n_complaints ~ borough + temp_mean + temp_change + dow

f_nb_B <- update(f_nb_A, . ~ . + log_lag1 + log_lag7)
f_rf_B <- update(f_rf_A, . ~ . + n_lag1 + n_lag7_mean)

nb_A <- glm.nb(f_nb_A, data = train)
nb_B <- glm.nb(f_nb_B, data = train)
rf_A <- randomForest(f_rf_A, data = train, ntree = 500, importance = TRUE)
rf_B <- randomForest(f_rf_B, data = train, ntree = 500, importance = TRUE)

cat("\nNB theta  A:", round(nb_A$theta, 2), "  B:", round(nb_B$theta, 2), "\n")

pred <- test %>%
  select(borough, created_day, split, n_complaints) %>%
  mutate(
    `Naive (yesterday)`   = test$n_lag1,
    `NB GLM - weather`    = predict(nb_A, test, type = "response"),
    `RF - weather`        = predict(rf_A, test),
    `NB GLM - + recent`   = predict(nb_B, test, type = "response"),
    `RF - + recent`       = predict(rf_B, test)
  )

pred_long <- pred %>%
  pivot_longer(-c(borough, created_day, split, n_complaints),
               names_to = "model", values_to = "predicted") %>%
  mutate(error = predicted - n_complaints,
         month = format(created_day, "%b"))

write_csv(pred, file.path(OUT, "predictions_test.csv"))

model_order <- c("Naive (yesterday)", "NB GLM - weather", "RF - weather",
                 "NB GLM - + recent", "RF - + recent")

metrics <- pred_long %>%
  group_by(model) %>%
  summarise(RMSE = sqrt(mean(error^2)),
            MAE  = mean(abs(error)),
            Bias = mean(error),
            .groups = "drop") %>%
  mutate(model = factor(model, levels = model_order)) %>%
  arrange(model)

cat("\n=== Test-set accuracy (borough-day, Feb-May 2026) ===\n")
print(metrics %>% mutate(across(where(is.numeric), ~ round(.x, 1))))
write_csv(metrics, file.path(OUT, "metrics_overall.csv"))

metrics_borough <- pred_long %>%
  group_by(model, borough) %>%
  summarise(MAE = mean(abs(error)), mean_actual = mean(n_complaints), .groups = "drop") %>%
  mutate(model = factor(model, levels = model_order)) %>%
  arrange(borough, model)
write_csv(metrics_borough, file.path(OUT, "metrics_by_borough.csv"))

bias_month <- pred_long %>%
  group_by(model, month) %>%
  summarise(Bias = mean(error), .groups = "drop") %>%
  pivot_wider(names_from = month, values_from = Bias) %>%
  select(model, Feb, Mar, Apr, May) %>%
  mutate(model = factor(model, levels = model_order)) %>%
  arrange(model)
cat("\n=== Mean error by month (predicted - actual; + = over-prediction) ===\n")
print(bias_month %>% mutate(across(where(is.numeric), ~ round(.x, 1))))
write_csv(bias_month, file.path(OUT, "bias_by_month.csv"))

days  <- sort(unique(pred$created_day))
n_day <- length(days)
BLOCK <- 7
B     <- 2000

abs_err_day <- pred_long %>%
  group_by(created_day, model) %>%
  summarise(ae = sum(abs(error)), n = n(), .groups = "drop") %>%
  pivot_wider(names_from = model, values_from = ae) %>%
  arrange(created_day)

boot_mae_diff <- function(m1, m2) {
  starts <- 1:(n_day - BLOCK + 1)
  n_blocks <- ceiling(n_day / BLOCK)
  diffs <- replicate(B, {
    idx <- unlist(lapply(sample(starts, n_blocks, replace = TRUE),
                         function(s) s:(s + BLOCK - 1)))[1:n_day]
    sum(abs_err_day[[m1]][idx] - abs_err_day[[m2]][idx]) / sum(abs_err_day$n[idx])
  })
  point <- sum(abs_err_day[[m1]] - abs_err_day[[m2]]) / sum(abs_err_day$n)
  tibble(comparison = paste(m1, "minus", m2),
         MAE_diff = point,
         lower_95 = quantile(diffs, 0.025),
         upper_95 = quantile(diffs, 0.975))
}

boot_res <- bind_rows(
  boot_mae_diff("NB GLM - + recent", "Naive (yesterday)"),
  boot_mae_diff("NB GLM - + recent", "RF - + recent"),
  boot_mae_diff("NB GLM - + recent", "NB GLM - weather")
)
cat("\n=== MAE difference, 95% moving-block bootstrap CI (negative = first model better) ===\n")
print(boot_res %>% mutate(across(where(is.numeric), ~ round(.x, 1))))
write_csv(boot_res, file.path(OUT, "bootstrap_mae_diff.csv"))

rr <- tibble(term = names(coef(nb_B)),
             estimate = coef(nb_B),
             se = sqrt(diag(vcov(nb_B)))) %>%
  mutate(rate_ratio = exp(estimate),
         rr_lower = exp(estimate - 1.96 * se),
         rr_upper = exp(estimate + 1.96 * se))
cat("\n=== NB GLM (+ recent volume): rate ratios ===\n")
print(rr %>% mutate(across(where(is.numeric), ~ round(.x, 3))))
write_csv(rr, file.path(OUT, "nb_best_rate_ratios.csv"))

cat("\nPer 10 F drop in temperature vs yesterday:",
    round(exp(-10 * coef(nb_B)["temp_change"]), 2), "x complaints\n")
cat("Per 10 F colder (below 50 F):", round(exp(10 * coef(nb_B)["cold"]), 2), "x complaints\n")

rf_imp <- importance(rf_B) %>% as.data.frame() %>% rownames_to_column("feature") %>%
  arrange(desc(`%IncMSE`))
write_csv(rf_imp, file.path(OUT, "rf_importance.csv"))

col_actual <- "#1F2A3C"
col_nb     <- "#009690"
col_rf     <- "#D2691E"
col_naive  <- "#8A94A3"

theme_deck <- theme_minimal(base_size = 13) +
  theme(panel.grid.minor = element_blank(),
        panel.grid.major.x = element_blank(),
        panel.grid.major.y = element_line(color = "#E3E6EA", linewidth = 0.4),
        strip.text = element_text(face = "bold", size = 13, hjust = 0),
        legend.position = "top", legend.title = element_blank(),
        plot.title.position = "plot")

city <- pred_long %>%
  group_by(created_day, model) %>%
  summarise(actual = sum(n_complaints), predicted = sum(predicted), .groups = "drop") %>%
  filter(model != "Naive (yesterday)") %>%
  mutate(features = if_else(str_detect(model, "recent"),
                             "B. Weather + calendar + recent volume",
                             "A. Weather + calendar only"),
         method = if_else(str_detect(model, "^NB"), "NB GLM", "Random forest"))

actual_city <- city %>% distinct(created_day, features, actual)

p1 <- ggplot() +
  geom_line(data = actual_city, aes(created_day, actual, color = "Actual"), linewidth = 0.6) +
  geom_line(data = city, aes(created_day, predicted, color = method), linewidth = 0.8) +
  facet_wrap(~ features, ncol = 1) +
  scale_color_manual(values = c("Actual" = col_actual, "NB GLM" = col_nb, "Random forest" = col_rf),
                     breaks = c("Actual", "NB GLM", "Random forest")) +
  scale_y_continuous(labels = scales::comma) +
  scale_x_date(date_breaks = "1 month", date_labels = "%b") +
  labs(x = NULL, y = "Citywide complaints per day") +
  theme_deck
ggsave(file.path(OUT, "fig1_forecast_vs_actual.png"), p1, width = 9, height = 5.6, dpi = 200)

p2 <- pred_long %>%
  filter(model != "Naive (yesterday)") %>%
  group_by(model, month) %>%
  summarise(Bias = mean(error), .groups = "drop") %>%
  mutate(month = factor(month, levels = c("Feb", "Mar", "Apr", "May")),
         method = if_else(str_detect(model, "^NB"), "NB GLM", "Random forest"),
         features = factor(if_else(str_detect(model, "recent"), "+ recent volume", "Weather only"),
                           levels = c("Weather only", "+ recent volume"))) %>%
  ggplot(aes(month, Bias, fill = method)) +
  geom_col(position = position_dodge(width = 0.75), width = 0.7) +
  geom_hline(yintercept = 0, color = col_actual, linewidth = 0.4) +
  facet_wrap(~ features) +
  scale_fill_manual(values = c("NB GLM" = col_nb, "Random forest" = col_rf)) +
  labs(x = NULL, y = "Mean error per borough-day\n(predicted - actual)") +
  theme_deck
ggsave(file.path(OUT, "fig2_bias_by_month.png"), p2, width = 9, height = 4.5, dpi = 200)

p3 <- metrics %>%
  mutate(model = fct_rev(model),
         group = case_when(str_detect(model, "^NB") ~ "NB GLM",
                           str_detect(model, "^RF") ~ "Random forest",
                           TRUE ~ "Baseline")) %>%
  ggplot(aes(MAE, model, fill = group)) +
  geom_col(width = 0.6) +
  geom_text(aes(label = round(MAE, 1)), hjust = -0.15, size = 4.2, color = col_actual) +
  scale_fill_manual(values = c("NB GLM" = col_nb, "Random forest" = col_rf, "Baseline" = col_naive)) +
  scale_x_continuous(expand = expansion(mult = c(0, 0.15))) +
  labs(x = "Test MAE (complaints per borough-day)", y = NULL) +
  theme_deck + theme(legend.position = "none", panel.grid.major.y = element_blank())
ggsave(file.path(OUT, "fig3_mae_by_model.png"), p3, width = 8, height = 3.6, dpi = 200)

cat("\nOutputs written to", OUT, ":\n"); print(list.files(OUT))
