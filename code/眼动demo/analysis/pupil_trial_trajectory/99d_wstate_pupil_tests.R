#
# 99d_wstate_pupil_tests.R — Are pupil differences across w-states significant?
#
# The descriptive "inverted-U" (explore M=33.3 / transition M=42.7 / exploit M=30.4)
# has never been tested. This script tests whether pupil differs across the three
# w-states defined by w_time_mean thresholds (0.3 / 0.7, as in 09_strategy_multimodal.R).
#
# Method choices (why these):
#   * LMM (lme4) rather than independent-sample t / repeated ANOVA — pupil is nested
#     (trials within 13 subjects), unbalanced across states, and needs subject random
#     effects. w_state is a within-subject factor for most subjects.
#   * Orthogonal quadratic polynomial — the a-priori hypothesis is an inverted-U
#     (transition peak), which is exactly the quadratic trend across 3 ordered levels.
#   * trial_cwc control as SENSITIVITY, not a given — w_state is highly confounded with
#     trial time (explore early, exploit late). We report BOTH unadjusted (descriptive
#     contrast) and trial-adjusted, because the previous w_time diagnostic showed the
#     effect lives/dies depending on this exact control.
#   * Permutation test (within-subject state relabel) — small N + unbalanced states;
#     validates the F-test against a nonparametric null.
#
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib", .libPaths()))
library(lme4)
library(lmerTest)
setwd("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory")
set.seed(20260807)

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)

# ── w-state definition (identical to 09_strategy_multimodal.R) ─────────────
d$w_state <- factor(cut(d$w_time_mean,
                        breaks = c(-Inf, 0.3, 0.7, Inf),
                        labels = c("explore", "transition", "exploit")),
                    levels = c("explore", "transition", "exploit"))

sep <- function(t) cat(sprintf("\n%s\n%s\n", t, paste(rep("=", nchar(t)), collapse = "")))

# ═════════════════════════════════════════════════════════════════════
# A. Descriptive replication + balance check
#    CRITICAL: how many subjects actually enter transition / exploit?
# ═════════════════════════════════════════════════════════════════════
sep("A. DESCRIPTIVE + BALANCE (trials per subject per w-state)")

d_dec <- d[!is.na(d$decision_pupil_corrected), ]
cat("Trial counts per w-state (overall):\n")
print(table(d_dec$w_state))

cat("\nPer-subject trial counts per w-state:\n")
tab <- table(d_dec$subject, d_dec$w_state)
print(tab)

n_trans <- sum(tab[, "transition"] > 0)
n_expl  <- sum(tab[, "exploit"] > 0)
cat(sprintf("\nSubjects entering transition: %d/%d; subjects entering exploit: %d/%d\n",
            n_trans, nrow(tab), n_expl, nrow(tab)))

cat("\nDescriptive decision pupil per w-state:\n")
for (st in c("explore", "transition", "exploit")) {
  x <- d_dec$decision_pupil_corrected[d_dec$w_state == st]
  cat(sprintf("  %-11s n=%-4d M=%6.1f SD=%5.1f\n", st, sum(!is.na(x)), mean(x, na.rm = TRUE), sd(x, na.rm = TRUE)))
}
cat(sprintf("  %-11s n=%-4d M=%6.1f SD=%5.1f\n", "ALL",
            nrow(d_dec), mean(d_dec$decision_pupil_corrected, na.rm = TRUE),
            sd(d_dec$decision_pupil_corrected, na.rm = TRUE)))

# ═════════════════════════════════════════════════════════════════════
# B. LMM: does decision pupil differ across w-states?
#    Two versions:
#      B1 unadjusted   — the descriptive contrast, as-is
#      B2 trial-adjusted — does state explain variance beyond trial time?
#    Full covariate set as in 04/99 (RT + blinks), random slope on trial.
# ═════════════════════════════════════════════════════════════════════
sep("B. LMM: w_state effect on decision pupil (unadjusted vs trial-adjusted)")

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
vars <- c("decision_pupil_corrected", "trial_cwc", "trial_cwc_sq",
          "rt_cwc", "blink_count_trial")
dB <- d_dec[complete.cases(d_dec[, vars]), ]

m_B1 <- lmer(decision_pupil_corrected ~ w_state + rt_cwc + blink_count_trial +
               (1 + trial_cwc | subject),
             data = dB, REML = FALSE, control = lmer_opt)
m_B2 <- lmer(decision_pupil_corrected ~ w_state + trial_cwc + trial_cwc_sq +
               rt_cwc + blink_count_trial + (1 + trial_cwc | subject),
             data = dB, REML = FALSE, control = lmer_opt)

for (nm in c("m_B1", "m_B2")) {
  m <- get(nm)
  f <- anova(m)          # lmerTest Satterthwaite F-tests for fixed effects
  cat(sprintf("\n[%s] w_state F(%d,%s) = %.2f, p = %.4f\n",
              nm, f["w_state","NumDF"], f["w_state","DenDF"],
              f["w_state","F value"], f["w_state","Pr(>F)"]))
}

# ═════════════════════════════════════════════════════════════════════
# C. Orthogonal quadratic contrast — the a-priori inverted-U test.
#    map ordered levels to poly(1,2,3,2) — lin & quad components.
#    Under both B1 and B2 specifications.
# ═════════════════════════════════════════════════════════════════════
sep("C. QUADRATIC TREND (inverted-U) via orthogonal polynomial")

dB$w_ord <- as.numeric(dB$w_state)          # 1/2/3
dB$w_lin <- dB$w_ord - mean(dB$w_ord)       # contrast coding ~ lin
dB$w_quad <- dB$w_ord^2 - (4 * dB$w_ord) + 2 # orthogonal quadratic on 1,2,3

for (spec in c("no_trial", "with_trial")) {
  if (spec == "no_trial") {
    mc <- lmer(decision_pupil_corrected ~ w_lin + w_quad + rt_cwc + blink_count_trial +
                 (1 + trial_cwc | subject), data = dB, REML = FALSE, control = lmer_opt)
  } else {
    mc <- lmer(decision_pupil_corrected ~ w_lin + w_quad + trial_cwc + trial_cwc_sq +
                 rt_cwc + blink_count_trial + (1 + trial_cwc | subject),
               data = dB, REML = FALSE, control = lmer_opt)
  }
  sc <- summary(mc)$coefficients
  cat(sprintf("\n[%s]\n", spec))
  cat(sprintf("  linear (monotonic trend)   beta=%7.2f  t=%5.2f  p=%6.4f\n",
              sc["w_lin","Estimate"], sc["w_lin","t value"], sc["w_lin","Pr(>|t|)"]))
  cat(sprintf("  quadratic (inverted-U peak) beta=%7.2f  t=%5.2f  p=%6.4f\n",
              sc["w_quad","Estimate"], sc["w_quad","t value"], sc["w_quad","Pr(>|t|)"]))
}

# ═════════════════════════════════════════════════════════════════════
# D. Pairwise comparisons between states (lmerTest::contest, Satterthwaite df)
#    B1 model, treatment coding ref=explore: fixed effects are
#    (Intercept), w_statetransition, w_stateexploit, rt_cwc, blink_count_trial.
#    Tukey correction not available (no emmeans/multcomp); report raw + Bonferroni.
# ═════════════════════════════════════════════════════════════════════
sep("D. PAIRWISE CONTRASTS (B1 model, raw p / Bonferroni)")

# contrast rows for the 5 fixed-effect coefficients
L <- rbind(
  "transition - explore"    = c(0,  1,  0, 0, 0),
  "exploit    - explore"    = c(0,  0,  1, 0, 0),
  "exploit    - transition" = c(0, -1,  1, 0, 0)
)
ct <- contest(m_B1, L, joint = FALSE)
print(data.frame(contrast = rownames(L),
                 est = ct$Estimate, t = ct$`t value`,
                 df = ct$df, p_raw = ct$`Pr(>|t|)`,
                 p_bonf = pmin(1, ct$`Pr(>|t|)` * 3)),
      digits = 3, row.names = FALSE)

# ═════════════════════════════════════════════════════════════════════
# E. Within-subject permutation test on the adjusted model (B2)
#    Relabel w_state per subject, refit, null F distribution.
# ═════════════════════════════════════════════════════════════════════
sep("E. PERMUTATION TEST (within-subject w_state relabel, adjusted model)")

N_PERM <- 200
orig_state <- dB$w_state
obs_F <- anova(m_B2)["w_state", "F value"]
null_F <- numeric(N_PERM)
for (i in 1:N_PERM) {
  dB$w_state <- ave(as.integer(dB$w_state), dB$subject, FUN = function(x) sample(x))
  dB$w_state <- factor(dB$w_state, levels = c(1, 2, 3),
                       labels = c("explore", "transition", "exploit"))
  mp <- lmer(decision_pupil_corrected ~ w_state + trial_cwc + trial_cwc_sq +
               rt_cwc + blink_count_trial + (1 + trial_cwc | subject),
             data = dB, REML = FALSE, control = lmer_opt)
  null_F[i] <- anova(mp)["w_state", "F value"]
}
dB$w_state <- orig_state
p_perm <- mean(null_F >= obs_F)
cat(sprintf("Observed F = %.2f | null M=%.2f SD=%.2f range=[%.2f, %.2f]\n",
            obs_F, mean(null_F), sd(null_F), min(null_F), max(null_F)))
cat(sprintf("Permutation p (one-sided, F>=obs) = %.4f (%d perms)\n", p_perm, N_PERM))

# ═════════════════════════════════════════════════════════════════════
# F. Replicate the same w_state test on the OTHER pupil windows
#    (is the inverted-U specific to decision pupil, or general?)
# ═════════════════════════════════════════════════════════════════════
sep("F. w_state effect across ALL pupil windows (adjusted model, B2-style)")

win_vars <- list(
  baseline = "baseline_pupil_mean",
  decision = "decision_pupil_corrected",
  fb_early = "fb_early_prefb_corrected",
  fb_mid   = "fb_mid_prefb_corrected",
  fb_late  = "fb_late_prefb_corrected"
)
for (wn in names(win_vars)) {
  wv <- win_vars[[wn]]
  dd <- d_dec[complete.cases(d_dec[, c(wv, "trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial")]), ]
  if (nrow(dd) < 30) { cat(sprintf("  %-9s skipped (n=%d)\n", wn, nrow(dd))); next }
  mw <- lmer(as.formula(paste0(wv, " ~ w_state + trial_cwc + trial_cwc_sq + rt_cwc + ",
                               "blink_count_trial + (1 + trial_cwc | subject)")),
             data = dd, REML = FALSE, control = lmer_opt)
  fw <- anova(mw)["w_state", ]
  cat(sprintf("  %-9s: F(%.0f, %.0f) = %6.2f, p = %6.4f\n",
              wn, fw["NumDF"], fw["DenDF"], fw["F value"], fw["Pr(>F)"]))
}

cat("\n=== 99d_wstate_pupil_tests.R done ===\n")
