project_root <- c(".", "..", "../..")[vapply(
  c(".", "..", "../.."),
  function(path) file.exists(file.path(path, "shared_data/daily_counts.rds")),
  logical(1)
)][1]
project_root <- normalizePath(project_root)
.libPaths(c(file.path(project_root, ".R-library"), .libPaths()))
output_dir <- file.path(project_root, "task1", "task1_A")

# Data: set temperature units and reference groups
daily <- readRDS(file.path(project_root, "shared_data/daily_counts.rds"))
daily$temp10 <- daily$temp_mean / 10
daily$borough <- relevel(factor(daily$borough), ref = "MANHATTAN")
daily$dow <- factor(
  daily$dow,
  levels = c("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
)

# Poisson model: assess overdispersion before using negative binomial models
m2_poisson <- glm(
  n_complaints ~ borough + temp10 + dow + day_index,
  family = poisson(link = "log"),
  data = daily
)

dispersion <- sum(residuals(m2_poisson, type = "pearson")^2) /
  df.residual(m2_poisson)

# Full NB GLM: use the same predictors and observations as the Poisson model.
m2_nb <- MASS::glm.nb(
  formula(m2_poisson),
  data = daily,
  link = log
)

poisson_nb_comparison <- data.frame(
  Model = c("Full Poisson", "Full NB"),
  N = c(nobs(m2_poisson), nobs(m2_nb)),
  Residual_df = c(df.residual(m2_poisson), df.residual(m2_nb)),
  Pearson_dispersion = c(
    dispersion,
    sum(residuals(m2_nb, type = "pearson")^2) / df.residual(m2_nb)
  ),
  LogLik = c(as.numeric(logLik(m2_poisson)), as.numeric(logLik(m2_nb))),
  AIC = c(AIC(m2_poisson), AIC(m2_nb)),
  Theta = c(NA_real_, m2_nb$theta)
)

# Negative binomial models: weekday, time trend, and temperature x borough
m0_nb <- MASS::glm.nb(
  n_complaints ~ borough + temp10,
  data = daily
)

m1_nb <- update(m0_nb, . ~ . + dow)
m3_nb <- update(m2_nb, . ~ . + borough:temp10)

# Nonlinearity diagnostic for the adjusted linear-temperature NB GLM:
# log E(Y | X) = beta0 + beta1 * (temperature / 10) + borough + dow + day_index.
# Pearson residual = (Y - mu) / sqrt(mu + mu^2 / theta).
residual_data <- daily[c("created_day", "borough", "temp_mean")]
residual_data$pearson_residual <- as.numeric(residuals(m2_nb, type = "pearson"))
residual_plot <- ggplot2::ggplot(
  residual_data, ggplot2::aes(temp_mean, pearson_residual)
) +
  ggplot2::geom_hline(yintercept = 0, linetype = "dashed", color = "grey40") +
  ggplot2::geom_point(alpha = 0.3, size = 1.3, color = "#35618D") +
  ggplot2::geom_smooth(method = "loess", formula = y ~ x, span = 0.75,
                       se = FALSE, color = "#C44932", linewidth = 1) +
  ggplot2::labs(
    title = "Linear-temperature NB GLM: Pearson residuals",
    subtitle = "Model 2: adjusted for borough, day of week, and linear time trend",
    x = "Daily mean temperature (F)", y = "Pearson residuals",
    caption = paste(
      "Dashed line: zero; red curve: descriptive LOESS smooth.",
      "A U-shape or systematic curvature suggests a temperature relationship missed by the linear term.",
      "Residuals centered near zero support the mean specification; this is not a formal test.",
      sep = "\n"
    )
  ) +
  ggplot2::theme_minimal(base_size = 12) +
  ggplot2::theme(plot.caption = ggplot2::element_text(hjust = 0))
ggplot2::ggsave(file.path(output_dir, "temperature_pearson_residuals.png"),
                residual_plot, width = 10, height = 6, dpi = 300, bg = "white")

# Joint Wald test: weekday differences after adjusting for time trend
dow_terms <- paste0(
  names(coef(m2_nb))[startsWith(names(coef(m2_nb)), "dow")],
  " = 0"
)

weekday_test <- car::linearHypothesis(
  m2_nb,
  dow_terms,
  test = "Chisq"
)

# Interaction tests: do temperature slopes differ across boroughs?
interaction_terms <- paste0(
  grep(":temp10", names(coef(m3_nb)), value = TRUE, fixed = TRUE),
  " = 0"
)

interaction_test <- car::linearHypothesis(
  m3_nb,
  interaction_terms,
  vcov. = sandwich::vcovCL(m3_nb, cluster = daily$created_day),
  test = "Chisq"
)


# Results: Poisson dispersion; negative binomial LRTs, Wald tests, robustness
results <- list(
  "Poisson: Model 2" = summary(m2_poisson),
  "Poisson: Overdispersion" = c(Pearson_dispersion = dispersion),
  "Negative binomial: Full GLM (same predictors as Poisson)" = summary(m2_nb),
  "Overdispersion: Full Poisson versus full NB GLM" = poisson_nb_comparison,

  "Negative binomial: Base model" = summary(m0_nb),
  "Negative binomial: Model 1" = summary(m1_nb),
  "Negative binomial: Model 2" = summary(m2_nb),
  "Negative binomial: Model 3 (temperature x borough)" = summary(m3_nb),
  "Negative binomial: Weekday LRT" = anova(m0_nb, m1_nb),
  "Negative binomial: Time-trend LRT" = anova(m1_nb, m2_nb),
  "Negative binomial: Weekday adjusted for time trend (Wald)" = weekday_test,
  "Negative binomial: Temperature x borough LRT" = anova(m2_nb, m3_nb),
  "Negative binomial: Temperature x borough clustered Wald" = interaction_test
)

# PDF export: print each section with automatic pagination
export_pdf <- function(results, file) {
  old_options <- options(width = 110)
  on.exit(options(old_options), add = TRUE)

  pdf(file, width = 8.3, height = 11.7)
  on.exit(dev.off(), add = TRUE)

  for (title in names(results)) {
    lines <- capture.output(print(results[[title]]))
    pages <- split(lines, ceiling(seq_along(lines) / 42))

    for (i in seq_along(pages)) {
      grid::grid.newpage()
      heading <- if (i == 1) title else paste(title, "(continued)")

      grid::grid.text(
        heading,
        x = 0.04, y = 0.95,
        just = c("left", "top"),
        gp = grid::gpar(fontsize = 13, fontface = "bold")
      )

      grid::grid.text(
        paste(pages[[i]], collapse = "\n"),
        x = 0.04, y = 0.89,
        just = c("left", "top"),
        gp = grid::gpar(
          fontfamily = "mono",
          fontsize = 9,
          lineheight = 1.15
        )
      )
    }
  }
  print(residual_plot)
}

# Save results in the project folder
export_pdf(results, file.path(output_dir, "model_tests.pdf"))
