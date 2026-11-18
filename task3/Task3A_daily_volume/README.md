# Task 3A: Daily complaint volume prediction

问题：用前一晚就能知道的信息（天气、日历、最近的投诉量），能否预测每个区第二天的供暖投诉数量？

- 数据：`shared_data/daily_counts.rds`（全部 341,801 条投诉按区、按天汇总）
- 训练：2025-10 至 2026-01；测试：2026-02 至 2026-05（按时间切分，和 3B 一致）
- 模型：基准（直接用昨天的数）、负二项 GLM、随机森林；GLM 和随机森林各用两组特征
  - A：天气 + 日历（温度、和昨天相比的温度变化、星期、区）
  - B：A + 昨天的投诉量和前 7 天均值

## 主要结果（测试期，单位：每个区每天的投诉数）

| 模型 | 特征 | RMSE | MAE |
|---|---|---|---|
| 基准：昨天的数 | — | 113.4 | 61.2 |
| NB GLM | A | 162.5 | 116.4 |
| 随机森林 | A | 193.2 | 162.9 |
| NB GLM | B | 103.2 | 59.3 |
| 随机森林 | B | 121.6 | 85.7 |

- 加入近期投诉量后，NB GLM 的 MAE 从 116 降到 59。
- NB GLM 比随机森林低 26.4（95% CI 14.3–36.6）。训练期最高温 66°F，测试期到了 85°F，随机森林无法外推。
- 最好的模型和基准没有显著差别（MAE 差 −1.8，95% CI −16.8 到 9.0）。
- 只用天气的模型在春天系统性高估：30–60°F 的天气下，春天的投诉明显少于秋天。

## 文件

- `task3a_daily_count_prediction.R`：完整代码。放在项目根目录（`shared_data/` 所在的文件夹）运行，结果会写到 `task3a_outputs/`。需要 tidyverse、MASS、randomForest。
- `results/`
  - `metrics_overall.csv`：上表
  - `metrics_by_borough.csv`：各区的 MAE
  - `bias_by_month.csv`：各模型每月的平均误差（正数表示高估）
  - `bootstrap_mae_diff.csv`：模型间 MAE 差值的 95% 区间（7 天 block bootstrap，B = 2000）
  - `nb_best_rate_ratios.csv`：最佳 NB GLM 的系数（rate ratio）
  - `rf_importance.csv`：随机森林的变量重要性
  - `predictions_test.csv`：测试期每个区每天的真实值和各模型预测值
- `figures/`：报告可用的三张图（预测 vs 真实、每月偏差、各模型 MAE）

注：测试时用的是当天的实际气温，代替真实的天气预报，所以实际使用时误差会略大一些。
