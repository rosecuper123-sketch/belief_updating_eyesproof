#
# 10_crossing_alignment.R — Crossing-trial-aligned pupil analysis
#
# Uses crossing_trial_median (from posterior) to realign trials relative to
# each subject's strategy switch point, revealing pre/post-switching pupil dynamics.
#
# Analyses:
#   A: Pupil trajectories aligned to crossing point
#   B: PE-pupil coupling pre vs post switching (PE × post_crossing)
#   C: crossing_trial_median as L2 predictor (early vs late switchers)
#   D: S26 non-learner comparison
#
# Input:  output/analysis_ready.csv
# Output: output/figures/crossing_*.pdf, output/tables/crossing_*.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "trial_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)
df_main <- subset(df, analysis_include == TRUE)

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ── Create trial_rel_crossing ────────────────────────────────────────────
cat("=== Crossing Trial Distribution ===\n")
for (s in levels(df_main$subject)) {
  sub <- df_main[df_main$subject == s, ]
  ct_prob <- sub$crossing_trial_prob[1]
  ct_med  <- sub$crossing_trial_median[1]
  ct_q025 <- sub$crossing_trial_q025[1]
  ct_q975 <- sub$crossing_trial_q975[1]
  cat(sprintf("  %s: prob=%.2f, median=%.0f [%.0f, %.0f], w=%.3f\n",
              s, ct_prob, ct_med, ct_q025, ct_q975, mean(sub$w_time_mean, na.rm=TRUE)))
}

# Create alignment variable
df_main$trial_rel_crossing <- df_main$trial_in_block - df_main$crossing_trial_median
df_main$post_crossing <- df_main$trial_rel_crossing >= 0
df_main$crossing_valid <- df_main$crossing_trial_prob >= 0.5  # S26 excluded

cat(sprintf("\nCrossing-valid subjects: %d/%d\n",
            length(unique(df_main$subject[df_main$crossing_valid])),
            length(unique(df_main$subject))))

# ══════════════════════════════════════════════════════════════════════════
# ANALYSIS A: Pupil trajectories aligned to crossing point
# ══════════════════════════════════════════════════════════════════════════
cat("\n===== A: Crossing-aligned pupil trajectories =====\n")

df_cross <- subset(df_main, crossing_valid == TRUE & !is.na(trial_rel_crossing))

# Per-subject loess smooth overlay
subjects_valid <- unique(df_cross$subject)
n_subj <- length(subjects_valid)

pupil_windows <- list(
  baseline = list(var = "baseline_pupil_mean", label = "Baseline pupil"),
  decision = list(var = "decision_pupil_corrected", label = "Decision pupil (corrected)"),
  fb_late  = list(var = "fb_late_prefb_corrected", label = "FB Late (prefb-corrected)")
)

pdf("output/figures/crossing_trajectories.pdf", width = 14, height = 12)
par(mfrow = c(3, 2))

for (wi in seq_along(pupil_windows)) {
  win <- pupil_windows[[wi]]
  dv <- win$var

  # Left: per-subject smooths
  plot(0, type = "n",
       xlim = range(df_cross$trial_rel_crossing, na.rm = TRUE),
       ylim = range(df_cross[[dv]], na.rm = TRUE),
       main = paste(win$label, "- Per-subject"),
       xlab = "Trial relative to crossing", ylab = "Pupil (a.u.)")
  abline(v = 0, lty = 2, col = "red", lwd = 2)

  for (s in subjects_valid) {
    sub <- df_cross[df_cross$subject == s, ]
    sub <- sub[order(sub$trial_rel_crossing), ]
    sub_cc <- sub[complete.cases(sub[, c(dv, "trial_rel_crossing")]), ]
    if (nrow(sub_cc) >= 10) {
      lo <- loess(as.formula(paste(dv, "~ trial_rel_crossing")),
                  data = sub_cc, span = 0.6)
      newx <- seq(min(sub_cc$trial_rel_crossing), max(sub_cc$trial_rel_crossing), length.out = 100)
      lines(newx, predict(lo, newdata = data.frame(trial_rel_crossing = newx)),
            col = rgb(0, 0, 0, 0.3), lwd = 1)
    }
  }

  # Right: group mean ± SE (binned)
  df_cross$rel_bin <- round(df_cross$trial_rel_crossing / 3) * 3  # 3-trial bins
  agg <- aggregate(df_cross[[dv]], by = list(df_cross$rel_bin),
                   FUN = function(x) c(mean = mean(x, na.rm = TRUE),
                                       se = sd(x, na.rm = TRUE) / sqrt(sum(!is.na(x)))))
  agg <- agg[order(agg$Group.1), ]
  n_bin <- table(df_cross$rel_bin)
  agg$n <- n_bin[match(agg$Group.1, names(n_bin))]

  plot(agg$Group.1, agg$x[, "mean"], type = "n",
       xlim = range(df_cross$trial_rel_crossing, na.rm = TRUE),
       ylim = range(df_cross[[dv]], na.rm = TRUE),
       main = paste(win$label, "- Group mean ± SE"),
       xlab = "Trial relative to crossing", ylab = "Pupil (a.u.)")
  abline(v = 0, lty = 2, col = "red", lwd = 2)
  # Only plot bins with >= 3 subjects
  good <- agg$n >= 3
  arrows(agg$Group.1[good], agg$x[good, "mean"] - agg$x[good, "se"],
         agg$Group.1[good], agg$x[good, "mean"] + agg$x[good, "se"],
         angle = 90, code = 3, length = 0.03, col = "grey60")
  lines(agg$Group.1[good], agg$x[good, "mean"], col = "steelblue", lwd = 2.5)
  points(agg$Group.1[good], agg$x[good, "mean"], pch = 16,
         col = "steelblue", cex = sqrt(agg$n[good]) / 3)
}
dev.off()
cat("-> output/figures/crossing_trajectories.pdf\n")

# ══════════════════════════════════════════════════════════════════════════
# ANALYSIS B: PE-pupil coupling pre vs post crossing
# ══════════════════════════════════════════════════════════════════════════
cat("\n===== B: PE x post_crossing interaction =====\n")

dv_b <- "fb_late_prefb_corrected"
vars_b <- c(dv_b, "trial_rel_crossing", "unsigned_pe_cwc", "post_crossing",
            "rt_cwc", "blink_count_trial")
df_b <- df_cross[complete.cases(df_cross[, vars_b]), ]
cat(sprintf("Complete cases: %d (crossing-valid subjects only)\n", nrow(df_b)))

# M1: PE + post_crossing main effects
m_b1 <- lmer(as.formula(paste(dv_b,
    "~ 1 + trial_rel_crossing + unsigned_pe_cwc + post_crossing + rt_cwc + blink_count_trial + (1 | subject)")),
    data = df_b, REML = FALSE, control = lmer_opt)

# M2: PE × post_crossing interaction
m_b2 <- lmer(as.formula(paste(dv_b,
    "~ 1 + trial_rel_crossing + unsigned_pe_cwc * post_crossing + rt_cwc + blink_count_trial + (1 | subject)")),
    data = df_b, REML = FALSE, control = lmer_opt)

cat("\nM1 (main effects):\n")
sm1 <- summary(m_b1)$coefficients
for (rn in rownames(sm1)) {
  cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n", rn, sm1[rn,1], sm1[rn,4], sm1[rn,5]))
}
cat(sprintf("  AIC=%.1f, R2m=%.4f\n", AIC(m_b1), r2(m_b1)$R2_marginal))

cat("\nM2 (PE x post_crossing):\n")
sm2 <- summary(m_b2)$coefficients
for (rn in rownames(sm2)) {
  cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n", rn, sm2[rn,1], sm2[rn,4], sm2[rn,5]))
}
cat(sprintf("  AIC=%.1f, R2m=%.4f\n", AIC(m_b2), r2(m_b2)$R2_marginal))

# Simple slopes: pre vs post
cat("\nSimple slopes:\n")
for (post_val in c(FALSE, TRUE)) {
  sub <- df_b[df_b$post_crossing == post_val, ]
  m_sub <- lm(as.formula(paste(dv_b, "~ unsigned_pe_cwc")), data = sub)
  sm <- summary(m_sub)$coefficients
  label <- if (post_val) "Post-crossing" else "Pre-crossing"
  cat(sprintf("  %s: unsigned_pe beta=%.2f, t=%.2f, p=%.4f, n=%d\n",
              label, sm["unsigned_pe_cwc", 1], sm["unsigned_pe_cwc", 3],
              sm["unsigned_pe_cwc", 4], nrow(sub)))
}

# Visualize PE × post_crossing
pdf("output/figures/crossing_pe_interaction.pdf", width = 10, height = 5)
par(mfrow = c(1, 2))
for (post_val in c(FALSE, TRUE)) {
  sub <- df_b[df_b$post_crossing == post_val, ]
  plot(sub$unsigned_pe_cwc, sub[[dv_b]],
       main = if (post_val) "Post-crossing" else "Pre-crossing",
       xlab = "Unsigned PE (CWC)", ylab = "FB Late pupil (prefb-corrected)",
       pch = 16, col = rgb(0, 0, 0, 0.15), cex = 0.6)
  abline(lm(sub[[dv_b]] ~ sub$unsigned_pe_cwc), col = "steelblue", lwd = 2)
  r_val <- cor(sub$unsigned_pe_cwc, sub[[dv_b]], use = "complete.obs")
  legend("topleft", legend = sprintf("r=%.3f, n=%d", r_val, nrow(sub)), bty = "n")
}
dev.off()
cat("-> output/figures/crossing_pe_interaction.pdf\n")

# ══════════════════════════════════════════════════════════════════════════
# ANALYSIS C: crossing_trial_median as L2 predictor
# ══════════════════════════════════════════════════════════════════════════
cat("\n===== C: crossing_trial_median as L2 predictor =====\n")

# C1: Does crossing_trial_median predict mean pupil levels?
# Between-subject correlation
subj_means <- aggregate(cbind(baseline_pupil_mean, decision_pupil_corrected,
                               fb_late_prefb_corrected, fb_early_prefb_corrected) ~ subject,
                        data = df_cross, FUN = mean, na.rm = TRUE)
subj_meta <- unique(df_cross[, c("subject", "crossing_trial_median", "crossing_trial_prob")])
subj_means <- merge(subj_means, subj_meta, by = "subject")

cat("\nBetween-subject correlations with crossing_trial_median:\n")
for (v in c("baseline_pupil_mean", "decision_pupil_corrected", "fb_late_prefb_corrected")) {
  rv <- cor(subj_means[[v]], subj_means$crossing_trial_median, use = "complete.obs")
  cat(sprintf("  r(%s, crossing_median) = %.3f\n", v, rv))
}

# C2: crossing_trial_median × trial_rel_crossing interaction
# Does the pupil trajectory around crossing differ by switching time?
dv_c <- "fb_late_prefb_corrected"
vars_c <- c(dv_c, "trial_rel_crossing", "crossing_trial_median",
            "unsigned_pe_cwc", "rt_cwc", "blink_count_trial")
df_c <- df_cross[complete.cases(df_cross[, vars_c]), ]

m_c <- lmer(as.formula(paste(dv_c,
    "~ 1 + trial_rel_crossing * crossing_trial_median + unsigned_pe_cwc + rt_cwc + blink_count_trial + (1 | subject)")),
    data = df_c, REML = FALSE, control = lmer_opt)

cat("\nCrossing_trial_median × trial_rel_crossing interaction:\n")
sm_c <- summary(m_c)$coefficients
for (rn in rownames(sm_c)) {
  cat(sprintf("  %s: beta=%.3f, t=%.2f, p=%.4f\n", rn, sm_c[rn,1], sm_c[rn,4], sm_c[rn,5]))
}
cat(sprintf("  AIC=%.1f, R2m=%.4f\n", AIC(m_c), r2(m_c)$R2_marginal))

# ══════════════════════════════════════════════════════════════════════════
# ANALYSIS D: S26 non-learner comparison
# ══════════════════════════════════════════════════════════════════════════
cat("\n===== D: S26 non-learner analysis =====\n")

s26 <- df_main[df_main$subject == "S26", ]
others_pre <- df_main[df_main$crossing_valid == TRUE & df_main$post_crossing == FALSE, ]

cat(sprintf("S26: n=%d trials, w_time=%.4f (constant), p0=%.2f\n",
            nrow(s26), mean(s26$w_time_mean), mean(s26$p0)))
cat(sprintf("Others (pre-crossing): n=%d trials, mean_w=%.4f\n",
            nrow(others_pre), mean(others_pre$w_time_mean, na.rm = TRUE)))

# Compare S26 vs others' pre-crossing phase
compare_vars <- c("baseline_pupil_mean", "decision_pupil_corrected",
                  "fb_early_prefb_corrected", "fb_mid_prefb_corrected",
                  "fb_late_prefb_corrected", "rt_ms", "blink_count_trial",
                  "unsigned_pe_mean")

cat("\nS26 vs Others (pre-crossing) — means:\n")
cat(sprintf("%-30s %10s %10s\n", "Variable", "S26", "Others(pre)"))
for (v in compare_vars) {
  if (v %in% names(df_main)) {
    m_s26 <- mean(s26[[v]], na.rm = TRUE)
    m_oth <- mean(others_pre[[v]], na.rm = TRUE)
    cat(sprintf("%-30s %10.1f %10.1f\n", v, m_s26, m_oth))
  }
}

# S26 PE-pupil coupling (should be weak if S26 doesn't care about PE)
s26_cc <- s26[complete.cases(s26[, c("fb_late_prefb_corrected", "unsigned_pe_cwc")]), ]
if (nrow(s26_cc) > 10) {
  m_s26_pe <- lm(fb_late_prefb_corrected ~ unsigned_pe_cwc, data = s26_cc)
  sm_s26 <- summary(m_s26_pe)$coefficients
  cat(sprintf("\nS26 PE-pupil coupling: beta=%.2f, t=%.2f, p=%.4f, n=%d\n",
              sm_s26["unsigned_pe_cwc", 1], sm_s26["unsigned_pe_cwc", 3],
              sm_s26["unsigned_pe_cwc", 4], nrow(s26_cc)))
}

# ══════════════════════════════════════════════════════════════════════════
# SUMMARY
# ══════════════════════════════════════════════════════════════════════════
cat("\n\n========================================\n")
cat("CROSSING-ALIGNED ANALYSIS COMPLETE\n")
cat("========================================\n")
cat("Output:\n")
cat("  output/figures/crossing_trajectories.pdf\n")
cat("  output/figures/crossing_pe_interaction.pdf\n")
