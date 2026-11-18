# Run once before load_and_clean.R and the analysis scripts.
dir.create(".R-library", showWarnings = FALSE)
.libPaths(c(normalizePath(".R-library"), .libPaths()))

# This script is both a package dependency manifest and a setup script.
required_packages <- c(
  "tidyverse", "lubridate", "dplyr", "tidyr", "readr", "stringr",
  "ggplot2", "scales", "MASS", "car", "lmtest", "sandwich",
  "survival", "randomForest", "ranger", "glmnet", "pROC"
)

install.packages(required_packages, repos = "https://cloud.r-project.org")

for (pkg in required_packages) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    stop("Package not available after installation: ", pkg)
  }
}

cat("All required R packages are installed.\n")
