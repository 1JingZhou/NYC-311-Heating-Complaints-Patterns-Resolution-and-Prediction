# Task 3B — Three-Day Closure Prediction

**NYC 311 Heating Complaints, Temperature, and Resolution Speed**  
**Role:** Member 6 — Binary Classification  
**Scope:** October 2025–May 2026

> **Verification status:** The numerical results below were computed from the team's uploaded CSV data with a Python implementation of the specified statistical workflow. The complete accompanying `.R` script uses the corresponding R packages (`stats`, `glmnet`, `ranger`, `pROC`) and generates its own authoritative R outputs when executed. R is not installed in the analysis environment, so its numerical results have not been independently checked; values may differ slightly from this preliminary analysis, particularly for LASSO and random forest.

## 1. Research objective

The objective is to predict whether an HPD HEAT/HOT WATER complaint is closed **within 72 hours** of its creation. Define the binary outcome as `closed_3d = 1` if the complaint closes within 72 hours, and `closed_3d = 0` otherwise. Because all records were created by May 31, 2026 and the data snapshot was taken several months later, the available observation window is long enough to determine the 72-hour outcome for every record, including requests still open at the snapshot.

## 2. Data preparation and validation

The source is the team's fixed random sample of 50,000 individual complaints (`complaints_sample.csv`). We joined borough-day historical volume predictors from `daily_counts.csv` and the previous day's modeled temperature and precipitation from `weather_daily.csv`. Only variables available at complaint creation were included: borough, day of week, creation hour, calendar trend, previous-day weather and lagged complaint counts. Final complaint status, closing dates, actual closing duration, and complete same-day weather summaries were **never included as predictors**.

The first seven calendar days lacked complete seven-day history; **187 records** were excluded. The resulting modeling sample contains **49,813 records**: **32,462** training observations from October 2025–January 2026 and **17,351** held-out test observations from February–May 2026. To choose LASSO regularization without looking ahead, we used October–December 2025 for parameter development and January 2026 for validation, then refit the final model on the entire October–January training period.

The share of complaints closed within three days was **81.99% in training** and **75.58% in testing**, a notable shift that reinforces the need for chronological rather than random evaluation. The all-positive baseline accuracy for the test set is therefore **75.58%**.

## 3. Models and test performance

| Model | Test AUC | Log loss ↓ | Brier score ↓ | Accuracy (0.50 threshold) | Sensitivity | Specificity |
|---|---:|---:|---:|---:|---:|---:|
| Logistic regression | **0.7153** | 0.5023 | 0.1608 | 77.99% | 95.61% | 23.46% |
| LASSO logistic regression | **0.7169** | **0.4999** | **0.1603** | **78.18%** | 95.37% | **24.97%** |
| Random forest (300 trees) | **0.7292** | 0.5101 | 0.1651 | 76.84% | **95.71%** | 18.43% |

The random forest had the highest test AUC (**0.729**), indicating the strongest overall ability to rank complaints by their likelihood of closure within three days. The improvement over standard logistic regression was modest, approximately **0.014 AUC points**. A 400-replicate bootstrap resampling entire creation dates gave a 95% interval of **[0.688, 0.755]** for random-forest AUC and **[0.0004, 0.0347]** for its improvement over standard logistic regression. These intervals reflect date-to-date variation but do not address repeated observations from the same building.

LASSO was slightly better in **log loss** and **Brier score**, which measure probability-prediction error rather than only ranking. Therefore, random forest is the strongest candidate if the main criterion is AUC, while LASSO is a competitive simpler alternative for predicting individual closure probabilities.

At the default probability threshold of 0.50, all three models identify most three-day closures (sensitivity around 95%), but struggle to identify complaints **not** closed within three days (specificity only 18–25%). High accuracy alone would be misleading because around three-quarters of test complaints closed within three days. An operational delay-risk system may require a different probability threshold and precision–recall analysis.

![Test-set ROC curves](task3b_results/roc_curves_python_check.png)

## 4. Feature importance and statistical interpretation

Grouped permutation importance for the random forest ranks predictors by the reduction in held-out AUC after shuffling the predictor (or its full group of one-hot dummy columns):

| Feature | Decrease in test AUC |
|---|---:|
| Citywide complaint count: previous 7-day average | **0.0486** |
| Previous-day mean temperature | **0.0315** |
| Borough | **0.0307** |
| Borough complaint count: previous day | 0.0129 |
| Borough complaint count: previous 7-day average | 0.0107 |
| Citywide complaint count: previous day | 0.0056 |
| Creation hour | 0.0042 |
| Day of week | 0.0018 |

The results indicate that **recent complaint activity, weather and borough** contain the most useful information for ranking short-term closure outcomes in the random forest. This is predictive association, not evidence that weather or complaint counts causally change repair speed.

In the training-period logistic regression, borough differences remain visible after adjusting for included covariates. Relative to the Bronx, the estimated odds ratios for closure within three days are approximately **0.35 for Brooklyn**, **0.65 for Manhattan**, and **0.43 for Queens**. The Staten Island estimate is highly uncertain because it has relatively few sampled complaints, and the model includes correlated lagged count variables. These estimates should not be interpreted as causal borough effects; differences in housing stock, property management, complaint composition and administrative closure practices remain unmeasured.

LASSO selects a more parsimonious set of dummy-expanded predictors than the full logistic regression, but feature inclusion can change under alternative training windows or penalty choices. Its selected coefficients and penalty are exported by the R script.

![Grouped permutation importance](task3b_results/feature_importance_python_check.png)

## 5. Limitations

- **Observational and administrative records:** The closure timestamp is not necessarily the date a heating problem was resolved.
- **Dependence:** Multiple complaints can come from the same property. The current data do not expose a building identifier, limiting clustering checks.
- **Weather coverage:** Central Park model-based weather is not the local weather at every property. Complete same-day weather summaries were deliberately replaced by *previous-day* observations to avoid future information leakage.
- **Generalization:** Only one heating season was observed. The train/test difference in closure prevalence suggests possible temporal distribution shift.
- **Threshold performance:** Low specificity at 0.50 limits the use of these models for identifying delayed complaints without further operating-threshold analysis.
- **Metadata reconciliation:** The original proposal describes an October 30, 2026 snapshot, whereas the supplied `data_dictionary.csv` refers to November 2, 2026 for the elapsed time of still-open complaints. The discrepancy does not affect the three-day outcome for requests created by May 2026, but should be clarified in the final report.

## 6. Conclusion (ready to adapt for the final report)

In summary, we modeled three-day closure outcomes for NYC 311 heating complaints using a chronological train/test split and predictors observable at request creation. On the February–May 2026 holdout set, random forest achieved the highest discrimination (AUC = 0.729), slightly exceeding LASSO logistic regression (AUC = 0.717) and standard logistic regression (AUC = 0.715). LASSO provided the lowest log loss and Brier score, suggesting somewhat better probability-prediction performance. Recent citywide complaint volume, previous-day temperature, and borough were the most informative random-forest predictors. However, test specificity at the conventional 0.50 cutoff was low for all models, indicating difficulty identifying complaints that would remain unresolved beyond three days. These findings support modest predictive utility but not causal claims or immediate deployment without further threshold selection, calibration assessment and validation in additional heating seasons.

## 7. Files produced by the R script

When the R script runs successfully, it writes `Task3B_Results/` with the actual R-based versions of the sample summary, model comparison, test-set prediction probabilities, logistic odds ratios, selected LASSO features, tuning results, random-forest feature importance, ROC curves, feature-importance chart, date-block bootstrap intervals, borough summaries and an automatically generated English results summary. **Use those freshly generated R values in the final team report** rather than treating this preliminary Python verification as identical across software implementations.
