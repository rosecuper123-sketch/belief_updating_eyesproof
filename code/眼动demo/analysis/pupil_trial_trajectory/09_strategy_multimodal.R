#
# 09_strategy_multimodal.R — Strategy-state multimodal validation
#
# Eye-tracking as converging evidence for M3.1's theoretical claims:
#   Step 1: w_time × unsigned_pe interaction on feedback pupil
#   Step 2: p0 (choice difficulty) → decision pupil + RT linkage
#   Step 3: Explore vs exploit state pupil profiles
#   Step 4: Per-subject PE-pupil coupling → behavioral outcomes
#
# Input:  output/analysis_ready.csv
# Output: output/figures/strategy_*.pdf, output/tables/strategy_*.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)
library(ggplot2)
library(dplyr)
library(tidyr)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "trial_valid", "fb_early_valid", "fb_mid_valid", "fb_late_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)
df_main <- subset(df, analysis_include == TRUE)
cat(sprintf("Data: %d rows, %d subjects\n", nrow(df_main), length(unique(df_main$subject))))

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ══════════════════════════════════════════════════════════════════════════
# STEP 1: w_time × unsigned_pe interaction on late feedback pupil
# ══════════════════════════════════════════════════════════════════════════
cat("\n========================================\n")
cat("STEP 1: w_time x unsigned_pe interaction\n")
cat("========================================\n")

dv1 <- "fb_late_prefb_corrected"
vars1 <- c(dv1, "trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
           "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc")
df1 <- df_main[complete.cases(df_main[, vars1]), ]
cat(sprintf("Complete cases: %d\n", nrow(df1)))

# M1: no interaction
m1_no_int <- lmer(as.formula(paste(dv1, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                                   "w_time_cwc + unsigned_pe_cwc + belief_update_cwc +",
                                   "(1 | subject)")),
                  data = df1, REML = FALSE, control = lmer_opt)

# M2: with interaction
m1_int <- lmer(as.formula(paste(dv1, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                                "w_time_cwc * unsigned_pe_cwc + belief_update_cwc +",
                                "(1 | subject)")),
               data = df1, REML = FALSE, control = lmer_opt)

cat("\n--- Model without interaction ---\n")
sm1 <- summary(m1_no_int)$coefficients
for (rn in rownames(sm1)) {
  cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
              rn, sm1[rn,1], sm1[rn,4], sm1[rn,5]))
}

cat("\n--- Model WITH w_time x unsigned_pe interaction ---\n")
sm2 <- summary(m1_int)$coefficients
for (rn in rownames(sm2)) {
  cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
              rn, sm2[rn,1], sm2[rn,4], sm2[rn,5]))
}

cat(sprintf("\nM1_no_int: AIC=%.1f, R2m=%.4f\n", AIC(m1_no_int), r2(m1_no_int)$R2_marginal))
cat(sprintf("M1_int:    AIC=%.1f, R2m=%.4f\n", AIC(m1_int), r2(m1_int)$R2_marginal))

# Simple slopes: split by w_time median
df1$w_high <- df1$w_time_cwc > median(df1$w_time_cwc)
cat("\n--- Simple slopes: Low w (explore) vs High w (exploit) ---\n")
for (wh in c(FALSE, TRUE)) {
  sub <- df1[df1$w_high == wh, ]
  m_sub <- lm(as.formula(paste(dv1, "~ unsigned_pe_cwc")), data = sub)
  sm_sub <- summary(m_sub)$coefficients
  label <- if (wh) "High w (exploit)" else "Low w (explore)"
  cat(sprintf("  %s: unsigned_pe beta=%.2f, t=%.2f, p=%.4f, n=%d\n",
              label, sm_sub["unsigned_pe_cwc", 1], sm_sub["unsigned_pe_cwc", 3],
              sm_sub["unsigned_pe_cwc", 4], nrow(sub)))
}

# Simple slopes plot (base R)
pdf("output/figures/strategy_interaction.pdf", width = 10, height = 6)
par(mfrow = c(1, 2))
for (wh in c(FALSE, TRUE)) {
  sub <- df1[df1$w_high == wh, ]
  plot(sub$unsigned_pe_cwc, sub[[dv1]],
       main = if (wh) "High w (Exploit)" else "Low w (Explore)",
       xlab = "Unsigned PE (CWC)", ylab = "Late FB pupil (prefb-corrected)",
       pch = 16, col = rgb(0, 0, 0, 0.15), cex = 0.6)
  abline(lm(sub[[dv1]] ~ sub$unsigned_pe_cwc), col = "steelblue", lwd = 2)
  r_val <- cor(sub$unsigned_pe_cwc, sub[[dv1]], use = "complete.obs")
  legend("topleft", legend = sprintf("r=%.3f, n=%d", r_val, nrow(sub)), bty = "n")
}
dev.off()
cat("-> output/figures/strategy_interaction.pdf\n")

# ══════════════════════════════════════════════════════════════════════════
# STEP 2: p0 (choice difficulty) → decision pupil + RT linkage
# ══════════════════════════════════════════════════════════════════════════
cat("\n========================================\n")
cat("STEP 2: p0 -> decision pupil + RT\n")
cat("========================================\n")

# Create p0_cwc if not already present
if (!"p0_cwc" %in% names(df_main)) {
  df_main$p0_cwc <- df_main$p0 - ave(df_main$p0, df_main$subject, FUN = mean)
}

# Model: decision pupil ~ p0
dv2 <- "decision_pupil_corrected"
vars2 <- c(dv2, "trial_cwc", "trial_cwc_sq", "p0_cwc", "rt_cwc",
           "blink_count_trial", "w_time_cwc")
df2 <- df_main[complete.cases(df_main[, vars2]), ]
cat(sprintf("Complete cases: %d\n", nrow(df2)))

m2_dec <- lmer(as.formula(paste(dv2, "~ 1 + trial_cwc + trial_cwc_sq + p0_cwc + rt_cwc + blink_count_trial +",
                                "w_time_cwc + (1 + trial_cwc | subject)")),
               data = df2, REML = FALSE, control = lmer_opt)

cat("\n--- Decision pupil ~ p0 ---\n")
sm_dec <- summary(m2_dec)$coefficients
for (rn in rownames(sm_dec)) {
  cat(sprintf("  %s: beta=%.3f, t=%.2f, p=%.4f\n",
              rn, sm_dec[rn,1], sm_dec[rn,4], sm_dec[rn,5]))
}
cat(sprintf("  R2m=%.4f, R2c=%.4f, AIC=%.1f\n",
            r2(m2_dec)$R2_marginal, r2(m2_dec)$R2_conditional, AIC(m2_dec)))

# p0 → RT (behavioral linkage)
m2_rt <- lmer(rt_ms ~ 1 + trial_cwc + trial_cwc_sq + p0_cwc +
              (1 + trial_cwc | subject),
              data = df2, REML = FALSE, control = lmer_opt)

cat("\n--- RT ~ p0 (behavioral reference) ---\n")
sm_rt <- summary(m2_rt)$coefficients
for (rn in rownames(sm_rt)) {
  cat(sprintf("  %s: beta=%.3f, t=%.2f, p=%.4f\n",
              rn, sm_rt[rn,1], sm_rt[rn,4], sm_rt[rn,5]))
}
cat(sprintf("  R2m=%.4f, R2c=%.4f\n", r2(m2_rt)$R2_marginal, r2(m2_rt)$R2_conditional))

# p0 × w_time interaction on decision pupil
m2_int <- lmer(as.formula(paste(dv2, "~ 1 + trial_cwc + trial_cwc_sq + p0_cwc * w_time_cwc + rt_cwc + blink_count_trial +",
                                "(1 + trial_cwc | subject)")),
               data = df2, REML = FALSE, control = lmer_opt)

cat("\n--- Decision pupil ~ p0 * w_time ---\n")
sm2_int <- summary(m2_int)$coefficients
for (rn in rownames(sm2_int)) {
  if (grepl("p0|w_time", rn)) {
    cat(sprintf("  %s: beta=%.3f, t=%.2f, p=%.4f\n",
                rn, sm2_int[rn,1], sm2_int[rn,4], sm2_int[rn,5]))
  }
}

# ══════════════════════════════════════════════════════════════════════════
# STEP 3: Explore vs Exploit state pupil profiles
# ══════════════════════════════════════════════════════════════════════════
cat("\n========================================\n")
cat("STEP 3: Explore vs Exploit pupil profiles\n")
cat("========================================\n")

df_main$w_state <- cut(df_main$w_time_mean,
                        breaks = c(-Inf, 0.3, 0.7, Inf),
                        labels = c("Explore (w<0.3)", "Transition (0.3-0.7)", "Exploit (w>0.7)"))

cat("\nTrial counts per state:\n")
print(table(df_main$w_state))

# Summary statistics per state
pupil_metrics <- c("baseline_pupil_mean", "decision_pupil_corrected", "rt_ms",
                   "fb_early_prefb_corrected", "fb_mid_prefb_corrected",
                   "fb_late_prefb_corrected", "unsigned_pe_mean", "blink_count_trial")

cat("\nMean (SD) per w_state:\n")
for (metric in pupil_metrics) {
  if (metric %in% names(df_main)) {
    cat(sprintf("\n%s:\n", metric))
    agg <- aggregate(df_main[[metric]], by = list(df_main$w_state),
                     FUN = function(x) c(mean = mean(x, na.rm = TRUE), sd = sd(x, na.rm = TRUE)))
    for (i in 1:nrow(agg)) {
      cat(sprintf("  %s: M=%.1f, SD=%.1f\n", agg[i,1], agg[i,2][1], agg[i,2][2]))
    }
  }
}

# Boxplot: pupil across w_states (base R)
pdf("output/figures/strategy_state_profiles.pdf", width = 12, height = 8)
par(mfrow = c(2, 3))
plot_metrics <- c("decision_pupil_corrected", "fb_early_prefb_corrected",
                  "fb_mid_prefb_corrected", "fb_late_prefb_corrected",
                  "baseline_pupil_mean", "rt_ms")
plot_labels <- c("Decision pupil (corr)", "FB Early (prefb-corr)",
                 "FB Mid (prefb-corr)", "FB Late (prefb-corr)",
                 "Baseline pupil", "RT (ms)")
for (i in seq_along(plot_metrics)) {
  metric <- plot_metrics[i]
  if (metric %in% names(df_main)) {
    boxplot(df_main[[metric]] ~ df_main$w_state,
            main = plot_labels[i], xlab = "", ylab = "",
            col = c("#E41A1C", "#FF7F00", "#377EB8"),
            las = 2, cex.axis = 0.8, outline = FALSE)
  }
}
dev.off()
cat("-> output/figures/strategy_state_profiles.pdf\n")

# ══════════════════════════════════════════════════════════════════════════
# STEP 4: Per-subject PE-pupil coupling → behavioral outcomes
# ══════════════════════════════════════════════════════════════════════════
cat("\n========================================\n")
cat("STEP 4: Per-subject PE-pupil coupling\n")
cat("========================================\n")

subjects <- levels(df_main$subject)
subj_slopes <- data.frame()

for (s in subjects) {
  sub <- df_main[df_main$subject == s, ]
  sub_cc <- sub[complete.cases(sub[, c("fb_late_prefb_corrected", "unsigned_pe_cwc")]), ]
  if (nrow(sub_cc) < 10) next

  m_sub <- lm(fb_late_prefb_corrected ~ unsigned_pe_cwc, data = sub_cc)
  sm <- summary(m_sub)

  # Subject-level summary
  subj_slopes <- rbind(subj_slopes, data.frame(
    subject = s,
    pe_slope = coef(m_sub)["unsigned_pe_cwc"],
    pe_slope_se = sm$coefficients["unsigned_pe_cwc", "Std. Error"],
    pe_slope_p = sm$coefficients["unsigned_pe_cwc", "Pr(>|t|)"],
    pe_slope_t = sm$coefficients["unsigned_pe_cwc", "t value"],
    mean_w = mean(sub$w_time_mean, na.rm = TRUE),
    mean_rt = mean(sub$rt_ms, na.rm = TRUE),
    mean_reward = mean(sub$reward_y, na.rm = TRUE),
    w_slope = coef(lm(w_time_mean ~ trial_in_block, data = sub))["trial_in_block"],
    n_trials = nrow(sub_cc),
    stringsAsFactors = FALSE
  ))
}

cat(sprintf("\n%d subjects with valid PE-pupil coupling estimates\n", nrow(subj_slopes)))
cat(sprintf("PE-pupil slope: M=%.2f, SD=%.2f, range=[%.2f, %.2f]\n",
            mean(subj_slopes$pe_slope), sd(subj_slopes$pe_slope),
            min(subj_slopes$pe_slope), max(subj_slopes$pe_slope)))
cat(sprintf("Significant (p<0.05) positive: %d/%d subjects\n",
            sum(subj_slopes$pe_slope_p < 0.05 & subj_slopes$pe_slope > 0),
            nrow(subj_slopes)))

# Correlate PE-slope with subject-level variables
cat("\n--- Between-subject correlations with PE-pupil slope ---\n")
for (var in c("mean_w", "mean_rt", "w_slope")) {
  r_val <- cor(subj_slopes$pe_slope, subj_slopes[[var]], use = "complete.obs")
  cat(sprintf("  r(PE-slope, %s) = %.3f\n", var, r_val))
}
# mean_reward not available (all NaN in source data)
cat("  mean_reward: not available (NaN in source)\n")

# Scatter plots: PE-slope vs subject-level variables
pdf("output/figures/strategy_subject_coupling.pdf", width = 10, height = 8)
par(mfrow = c(2, 2))
plot_vars <- c("mean_w", "mean_rt", "w_slope")
plot_labels <- c("Mean w_time", "Mean RT (ms)", "w_time slope (learning)")
for (i in 1:3) {
  var <- plot_vars[i]
  plot(subj_slopes[[var]], subj_slopes$pe_slope,
       main = plot_labels[i], xlab = plot_labels[i], ylab = "PE-pupil slope",
       pch = 16, col = "steelblue", cex = 1.5)
  text(subj_slopes[[var]], subj_slopes$pe_slope,
       labels = subj_slopes$subject, pos = 4, cex = 0.7)
  if (nrow(subj_slopes) > 2) {
    abline(lm(pe_slope ~ subj_slopes[[var]], data = subj_slopes),
           col = "red", lty = 2)
  }
  r_val <- cor(subj_slopes$pe_slope, subj_slopes[[var]], use = "complete.obs")
  legend("topright", legend = sprintf("r=%.3f", r_val), bty = "n")
}
# 4th panel: histogram of PE slopes
hist(subj_slopes$pe_slope, main = "PE-slope distribution", xlab = "PE-pupil slope",
     col = "steelblue", breaks = 10)
abline(v = 0, lty = 2, col = "red")
dev.off()
cat("-> output/figures/strategy_subject_coupling.pdf\n")

write.csv(subj_slopes, "output/tables/strategy_subject_slopes.csv", row.names = FALSE)
cat("-> output/tables/strategy_subject_slopes.csv\n")

# ── Forest plot of per-subject PE slopes ──
pdf("output/figures/strategy_subject_forest.pdf", width = 8, height = 6)
subj_slopes_sorted <- subj_slopes[order(subj_slopes$pe_slope), ]
par(mar = c(5, 5, 4, 2))
plot(subj_slopes_sorted$pe_slope, 1:nrow(subj_slopes_sorted),
     pch = 16, col = ifelse(subj_slopes_sorted$pe_slope_p < 0.05, "#E41A1C", "grey50"),
     xlab = "PE-pupil slope (beta)", ylab = "", yaxt = "n",
     main = "Per-subject PE-pupil coupling (late FB, prefb-corrected)")
axis(2, at = 1:nrow(subj_slopes_sorted), labels = subj_slopes_sorted$subject, las = 2, cex.axis = 0.8)
abline(v = 0, lty = 2, col = "grey50")
arrows(subj_slopes_sorted$pe_slope - 1.96 * subj_slopes_sorted$pe_slope_se,
       1:nrow(subj_slopes_sorted),
       subj_slopes_sorted$pe_slope + 1.96 * subj_slopes_sorted$pe_slope_se,
       1:nrow(subj_slopes_sorted),
       angle = 90, code = 3, length = 0.03,
       col = ifelse(subj_slopes_sorted$pe_slope_p < 0.05, "#E41A1C", "grey50"))
legend("bottomright", legend = c("p<0.05", "p>=0.05"),
       col = c("#E41A1C", "grey50"), pch = 16, bty = "n")
dev.off()
cat("-> output/figures/strategy_subject_forest.pdf\n")

# ══════════════════════════════════════════════════════════════════════════
# FINAL SUMMARY
# ══════════════════════════════════════════════════════════════════════════
cat("\n\n========================================\n")
cat("STRATEGY MULTIMODAL ANALYSIS COMPLETE\n")
cat("========================================\n")
cat("Key findings to evaluate:\n")
cat("  1. Does w_time x unsigned_pe interact on late FB pupil?\n")
cat("  2. Does p0 (difficulty) drive decision pupil + RT?\n")
cat("  3. Do explore vs exploit states differ in pupil profiles?\n")
cat("  4. Does per-subject PE-pupil coupling predict learning?\n")
