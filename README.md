# NYC 311 Heating Complaints: Patterns, Resolution, and Prediction
**STAT GR52919 -- Capstone Project, Columbia University**

Jing Zhou, Sheng Gao, Leyang Wang, Zihan Huang, Yue Hu, Maity Ma

## Introduction
This project focuses on "How can NYC better address heating and hot water complaints?". It includes 3 parts:
1. **Complaint volume analysis**: analyze the factors and nonlinearity associated with the complaint counts per day and by borough.
2. **Complaint resolution time analysis**: analyze detailed changing pattern of resolution speed associated with borough.
3. **Predictions**: predict the complaint counts and closure status of a complaint within 3 days, and test algorithms' generalization ability to new and unseen data.  

## Dataset
### NYC Open Data — 311 Service Requests from 2020 to Present

- **Records:** HPD HEAT/HOT WATER complaints across all five boroughs.
- **Fields:** Complaint ID, creation time, closure time, borough, and status.
- **Main period:** October 1, 2025 – May 31, 2026.
- **Additional validation:** October 1, 2026 – November 10, 2026 for generalization examine (September 24, 2026 - September 30, 2026 for lagged complaint counts).

### Open-Meteo Historical Weather API

- **Location:** Central Park
- **Fields:** Daily mean, minimum, and maximum temperatures (°F), and total precipitation (inches).
- **Main period:** October 1, 2025–May 31, 2026.
- **Additional validation:** October 1, 2026 – November 10, 2026 for generalization examine (September 24, 2026 - September 30, 2026 for lagged complaint counts).


## Complaint Volume Analysis
![Temperature Threshold](./key_findings/temperature_threshold.png)
**Methods:** 
- **Models:** Poisson and Negative Binomial GLMs, Natural Cubic Splines, Broken-Stick Regression.
- **Hypothesis Tests:** Individual and Joint Wald Tests (including cluster-robust Wald tests), Likelihood Ratio Tests (LRTs).
- **Model Comparison:** AIC, BIC.

**Key Findings:**
- **Identified factors:** borough, temperature, weekday, and calendar trend.
- **Borough-Specific Temperature Sensitivity:** A 10°F decrease in temperature is associated with approximately a 50% increase in expected daily complaints, with relatively small differences across boroughs.
- **Nonlinear Temperature Effect:** An estimated threshold at 50°F, with a 10°F temperature drop associated with a 46% increase in expected complaint volume below the threshold and 69% above it.

**Limitations:**
- **Potential Confounders:** Other weather conditions such as wind, precipitation, and sunshine; and building conditions such as wall insulation and heating system age.
- **Threshold Estimation:** The confidence intervals do not account for uncertainty in threshold estimation, and the stability of the estimated threshold across heating seasons remains unknown.

## Complaint Resolution Time Analysis
![Interval-specific Hazard Ratios](/key_findings/Interval-specific_hazard_ratios.png)

**Methods:**

- **Survival Analysis:** Kaplan–Meier Estimation, Cox Regression (Standard and Interval-Specific).
- **Regression Analysis:** Linear Regression, ANCOVA.
- **Hypothesis Tests:** Log-Rank Test, Wald Tests.
- **Model Diagnostics:** Scaled Schoenfeld Residuals.

**Key Findings:**

- **Borough Differences:** Brooklyn and Queens have lower cumulative closure proportions than the Bronx by day 3 but higher proportions by day 7.
- **Recent Complaint Volume:** Higher recent complaint volumes are associated with slower closure. After controlling for recent volume, the reversal in closure hazards persists for Brooklyn but becomes less evident for Queens, while Staten Island's estimated hazard ratios change substantially.
- **Temperature Association:** Higher temperatures are associated with shorter closure times among observed closures, with different temperature sensitivities across boroughs.

**Limitations:**

- **Administrative Closure:** Administrative closure does not necessarily indicate actual restoration of heating or hot water.
- **Observed Closures Only:** Linear regression and ANCOVA are restricted to complaints with observed closures.
- **Large Differences in Complaint Volume across Boroughs.**

**Interesting Questions:**

- How do differences in complaint closure speed across boroughs change over follow-up time? (Sections 3.2–3.3)
- How do these differences change after controlling for recent complaint volume? (Section 3.5)

## Predictions
### Complaint Volume Prediction
![](/key_findings/Cross-season_prediction.png)

**Methods:**

- **Models:** Negative Binomial GLM, NB GLM with a Hinge Term, Random Forest.
- **Training and Evaluation:** Expanding-Window Evaluation.
- **Evaluation Metrics:** MAE, RMSE, WAPE, Bias.
- **Additional Analyses:** Monthly Retraining, Cross-Season Generalization.

**Key Findings:**

- **Model Comparison:** Both NB models outperform random forest under the expanding-window evaluation. Incorporating the temperature threshold identified in the complaint volume analysis does not clearly improve predictive performance.
- **Recent Complaint Volume:** Adding recent complaint volume improves predictive performance in terms of MAE.
- **Monthly Retraining:** Monthly retraining substantially improves prediction performance within the heating season.
- **Cross-Season Generalization:** The final model shows some ability to generalize across heating seasons, capturing the timing of complaint peaks but tending to underestimate their size.

**Limitations:**

- **Fixed Temperature Threshold:** The temperature threshold may vary across months and heating seasons.
- **Exploratory Analyses:** The recent-volume and retraining comparisons reuse the model-selection months.
- **Limited Predictors:** The current predictors may not capture factors such as extreme weather and building heating failures.
- **Limited Cross-Season Evaluation:** The evaluation covers only the beginning of the new heating season.

**Interesting Questions:**

- Why does incorporating the temperature threshold identified in the complaint volume analysis not clearly improve predictive performance? (Section 4.4.1)
- Why does random forest still perform worse than NB GLM after incorporating spring warm-up data into training? (Section 4.4.2)

### Complaint Resolution Prediction
![Monthly Closure Rates](/key_findings/monthly_closure_rates.png)

**Methods:**

- **Models:** Logistic Regression, Piecewise Cox Regression, Random Forest.
- **Training and Evaluation:** Expanding-Window Evaluation.
- **Evaluation Metrics:** BCE, Brier Score, AUC, Accuracy, Sensitivity, Specificity.
- **Additional Analyses:** Probability Calibration, Monthly Retraining, Cross-Season Generalization.

**Key Findings:**

- **Model Comparison:** Logistic regression achieves the lowest BCE and Brier score and the highest AUC among the three candidate models.
- **Monthly Retraining:** Monthly retraining does not improve overall prediction performance within the heating season. Therefore, we select the fixed logistic regression model.
- **Cross-Season Generalization:** Logistic regression achieves a higher AUC but performs worse in terms of BCE and Brier score than the seasonal naive baseline, indicating limited cross-season generalization in probability prediction.

**Limitations:**

- **Limited Predictors:** The current predictors may not fully explain sudden changes in complaint closure rates. Operational variables, such as HPD staffing levels, inspection capacity, and unresolved complaint backlogs, are needed.
- **Exploratory Analyses:** The monthly retraining comparison reuses the model-selection months.
- **Limited Cross-Season Evaluation:** The evaluation covers only the beginning of the new heating season.

**Interesting Questions:**

- Why does logistic regression provide better probability predictions than piecewise Cox regression, although their AUC values are similar? (Section 5.4.3)
- Why does logistic regression substantially overestimate closure probabilities in the new heating season? (Section 5.7.2)

### Cross-Task Insights (Section 6.2)

- Do findings from association analysis necessarily improve predictive performance? (Sections 2.3, 3.3, 4.4.1, and 5.4.3)
- Why does monthly retraining improve complaint volume prediction but not closure probability prediction? (Sections 4.6, 5.4.1, and 5.6)
- What do the differences in cross-season generalization suggest about predictor selection for the two tasks? (Sections 4.7 and 5.7.2)

## Execution Order

- **Environment and Data Preparation** (`./`): `setup_packages.R` → `load_and_clean.R`. 
- **Complaint Volume Analysis** (`task1/`): `task1_A/EDA.R` → `task1_A/base_model.R` → `task1_B/regional_and_nonlinear.R`
- **Complaint Resolution Time Analysis** (`task2/`): `5291_Task2_Code.Rmd`
- **New-Season Data Preparation** (`task3/`): `load_new_season_data.R` → `task3_A/new_season/run.R`, `task3_B/new_season/run.R`. 
- **Complaint Volume Prediction** (`task3/task3_A/`): `rf_tuning/run.R` → `model_comparison/run.R` → `recent_volume/run.R` → `model_followup/run.R` → `new_season/run.R`
- **Complaint Resolution Prediction** (`task3/task3_B/`): `rf_tuning/run.R` → `model_comparison/experiment_A/run.R` → `model_comparison/experiment_B/run.R` → `model_followup/run.R` → `new_season/run.R`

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

- `setup_packages.R`: Installs the required R packages.
- `load_and_clean.R`: Downloads and cleans complaint and weather data.  
  - Output: cleaned data, a data dictionary, and a cleaning log in `shared_data/`.

**Complaint Volume Analysis**

- `task1/task1_A/EDA.R`: Checks data quality and explores complaint patterns.  
  - Output: temperature, time-series, and weekday plots.
- `task1/task1_A/base_model.R`: Fits Poisson and negative binomial models to assess dispersion, weekday effects, time trends, and borough-temperature interactions.  
  - Output: model tests and a temperature residual diagnostic.
- `task1/task1_B/regional_and_nonlinear.R`: Compares borough-specific temperature effects and nonlinear negative binomial models.
  - Output: borough rate ratios, temperature thresholds, and model comparisons.

**Complaint Resolution Time Analysis**

- `task2/5291_Task2_Code.Rmd`: Compares closure times across boroughs using Kaplan-Meier, Cox, and ANCOVA models, with recent-volume and sensitivity analyses.
  - Output: survival curves, hazard and time ratios, and model diagnostics.

**New-Season Data Preparation**

- `task3/load_new_season_data.R`: Downloads and prepares new-season data, including prior days for lagged complaint counts.  
  - Output: complaint records, daily counts, and weather in `task3/shared_data/`.

**Complaint Volume Prediction**

- `task3/task3_A/prediction_helpers.R`: Contains functions to prepare data, fit models, and evaluate predictions.  
  
- `task3/task3_A/plot_helpers.R`: Contains plotting functions.  
  
- `task3/task3_A/rf_tuning/run.R`: Tunes random forest parameters using chronological validation.  
  - Output: validation folds, MAE/RMSE scores, and selected parameters.
- `task3/task3_A/model_comparison/run.R`: Compares negative binomial and random forest models using expanding training windows.  
  - Output: predictions, error metrics, and fitted models.
- `task3/task3_A/recent_volume/run.R`: Tests whether recent complaint counts improve prediction.  
  - Output: prediction errors and a decision on whether to include recent complaint volume.
- `task3/task3_A/model_followup/run.R`: Compares fixed training with monthly retraining.  
  - Output: prediction errors, retraining gains, and the final fitted model.
- `task3/task3_A/new_season/run.R`: Evaluates count predictions on the new heating season.  
  - Output: new-season predictions, error metrics, and comparison plots.

**Complaint Resolution Prediction**

- `task3/task3_B/prediction_helpers.R`: Contains functions to prepare closure outcomes, fit models, and evaluate predictions.  
  
- `task3/task3_B/plot_helpers.R`: Contains plotting functions.
  
- `task3/task3_B/rf_tuning/run.R`: Tunes random forest parameters using chronological validation.  
  - Output: validation folds, BCE/Brier scores, and selected parameters.
- `task3/task3_B/model_comparison/experiment_A/run.R`: Compares Cox, logistic, and random forest models using known three-day outcomes (main experiment).
  - Output: closure probabilities, performance metrics, and calibration plots.
- `task3/task3_B/model_comparison/experiment_A/training_exclusions.R`: Counts complaints excluded because their three-day outcomes are unknown.
  - Output: sample counts before and after exclusion.
- `task3/task3_B/model_comparison/experiment_A/monthly_closure_rates.R`: Summarizes monthly closure patterns.  
  - Output: a monthly summary table and closure-rate plot.
- `task3/task3_B/model_comparison/experiment_B/run.R`: Tests Cox training with additional complaints censored at each training cutoff (supplementary experiment).
  - Output: closure probabilities, performance comparisons, and censoring summaries.
- `task3/task3_B/model_comparison/experiment_B/training_censoring.R`: Summarizes censoring at each training cutoff.  
  - Output: unresolved complaint counts and training-sample differences between experiments A and B.
- `task3/task3_B/model_followup/run.R`: Compares fixed training with monthly retraining.  
  - Output: performance comparisons and the final fitted model.
- `task3/task3_B/new_season/run.R`: Evaluates logistic models and a seasonal baseline on new-season complaints.  
  - Output: closure probabilities, performance metrics, and changes in predictors and closure rates.

**Preliminary Experiments**

- `task3/Task3A_daily_volume/task3a_daily_count_prediction.R`: Runs a fixed-window daily-count prediction analysis.  
  - Output: predictions, error metrics, and bootstrap comparisons.
- `task3/Task3B_Complete_Analysis_Package/Task3B_ThreeDay_Closure_Prediction.R`: Runs a fixed-window three-day closure analysis.  
  - Output: closure probabilities, performance metrics, and a results report.

## References

1. Office of the New York City Comptroller: [Turn Up the Heat: 2025 Update: Strengthening Enforcement of NYC’s Heat Laws](https://comptroller.nyc.gov/reports/turn-up-the-heat-2025-update/). Accessed 2026-12-05.
2. NYC Open Data: [311 Service Requests from 2020 to Present](https://data.cityofnewyork.us/d/erm2-nwe9). Dataset identifier erm2-nwe9 (2026).
3. Open-Meteo: [Historical Weather API](https://open-meteo.com/en/docs/historical-weather-api) (2026).
4. Muggeo, V.: Estimating regression models with unknown break-points. Statistics in Medicine 22, 3055–3071 (2003). https://doi.org/10.1002/sim.1545
5. New York City Department of Housing Preservation and Development (HPD): [Heat and Hot Water Information](https://home4.nyc.gov/site/hpd/services-and-information/heat-and-hot-water-information.page). Accessed: 2026-12-07 (2025).
6. Kaplan, E.L., Meier, P.: Nonparametric estimation from incomplete observations. Journal of the American Statistical Association 53(282), 457–481 (1958). https://doi.org/10.1080/01621459.1958.10501452
7. Cox, D.R.: Regression models and life-tables. Journal of the Royal Statistical Society: Series B (Methodological) 34(2), 187–202 (1972). https://doi.org/10.1111/j.2517-6161.1972.tb00899.x
8. Grambsch, P.M., Therneau, T.M.: Proportional hazards tests and diagnostics based on weighted residuals. Biometrika 81(3), 515–526 (1994). https://doi.org/10.1093/biomet/81.3.515
9. Zeileis, A., Köll, S., Graham, N.: Various versatile variances: An object-oriented implementation of clustered covariances in R. Journal of Statistical Software 95(1), 1–36 (2020). https://doi.org/10.18637/jss.v095.i01
