TASK 3B - THREE-DAY CLOSURE PREDICTION
======================================

MAIN DELIVERABLES
- Task3B_ThreeDay_Closure_Prediction.R: complete R script for Member 6.
- Task3B_Preliminary_Results_and_Interpretation.md: detailed English analysis of the preliminary numerical checks.

INPUT FILES (included)
- complaints_sample.csv
- daily_counts.csv
- weather_daily.csv
- data_dictionary.csv
- cleaning_log.csv

HOW TO RUN
1. Unzip this package into any folder, keeping the main R script and CSV files together.
2. Install R and the relevant packages if necessary; the script will attempt to install missing glmnet, ranger and pROC packages from CRAN.
3. In RStudio, set your working directory to the unzipped folder and run/source the R script.
   Alternatively, from a terminal:
      Rscript Task3B_ThreeDay_Closure_Prediction.R /path/to/unzipped/folder
4. The script will create Task3B_Results/ with final R-based outputs, including a data training_log, model comparison, odds ratios, LASSO selection, test predictions, plots, importance, bootstrap intervals, and automatically composed English summary.

IMPORTANT
- Data were inspected and substantive model results were computed with a Python implementation from the same uploaded CSV files.
- This environment does not have R installed, so it has not been possible to run the R script here. The preliminary Python statistics and figures are included in task3b_results/ as a cross-check, NOT as certified output of the R implementation.
- For the submission, run the R script and use the resulting numerical tables and figures. Small differences are expected especially for penalized logistic regression and random forest.
- Strict time-of-creation features use previous-day weather and earlier complaint counts; complete same-day mean weather is omitted to prevent look-ahead leakage.
- An inconsistency exists between the proposal's October 30, 2026 snapshot date and the data dictionary's November 2, 2026 snapshot reference. Since observations end May 31, 2026, 72-hour closure status is unaffected, but the source metadata should be reconciled.
