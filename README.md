# NYC 311 Heating Complaints: Patterns, Resolution, and Prediction

## Introduction
This project focuses on "How can NYC better address heating and hot water complaints?". It includes 3 parts:
1. Complaint patterns: analyze the factors and nonlinearity associated with the complaint counts per day and by borough.
2. Resolution speed: analyze detailed changing pattern of resolution speed associated with borough.
3. Prediction: predict the complaint counts and closure status of a complaint within 3 days, and test algorithms' generalization ability to new and unseen data.  

## Dataset
### NYC Open Data — 311 Service Requests from 2020 to Present

- **Records:** HPD HEAT/HOT WATER complaints across all five boroughs.
- **Fields:** Complaint ID, creation time, closure time, borough, and status.
- **Main period:** October 1, 2025–May 31, 2026.
- **Additional validation:** October 1, 2026–latest complete date; downloads begin September 24 for lagged complaint counts.

### Open-Meteo Historical Weather API

- **Location:** Central Park coordinates (40.7794, −73.9632).
- **Fields:** Daily mean, minimum, and maximum temperatures (°F), and total precipitation (inches).
- **Main period:** October 1, 2025–May 31, 2026.
- **Additional validation:** October 1, 2026–latest complete date; downloads begin September 24 to match the complaint data.


## File Structure

```text
.
|-- .gitignore
|-- data/
|-- load_and_clean.R
|-- README.md
|-- setup_packages.R
|-- shared_data/
|-- task1/
|   |-- task1_A/
|   |   |-- base_model.R
|   |   |-- EDA.R
|   |   |-- eda_output/
|   |   |-- model_tests.pdf
|   |   \-- temperature_pearson_residuals.png
|   \-- task1_B/
|       |-- figures/
|       |-- regional_and_nonlinear.R
|       \-- results/
|-- task2/
|   \-- 5291_Task2_Code.Rmd
\-- task3/
    |-- data/
    |-- load_new_season_data.R
    |-- shared_data/
    |-- task3_A/
    |   |-- model_comparison/
    |   |   |-- figures/
    |   |   |-- results/
    |   |   \-- run.R
    |   |-- model_followup/
    |   |   |-- figures/
    |   |   |-- results/
    |   |   \-- run.R
    |   |-- new_season/
    |   |   |-- figures/
    |   |   |-- results/
    |   |   \-- run.R
    |   |-- plot_helpers.R
    |   |-- prediction_helpers.R
    |   |-- recent_volume/
    |   |   |-- figures/
    |   |   |-- results/
    |   |   \-- run.R
    |   \-- rf_tuning/
    |       |-- run.R
    |       |-- selected_parameters.csv
    |       |-- tuning_scores.csv
    |       \-- validation_folds.csv
    |-- task3_B/
    |   |-- model_comparison/
    |   |   |-- experiment_A/
    |   |   |   |-- figures/
    |   |   |   |-- monthly_closure_rates/
    |   |   |   |-- monthly_closure_rates.R
    |   |   |   |-- results/
    |   |   |   |-- run.R
    |   |   |   \-- training_exclusions.R
    |   |   \-- experiment_B/
    |   |       |-- figures/
    |   |       |-- results/
    |   |       |-- run.R
    |   |       \-- training_censoring.R
    |   |-- model_followup/
    |   |   |-- figures/
    |   |   |-- results/
    |   |   \-- run.R
    |   |-- new_season/
    |   |   |-- figures/
    |   |   |-- results/
    |   |   \-- run.R
    |   |-- plot_helpers.R
    |   |-- prediction_helpers.R
    |   \-- rf_tuning/
    |       |-- run.R
    |       |-- selected_parameters.csv
    |       |-- tuning_scores.csv
    |       \-- validation_folds.csv
    |-- Task3A_daily_volume/
    |   |-- figures/
    |   |-- README.md
    |   |-- results/
    |   \-- task3a_daily_count_prediction.R
    \-- Task3B_Complete_Analysis_Package/
        |-- cleaning_log.csv
        |-- complaints_sample.csv
        |-- daily_counts.csv
        |-- data_dictionary.csv
        |-- README_Task3B.txt
        |-- Task3B_Preliminary_Results_and_Interpretation.md
        |-- task3b_results/
        |-- Task3B_ThreeDay_Closure_Prediction.R
        \-- weather_daily.csv
```

## File Content Introduction

- `setup_packages.R`: Installs packages for data preparation, analysis, prediction, and report rendering.
- `load_and_clean.R`: Downloads and cleans complaint and weather data.  
  - Output: complaint records, daily counts, weather, a data dictionary, and a cleaning log to `shared_data/`.

**Task 1: Complaint patterns**

- `task1/task1_A/EDA.R`: Checks data quality and explores complaint patterns.  
  - Output: temperature, time-series, and weekday plots.
- `task1/task1_A/base_model.R`: Fits Poisson and negative binomial models to assess dispersion, weekday effects, time trends, and borough-temperature interactions.  
  - Output: model tests and a temperature residual diagnostic.
- `task1/task1_B/regional_and_nonlinear.R`: Compares borough-specific temperature effects and nonlinear negative binomial models.
  - Output: borough rate ratios, threshold estimates, model comparisons, and temperature-effect plots.

**Task 2: Resolution speed**

- `task2/5291_Task2_Code.Rmd`: Compares closure times across boroughs using Kaplan-Meier, Cox, and ANCOVA models, with recent-volume and sensitivity analyses.
  - Output: survival curves, hazard and time ratios, model diagnostics, and sensitivity comparisons.

**Task 3: New-season data preparation**

- `task3/load_new_season_data.R`: Downloads and prepares new-season data with lag history.  
  - Output: complaint records, daily counts, and weather to `task3/shared_data/`.

**Task 3A: Daily complaint counts**

- `task3/task3_A/prediction_helpers.R`: Defines reusable functions for data preparation, model fitting, prediction, and evaluation.  
  
- `task3/task3_A/plot_helpers.R`: Defines reusable plotting functions.  
  
- `task3/task3_A/rf_tuning/run.R`: Tunes random forest parameters using chronological validation.  
  - Output: validation folds, MAE/RMSE scores, and selected parameters.
- `task3/task3_A/model_comparison/run.R`: Compares negative binomial and random forest models using expanding training windows.  
  - Output: predictions, error metrics, generalization gaps, comparison plots, and model objects.
- `task3/task3_A/recent_volume/run.R`: Tests whether recent complaint counts improve prediction.  
  - Output: predictions, error metrics, monthly gains, a feature-selection decision, and comparison plots.
- `task3/task3_A/model_followup/run.R`: Compares fixed training with monthly retraining.  
  - Output: strategy metrics, retraining gains, comparison plots, and the final fitted model.
- `task3/task3_A/new_season/run.R`: Evaluates count predictions on the new heating season.  
  - Output: predictions, overall and grouped error metrics, comparison plots, and the shorter-window fitted model.

**Task 3B: Closure within three days**

- `task3/task3_B/prediction_helpers.R`: Defines reusable functions for outcome preparation, model fitting, and evaluation.  
  
- `task3/task3_B/plot_helpers.R`: Defines reusable evaluation plots.  
  
- `task3/task3_B/rf_tuning/run.R`: Tunes random forest parameters using chronological validation.  
  - Output: validation folds, BCE/Brier scores, and selected parameters.
- `task3/task3_B/model_comparison/experiment_A/run.R`: Compares Cox, logistic, and random forest models using known three-day outcomes (main experiment).
  - Output: closure probabilities, performance metrics, calibration plots, training windows, and the selected model.
- `task3/task3_B/model_comparison/experiment_A/training_exclusions.R`: Counts complaints excluded because their three-day outcomes are unknown.
  - Output: sample counts before and after exclusion.
- `task3/task3_B/model_comparison/experiment_A/monthly_closure_rates.R`: Summarizes monthly closure patterns.  
  - Output: a monthly summary table and closure-rate plot.
- `task3/task3_B/model_comparison/experiment_B/run.R`: Tests Cox training with additional complaints censored at each training cutoff (supplement experiment).
  - Output: closure probabilities, performance comparisons, and censoring summaries.
- `task3/task3_B/model_comparison/experiment_B/training_censoring.R`: Summarizes censoring at each training cutoff.  
  - Output: unresolved complaint counts and training-sample differences between experiments A and B.
- `task3/task3_B/model_followup/run.R`: Compares fixed training with monthly retraining.  
  - Output: predictions, performance metrics, retraining gains, comparison plots, historical closure rates, and the final fitted model.
- `task3/task3_B/new_season/run.R`: Evaluates logistic models and a seasonal baseline on new-season complaints.  
  - Output: closure probabilities, performance metrics, closure rates, distribution-shift summaries, and comparison plots.

**Preliminary experiments**

- `task3/Task3A_daily_volume/task3a_daily_count_prediction.R`: Runs a fixed-window daily-count prediction analysis.  
  - Output: predictions, error metrics, bootstrap comparisons, model effects, variable importance, and plots.
- `task3/Task3B_Complete_Analysis_Package/Task3B_ThreeDay_Closure_Prediction.R`: Runs a fixed-window three-day closure analysis.  
  - Output: probabilities, model metrics, selected features, variable importance, bootstrap intervals, plots, and a results report.
