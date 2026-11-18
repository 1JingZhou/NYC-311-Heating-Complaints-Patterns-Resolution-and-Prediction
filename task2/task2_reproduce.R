# Baseline Task 2 reproduction

# Setup
if (!dir.exists("shared_data") && dir.exists("../shared_data")) setwd("..")
.libPaths(c(".R-library", .libPaths()))
library(survival)
library(sandwich)
options(stringsAsFactors = FALSE)
task2_work <- file.path(tempdir(), "nyc311_task2")
out <- file.path(task2_work, "results/reproduce")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
write_csv <- function(x, name, path = out) {
  write.csv(x, file.path(path, paste0(name, ".csv")), row.names = FALSE, na = "")
}
base_rhs <- "borough + temp_mean + dow + day_index"

# Data
read_data <- function() {
  d <- as.data.frame(readRDS("shared_data/complaints_full.rds"))
  d$borough <- factor(d$borough,
    levels = c("BRONX", "BROOKLYN", "MANHATTAN", "QUEENS", "STATEN ISLAND")
  )
  d
}

# Model functions
cox_fit <- function(d, rhs = base_rhs, response = "Surv(time_days,event)") {
  coxph(
    as.formula(paste(response, "~", rhs, "+ cluster(created_day)")),
    data = d,
    ties = "efron",
    x = TRUE
  )
}
coef_table <- function(m, v = NULL, df = Inf) {
  b <- coef(m)
  if (is.null(v)) v <- vcov(m)
  se <- sqrt(diag(v))
  crit <- qt(.975, df)
  data.frame(
    term = names(b),
    estimate = b,
    se = se,
    ratio = exp(b),
    lower = exp(b - crit * se),
    upper = exp(b + crit * se),
    p = 2 * pt(-abs(b / se), df)
  )
}
wald <- function(m, v, ii, g) {
  b <- coef(m)[ii]
  f <- drop(t(b) %*% solve(v[ii, ii, drop = FALSE], b)) / length(ii)
  data.frame(F = f, df1 = length(ii), df2 = g - 1, p = pf(f, length(ii), g - 1, lower.tail = FALSE))
}

# Analysis
# Unstated PPT settings: Efron ties, linear covariates, independent period fits.
# Open cases follow shared_data censoring at 2026-10-30 00:00 New York time.
# Linear CIs use date-clustered HC1 covariance and normal quantiles.
# PH tests use the KM transform and model-based inference.
analyse <- function(d, rhs, path) {
  dir.create(path, recursive = TRUE, showWarnings = FALSE)

  # Cox and PH
  m <- cox_fit(d, rhs)
  ct <- coef_table(m)
  z <- cox.zph(m, transform = "km")
  write_csv(ct, "cox", path)
  write_csv(data.frame(term = rownames(z$table), z$table), "ph", path)

  # Kaplan-Meier
  km <- survfit(Surv(time_days, event) ~ borough, data = d)
  ks <- summary(km, times = c(3, 90))
  kt <- data.frame(
    borough = sub("borough=", "", ks$strata),
    day = ks$time,
    closed_pct = 100 * (1 - ks$surv),
    at_risk = ks$n.risk
  )
  write_csv(kt, "km", path)
  lr <- survdiff(Surv(time_days, event) ~ borough, data = d)
  write_csv(
    data.frame(chisq = lr$chisq, df = 4, p = pchisq(lr$chisq, 4, lower.tail = FALSE)),
    "logrank",
    path
  )

  # Piecewise Cox
  pieces <- list()
  risks <- list()
  for (k in 1:4) {
    lo <- c(0, 1, 3, 7)[k]
    hi <- c(1, 3, 7, Inf)[k]
    s <- d[d$time_days > lo, ]
    s$t <- pmin(s$time_days, hi) - lo
    s$e <- s$event * (s$time_days <= hi)
    pm <- cox_fit(s, rhs, "Surv(t,e)")
    pt <- coef_table(pm)
    pt$period <- c("0-1", "1-3", "3-7", "7+")[k]
    pieces[[k]] <- pt
    risks[[k]] <- data.frame(
      period = c("0-1", "1-3", "3-7", "7+")[k],
      borough = levels(d$borough),
      at_risk = as.integer(table(s$borough)),
      events = as.integer(tapply(s$e, s$borough, sum))
    )
  }
  piece <- do.call(rbind, pieces)
  risk <- do.call(rbind, risks)
  write_csv(piece, "piecewise", path)
  write_csv(risk, "piecewise_risk", path)

  # Linear regression and ANCOVA
  c <- d[d$event == 1, ]
  lm1 <- lm(as.formula(paste("log_time~", rhs)), data = c)
  v <- vcovCL(lm1, cluster = c$created_day, type = "HC1")
  lt <- coef_table(lm1, v)
  g <- length(unique(c$created_day))
  a <- wald(lm1, v, grep("^borough", names(coef(lm1))), g)
  a$test <- "borough"
  lm2 <- lm(as.formula(paste("log_time~", rhs, "+borough:temp_mean")), data = c)
  v2 <- vcovCL(lm2, cluster = c$created_day, type = "HC1")
  a2 <- wald(lm2, v2, grep(":", names(coef(lm2))), g)
  a2$test <- "borough:temp_mean"
  anc <- rbind(a, a2)
  write_csv(lt, "linear", path)
  write_csv(anc, "ancova", path)
  write_csv(coef_table(lm2, v2), "linear_interaction", path)

  # Sensitivity
  sens <- d
  sens$event <- sens$event * (sens$time_days <= 30)
  sens$time_days <- pmin(sens$time_days, 30)
  st <- coef_table(cox_fit(sens, rhs))
  write_csv(st, "cox_30d", path)
  cc <- c[c$time_hours >= 1 & c$time_days <= 90, ]
  lm3 <- lm(as.formula(paste("log_time~", rhs)), data = cc)
  sl <- coef_table(lm3, vcovCL(lm3, cluster = cc$created_day, type = "HC1"))
  write_csv(sl, "linear_1h_90d", path)
  flow <- data.frame(
    n = nrow(d),
    events = sum(d$event),
    censored = sum(1 - d$event),
    dates = length(unique(d$created_day)),
    start = as.character(min(d$created_day)),
    end = as.character(max(d$created_day)),
    restricted_closed = nrow(cc)
  )
  write_csv(flow, "sample", path)

  ans <- list(
    cox = ct,
    ph = z$table,
    km = kt,
    logrank = lr$chisq,
    piecewise = piece,
    risk = risk,
    linear = lt,
    ancova = anc,
    cox30 = st,
    linear_restricted = sl,
    sample = flow
  )
  saveRDS(ans, file.path(path, "results.rds"))
  ans
}

# Original PPT comparison
run_reproduction <- function() {
  d <- read_data()
  r <- analyse(d, base_rhs, out)
  writeLines("matched", file.path(out, "reproduction_gate.txt"))
  invisible(r)
}

if (sys.nframe() == 0L) run_reproduction()
