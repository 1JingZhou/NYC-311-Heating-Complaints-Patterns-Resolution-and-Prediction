project_root <- c(".", "..", "../..")[vapply(
  c(".", "..", "../.."),
  function(path) file.exists(file.path(path, "shared_data/daily_counts.rds")),
  logical(1)
)][1]
project_root <- normalizePath(project_root)
.libPaths(c(file.path(project_root, ".R-library"), .libPaths()))
output_dir <- file.path(project_root, "task1", "task1_B")
dir.create(file.path(output_dir, "figures"), showWarnings = FALSE)
dir.create(file.path(output_dir, "results"), showWarnings = FALSE)

library(ggplot2)

# Data
dc <- readRDS(file.path(project_root, "shared_data/daily_counts.rds"))
dc$temp10 <- dc$temp_mean / 10
dc$borough <- relevel(factor(dc$borough), ref = "MANHATTAN")
dc$dow <- factor(dc$dow, levels = c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"))

save_result <- function(result, filename) {
  write.csv(result, file.path(output_dir, "results", filename), row.names = FALSE)
}

save_plot <- function(plot, filename, width = 9, height = 5) {
  ggsave(file.path(output_dir, "figures", filename), plot,
         width = width, height = height, dpi = 300, bg = "white")
}

# Linear models
f_base <- n_complaints ~ borough + temp10 + dow + day_index
f_int <- n_complaints ~ borough * temp10 + dow + day_index
m0 <- MASS::glm.nb(f_base, data = dc)
m1 <- MASS::glm.nb(f_int, data = dc)

# Borough slopes
slope_data <- data.frame(
  borough = factor(levels(dc$borough), levels = levels(dc$borough)),
  temp10 = 0, dow = factor("Mon", levels = levels(dc$dow)), day_index = 0
)
X0 <- model.matrix(delete.response(terms(m1)), slope_data)
slope_data$temp10 <- 1
X1 <- model.matrix(delete.response(terms(m1)), slope_data)
L <- X1 - X0
V <- sandwich::vcovCL(m1, cluster = dc$created_day)
slope <- as.numeric(L %*% coef(m1))
se <- sqrt(diag(L %*% V %*% t(L)))
slopes <- data.frame(
  borough = levels(dc$borough), rr_10F_colder = exp(-slope),
  lo = exp(-slope - 1.96 * se), hi = exp(-slope + 1.96 * se)
)
save_result(slopes, "borough_slopes_rate_ratio.csv")

p_forest <- ggplot(slopes, aes(rr_10F_colder, reorder(borough, rr_10F_colder))) +
  geom_pointrange(aes(xmin = lo, xmax = hi), color = "#35618D") +
  geom_vline(xintercept = 1, linetype = "dashed") +
  labs(title = "Temperature sensitivity by borough",
       subtitle = "Date-clustered 95% confidence intervals",
       x = "Complaint rate ratio for a 10 F drop in temperature", y = NULL) +
  theme_minimal(base_size = 12)
save_plot(p_forest, "b3_forest_slopes.png")

# Separate borough models
sep <- do.call(rbind, lapply(split(dc, dc$borough), function(data) {
  m <- MASS::glm.nb(n_complaints ~ temp10 + dow + day_index, data = data)
  V <- sandwich::vcovCL(m, cluster = data$created_day)
  slope <- coef(m)["temp10"]
  se <- sqrt(V["temp10", "temp10"])
  data.frame(borough = as.character(data$borough[1]), rr_10F_colder = exp(-slope),
             lo = exp(-slope - 1.96 * se), hi = exp(-slope + 1.96 * se))
}))
save_result(sep, "borough_slopes_separate_fits.csv")

# Spline models
f_ns <- n_complaints ~ borough + splines::ns(temp_mean, df = 3) + dow + day_index
f_ns_in <- n_complaints ~ borough * splines::ns(temp_mean, df = 3) + dow + day_index
m2 <- MASS::glm.nb(f_ns, data = dc)
m3 <- MASS::glm.nb(f_ns_in, data = dc)

spline_tests <- list(
  "Common linear vs common spline" = lmtest::lrtest(m0, m2),
  "Common spline vs borough-specific spline" = lmtest::lrtest(m2, m3),
  "Borough-specific linear vs spline" = lmtest::lrtest(m1, m3)
)
spline_lrt <- do.call(rbind, lapply(names(spline_tests), function(name) {
  test <- spline_tests[[name]]
  data.frame(comparison = name, chisq = test$Chisq[2],
             df = test$Df[2], p = test$`Pr(>Chisq)`[2])
}))
save_result(spline_lrt, "spline_lrt.csv")

# Threshold models
f_broken <- function(cc, interaction = FALSE) {
  borough_term <- if (interaction) "borough * temp10" else "borough + temp10"
  as.formula(paste("n_complaints ~", borough_term,
                   "+ I(pmax(temp10 -", cc / 10, ", 0)) + dow + day_index"))
}

threshold_search <- function(data) {
  limits <- quantile(data$temp_mean, c(0.1, 0.9))
  candidates <- seq(floor(limits[1]), ceiling(limits[2]))
  aic <- vapply(candidates, function(cc) {
    m <- MASS::glm.nb(f_broken(cc), data = data)
    AIC(m)
  }, numeric(1))
  data.frame(c_F = candidates, AIC = aic)
}

profile_c <- threshold_search(dc)
best_c <- profile_c$c_F[which.min(profile_c$AIC)]
m4 <- MASS::glm.nb(f_broken(best_c), data = dc)
m5 <- MASS::glm.nb(f_broken(best_c, interaction = TRUE), data = dc)
save_result(profile_c, "threshold_profile_aic.csv")

p_profile <- ggplot(profile_c, aes(c_F, AIC)) +
  geom_line(color = "#35618D") +
  geom_point(color = "#35618D") +
  geom_vline(xintercept = best_c, linetype = "dashed") +
  labs(title = "Threshold search", x = "Candidate threshold (F)", y = "AIC") +
  theme_minimal(base_size = 12)
save_plot(p_profile, "b4_threshold_profile.png")

b4 <- coef(m4)
V4 <- sandwich::vcovCL(m4, cluster = dc$created_day)
hinge <- grep("pmax", names(b4), value = TRUE)
slope <- c(b4["temp10"], b4["temp10"] + b4[hinge])
se <- sqrt(c(V4["temp10", "temp10"],
             V4["temp10", "temp10"] + V4[hinge, hinge] + 2 * V4["temp10", hinge]))
threshold_slopes <- data.frame(
  threshold_F = best_c, interval = c("Below threshold", "Above threshold"),
  rr_10F_colder = exp(-slope), lo = exp(-slope - 1.96 * se), hi = exp(-slope + 1.96 * se)
)
save_result(threshold_slopes, "threshold_slopes.csv")

# Model comparison
fits <- list(
  "M0 common linear" = m0, "M1 borough-specific linear" = m1,
  "M2 common spline" = m2, "M3 borough-specific spline" = m3,
  "M4 common broken-stick" = m4, "M5 borough slopes + threshold" = m5
)
insample <- data.frame(
  model = names(fits),
  logLik = vapply(fits, function(m) as.numeric(logLik(m)), numeric(1)),
  df = vapply(fits, function(m) attr(logLik(m), "df"), numeric(1)),
  AIC = vapply(fits, AIC, numeric(1)), BIC = vapply(fits, BIC, numeric(1))
)
insample$dAIC <- insample$AIC - min(insample$AIC)
insample$dBIC <- insample$BIC - min(insample$BIC)
save_result(insample, "model_comparison_insample.csv")

# Validation
dates <- sort(unique(dc$created_day))
dc$fold <- as.integer(cut(match(dc$created_day, dates), breaks = 6, labels = FALSE))
dc$split <- ifelse(dc$created_day < as.Date("2026-02-01"), "train", "test")
predictions <- list()
validation_windows <- list()
for (k in 1:7) {
  test_rows <- if (k <= 6) dc$fold == k else dc$split == "test"
  train <- dc[!test_rows, ]
  test <- dc[test_rows, ]
  scheme <- if (k <= 6) "Blocked 6-fold by date" else "Train Oct-Jan, test Feb-May"
  profile <- threshold_search(train)
  threshold <- profile$c_F[which.min(profile$AIC)]
  specs <- lapply(fits, formula)
  specs[[5]] <- f_broken(threshold)
  specs[[6]] <- f_broken(threshold, interaction = TRUE)
  validation_windows[[k]] <- data.frame(
    scheme = scheme, fold = k, n_train = nrow(train), n_test = nrow(test),
    train_start = min(train$created_day), train_end = max(train$created_day),
    test_start = min(test$created_day), test_end = max(test$created_day), threshold_F = threshold
  )
  for (name in names(specs)) {
    m <- MASS::glm.nb(specs[[name]], data = train)
    mu <- as.numeric(predict(m, newdata = test, type = "response"))
    predictions[[length(predictions) + 1]] <- data.frame(
      scheme = scheme, fold = k, model = name, created_day = test$created_day,
      borough = test$borough, observed = test$n_complaints, predicted = mu
    )
  }
}
predictions <- do.call(rbind, predictions)
heldout <- do.call(rbind, lapply(split(predictions, list(predictions$scheme, predictions$model)), function(data) {
  data.frame(scheme = data$scheme[1], model = data$model[1], n_pred = nrow(data),
             RMSE = sqrt(mean((data$observed - data$predicted)^2)),
             MAE = mean(abs(data$observed - data$predicted)))
}))
save_result(heldout, "model_comparison_heldout.csv")
save_result(do.call(rbind, validation_windows), "validation_windows.csv")
save_result(predictions, "heldout_predictions.csv")

# Fitted curves
tref <- median(dc$temp_mean)
q <- quantile(dc$temp_mean, c(0.05, 0.95))
grid <- expand.grid(borough = levels(dc$borough), temp_mean = seq(floor(q[1]), ceiling(q[2])))
grid$borough <- factor(grid$borough, levels = levels(dc$borough))
grid$temp10 <- grid$temp_mean / 10
grid$dow <- factor("Wed", levels = levels(dc$dow))
grid$day_index <- median(dc$day_index)
ref <- grid
ref$temp_mean <- tref
ref$temp10 <- tref / 10
curves <- do.call(rbind, lapply(c(2, 4, 6), function(i) {
  data <- grid
  data$rel <- exp(predict(fits[[i]], newdata = data, type = "link") -
                   predict(fits[[i]], newdata = ref, type = "link"))
  data$model <- names(fits)[i]
  data
}))
p_curves <- ggplot(curves, aes(temp_mean, rel, color = model)) +
  geom_line() +
  geom_hline(yintercept = 1, linetype = "dashed") +
  facet_wrap(~ borough) +
  scale_y_log10() +
  labs(title = "Fitted temperature effects by borough", x = "Daily mean temperature (F)",
       y = paste("Expected complaints relative to", tref, "F"), color = "Model") +
  theme_minimal(base_size = 12) +
  theme(legend.position = "bottom")
save_plot(p_curves, "b5_fitted_curves.png", width = 10, height = 6)
save_result(curves, "fitted_curves.csv")

print(insample, row.names = FALSE)
print(heldout, row.names = FALSE)
