if (!dir.exists("shared_data") && dir.exists("../shared_data")) setwd("..")
source("task2/task2_reproduce.R")
if (!file.exists(file.path(task2_work, "results/reproduce/reproduction_gate.txt"))) {
  run_reproduction()
}

# Data
full <- readRDS(file.path(task2_work, "results/reproduce/results.rds"))
d <- read_data()
daily <- as.data.frame(readRDS("shared_data/daily_counts.rds"))
key <- paste(daily$borough, daily$created_day)

# Lagged counts
idx <- match(paste(d$borough, d$created_day), key)
d$n_lag1 <- daily$n_lag1[idx]
d$city_n_lag7_mean <- daily$city_n_lag7_mean[idx]
d$log_n_lag1 <- log1p(d$n_lag1)
d$log_city_n_lag7_mean <- log1p(d$city_n_lag7_mean)
keep <- complete.cases(d[c("log_n_lag1", "log_city_n_lag7_mean")])
flow <- data.frame(
  full = nrow(d),
  excluded = sum(!keep),
  used = sum(keep),
  excluded_events = sum(d$event[!keep]),
  first_used = as.character(min(d$created_day[keep]))
)
dir.create(file.path(task2_work, "results/adjusted"), recursive = TRUE, showWarnings = FALSE)
write_csv(flow, "lag_sample_flow", file.path(task2_work, "results/adjusted"))
write_csv(
  aggregate(cbind(excluded = as.integer(!keep), included = as.integer(keep)) ~ borough, d, sum),
  "sample_by_borough",
  file.path(task2_work, "results/adjusted")
)
d <- d[keep, ]

# Models
matched <- analyse(d, base_rhs, file.path(task2_work, "results/matched_base"))
rhs <- paste(base_rhs, "+ log_n_lag1 + log_city_n_lag7_mean")
adj <- analyse(d, rhs, file.path(task2_work, "results/adjusted"))

# Model comparison
compare <- function(f, b, a, model) {
  i <- grep("^borough", a$term)
  j <- match(a$term[i], b$term)
  k <- match(a$term[i], f$term)
  data.frame(
    model = model,
    term = a$term[i],
    full_ratio = f$ratio[k],
    base_ratio = b$ratio[j],
    base_lower = b$lower[j],
    base_upper = b$upper[j],
    base_p = b$p[j],
    adjusted_ratio = a$ratio[i],
    adjusted_lower = a$lower[i],
    adjusted_upper = a$upper[i],
    adjusted_p = a$p[i],
    percent_HR_change = 100 * (a$ratio[i] / b$ratio[j] - 1),
    significance_changed = (b$p[j] < .05) != (a$p[i] < .05),
    direction_changed = (b$ratio[j] > 1) != (a$ratio[i] > 1)
  )
}
comparison <- rbind(
  compare(full$cox, matched$cox, adj$cox, "Cox"),
  compare(full$linear, matched$linear, adj$linear, "Linear")
)
write_csv(comparison, "borough_comparison", file.path(task2_work, "results/adjusted"))
pc <- do.call(
  rbind,
  lapply(
    c("0-1", "1-3", "3-7", "7+"),
    function(k) {
      compare(
        subset(full$piecewise, period == k),
        subset(matched$piecewise, period == k),
        subset(adj$piecewise, period == k),
        paste("Piecewise", k)
      )
    }
  )
)
write_csv(pc, "piecewise_comparison", file.path(task2_work, "results/adjusted"))
controls <- list(
  cox = subset(adj$cox, grepl("^log_", term)),
  linear = subset(adj$linear, grepl("^log_", term)),
  cor = cor(d$log_n_lag1, d$log_city_n_lag7_mean)
)
write_csv(
  rbind(
    data.frame(model = "Cox", controls$cox),
    data.frame(model = "Linear", controls$linear)
  ),
  "control_effects",
  file.path(task2_work, "results/adjusted")
)
print(comparison, row.names = FALSE)
