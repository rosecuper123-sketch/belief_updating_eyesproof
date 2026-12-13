#
# 05_sensitivity.R — Sensitivity analyses for LMM results
#
# Checks: (1) QC filter comparison, (2) leave-one-subject-out,
#         (3) polynomial vs spline, (4) window robustness
#
# Input:  output/analysis_ready.csv
# Output: output/figures/sensitivity_*.pdf, output/tables/sensitivity_*.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)
library(ggplot2)
library(dplyr)
library(tidyr)
library(splines)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "all_windows_valid", "trial_valid",
              "baseline_valid", "decision_valid", "feedback_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}

# Focus on decision window (where we found significant effects)
dv <- "decision_pupil_corrected"
cat(sprintf("Sensitivity analyses for: %s\n", dv))

# ===================================================================
# 1. QC filter comparison
# ===================================================================
cat("\n===== 1. QC filter comparison =====\n")

filters <- list(
  trial_valid   = subset(df, analysis_include == TRUE),
  all_windows   = subset(df, all_windows_valid == TRUE),
  no_filter     = df
)

fit_qc <- function(data, label) {
  data_cc <- data[complete.cases(data[, c(dv, "trial_cwc", "trial_cwc_sq",
                                           "rt_cwc", "blink_count_trial",
                                           "w_time_cwc")]), ]
  m <- lmer(as.formula(paste(dv,
      "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + (1 + trial_cwc | subject)")),
      data = data_cc, REML = FALSE,
      control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
  coefs <- summary(m)$coefficients
  data.frame(
    filter = label,
    n = nrow(data_cc),
    n_subj = length(unique(data_cc$subject)),
    trial_cwc_beta = coefs["trial_cwc", "Estimate"],
    trial_cwc_se = coefs["trial_cwc", "Std. Error"],
    trial_cwc_p = coefs["trial_cwc", "Pr(>|t|)"],
    w_time_beta = coefs["w_time_cwc", "Estimate"],
    w_time_se = coefs["w_time_cwc", "Std. Error"],
    w_time_p = coefs["w_time_cwc", "Pr(>|t|)"],
    AIC = AIC(m),
    stringsAsFactors = FALSE
  )
}

qc_results <- rbind(
  fit_qc(filters$trial_valid, "trial_valid only"),
  fit_qc(filters$all_windows, "all windows valid"),
  fit_qc(filters$no_filter, "no filter")
)
print(qc_results, digits = 4)
write.csv(qc_results, "output/tables/sensitivity_qc_filters.csv",
          row.names = FALSE)

# ===================================================================
# 2. Leave-one-subject-out
# ===================================================================
cat("\n===== 2. Leave-one-subject-out =====\n")

subjects <- sort(unique(df$subject[df$analysis_include]))
jackknife <- data.frame()
for (s in subjects) {
  sub_df <- subset(df, analysis_include == TRUE & subject != s)
  sub_df <- sub_df[complete.cases(sub_df[, c(dv, "trial_cwc", "trial_cwc_sq",
                                              "rt_cwc", "blink_count_trial",
                                              "w_time_cwc")]), ]
  m <- tryCatch(
    lmer(as.formula(paste(dv,
        "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + (1 + trial_cwc | subject)")),
        data = sub_df, REML = FALSE,
        control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))),
    error = function(e) NULL
  )
  if (!is.null(m)) {
    coefs <- summary(m)$coefficients
    jackknife <- rbind(jackknife, data.frame(
      excluded = s,
      trial_cwc_beta = coefs["trial_cwc", "Estimate"],
      trial_cwc_p = coefs["trial_cwc", "Pr(>|t|)"],
      w_time_beta = coefs["w_time_cwc", "Estimate"],
      w_time_p = coefs["w_time_cwc", "Pr(>|t|)"],
      stringsAsFactors = FALSE
    ))
  }
}

cat("\nJackknife summary:\n")
cat(sprintf("  trial_cwc: β range [%.3f, %.3f], p range [%.4f, %.4f]\n",
            min(jackknife$trial_cwc_beta), max(jackknife$trial_cwc_beta),
            min(jackknife$trial_cwc_p), max(jackknife$trial_cwc_p)))
cat(sprintf("  w_time_cwc: β range [%.1f, %.1f], p range [%.4f, %.4f]\n",
            min(jackknife$w_time_beta), max(jackknife$w_time_beta),
            min(jackknife$w_time_p), max(jackknife$w_time_p)))

# Jackknife forest plot
jack_long <- jackknife %>%
  pivot_longer(c(trial_cwc_beta, w_time_beta),
               names_to = "parameter", values_to = "estimate") %>%
  mutate(parameter = factor(parameter,
                            levels = c("trial_cwc_beta", "w_time_beta"),
                            labels = c("Trial (linear)", "w_time (strategy weight)")))

g_jack <- ggplot(jack_long, aes(x = estimate, y = reorder(excluded, estimate))) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_point(aes(color = parameter), size = 2.5) +
  facet_wrap(~ parameter, scales = "free_x", ncol = 2) +
  scale_color_brewer(palette = "Set1", guide = "none") +
  labs(x = "Fixed effect estimate", y = "Excluded subject",
       title = "Leave-one-subject-out: Decision window",
       subtitle = "Stability of key effects when removing one subject") +
  theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank())

ggsave("output/figures/sensitivity_jackknife.pdf", g_jack, width = 10, height = 5)
cat("\n-> output/figures/sensitivity_jackknife.pdf\n")

# ===================================================================
# 3. Polynomial vs natural spline
# ===================================================================
cat("\n===== 3. Polynomial vs natural spline =====\n")

df_cc <- df[complete.cases(df[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                   "blink_count_trial", "w_time_cwc")]) &
            df$analysis_include == TRUE, ]

m_poly <- lmer(as.formula(paste(dv,
    "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + (1 + trial_cwc | subject)")),
    data = df_cc, REML = FALSE,
    control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))

m_spline <- lmer(as.formula(paste(dv,
    "~ 1 + ns(trial_in_block, df=3) + rt_cwc + blink_count_trial + w_time_cwc + (1 + trial_cwc | subject)")),
    data = df_cc, REML = FALSE,
    control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))

cat(sprintf("  Polynomial (quadratic): AIC=%.1f, BIC=%.1f\n", AIC(m_poly), BIC(m_poly)))
cat(sprintf("  Natural spline (df=3):  AIC=%.1f, BIC=%.1f\n", AIC(m_spline), BIC(m_spline)))

# Predict from both models for visual comparison
newdata <- data.frame(
  trial_in_block = 1:60,
  trial_cwc = 1:60 - mean(df_cc$trial_in_block),
  trial_cwc_sq = (1:60 - mean(df_cc$trial_in_block))^2,
  rt_cwc = 0,
  blink_count_trial = 0,
  w_time_cwc = 0,
  subject = NA
)
newdata$pred_poly <- predict(m_poly, newdata, re.form = NA, allow.new.levels = TRUE)
newdata$pred_spline <- predict(m_spline, newdata, re.form = NA, allow.new.levels = TRUE)

pred_long <- newdata %>%
  pivot_longer(c(pred_poly, pred_spline),
               names_to = "model", values_to = "pupil_pred") %>%
  mutate(model = factor(model,
                        levels = c("pred_poly", "pred_spline"),
                        labels = c("Polynomial (quadratic)", "Natural spline (df=3)")))

g_spline <- ggplot(pred_long, aes(x = trial_in_block, y = pupil_pred, color = model)) +
  geom_line(linewidth = 1.2) +
  scale_color_brewer(palette = "Set1") +
  labs(x = "Trial in block", y = "Predicted pupil (a.u.)",
       title = "Polynomial vs Spline trend comparison (decision window)",
       subtitle = "Other predictors held at mean") +
  theme_bw(base_size = 11) +
  theme(legend.position = "bottom")

ggsave("output/figures/sensitivity_spline_vs_poly.pdf", g_spline, width = 8, height = 5)
cat("-> output/figures/sensitivity_spline_vs_poly.pdf\n")

# ===================================================================
# Summary
# ===================================================================
cat("\n===== SENSITIVITY SUMMARY =====\n")
cat(sprintf("1. QC filters: trial_valid n=%d, all_windows n=%d, no_filter n=%d\n",
            qc_results$n[1], qc_results$n[2], qc_results$n[3]))
cat(sprintf("2. Jackknife: %d subjects excluded one at a time\n", nrow(jackknife)))
cat(sprintf("3. Spline vs poly: ΔAIC = %.1f (poly - spline)\n",
            AIC(m_poly) - AIC(m_spline)))

cat("\n=== 05_sensitivity.R done ===\n")
