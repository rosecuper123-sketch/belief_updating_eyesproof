#
# 99d_power_analysis.R — Formal-experiment power analysis for w_time -> decision pupil
#
# Question from pilot (n=13): the effect (b=63.2, p=0.034) is jackknife-unstable.
# Is that instability "normal" at n=13, and how many subjects does the formal
# experiment need to reliably detect it?
#
# Approach: parametric-bootstrap power. Treat observed data as truth; generate
# synthetic datasets by resampling subjects with replacement (preserving each
# subject's real predictor matrix, including the w-trial collinearity), simulate
# outcome from fitted fixed effects + variance components, refit, record p.
#
#   A. Variance components of the full model (incl. trial random slope)
#   B. Does a random slope on w_time_cwc estimate meaningful between-subject
#      heterogeneity? (LRT + slope SD)  -- distinguishes "small universal effect"
#      vs "effect only in a subset"
#   C. Per-subject within-SS of w_time  -- shows how imbalanced predictor info is
#   D. Power curves: n_subj in {13,20,30,40} x true b_w in {63, 40, 24}
#
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib", .libPaths()))
library(lme4)
library(lmerTest)
setwd("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory")
set.seed(20260812)
out <- file("output/99d_power_analysis.txt", open = "w")
sink(out)

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)
vars <- c("decision_pupil_corrected", "trial_cwc", "trial_cwc_sq",
          "rt_cwc", "blink_count_trial", "w_time_cwc", "unsigned_pe_cwc",
          "belief_update_cwc", "transition_proximity_cwc")
d <- d[complete.cases(d[, vars]), ]
cat(sprintf("Data: %d rows, %d subjects\n\n", nrow(d), length(unique(d$subject))))
lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
FULL <- decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
  rt_cwc + blink_count_trial + w_time_cwc + unsigned_pe_cwc +
  belief_update_cwc + transition_proximity_cwc + (1 + trial_cwc | subject)

# ════════════════════════════════════════════════════════════════
# A. Variance components of the full model
# ════════════════════════════════════════════════════════════════
cat("═══ A. FULL MODEL: FIXED EFFECTS & VARIANCE COMPONENTS ═══\n")
m0 <- lmer(FULL, data = d, REML = TRUE, control = lmer_opt)
print(fixef(m0))
vc <- as.data.frame(VarCorr(m0))
print(vc[, c("grp", "var1", "sdcor", "vcov")])
sigma_e <- sigma(m0)
cat(sprintf("\nResidual SD = %.2f  (decision pupil SD = %.2f)\n",
            sigma_e, sd(d$decision_pupil_corrected, na.rm = TRUE)))

# ════════════════════════════════════════════════════════════════
# B. Random slope on w_time? Does between-subject heterogeneity exist?
# ════════════════════════════════════════════════════════════════
cat("\n═══ B. BETWEEN-SUBJECT HETEROGENEITY IN w_time SLOPE ═══\n")
m_rs <- lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
               rt_cwc + blink_count_trial + w_time_cwc + unsigned_pe_cwc +
               belief_update_cwc + transition_proximity_cwc +
               (1 + trial_cwc + w_time_cwc | subject),
             data = d, REML = FALSE, control = lmer_opt)
cat("Model with random slope on w_time (REML=FALSE):\n")
vcr <- as.data.frame(VarCorr(m_rs))
print(vcr[, c("grp", "var1", "sdcor", "vcov")])
cat(sprintf("w_time slope SD (between-subject) = %.2f\n",
            vcr$sdcor[vcr$grp == "subject" & vcr$var1 == "w_time_cwc"]))
cat(sprintf("Fixed w_time effect (mean slope): beta=%.2f, t=%.2f\n",
            fixef(m_rs)["w_time_cwc"], summary(m_rs)$coefficients["w_time_cwc", "t value"]))
lrt_rs <- tryCatch(anova(m0, m_rs), error = function(e) NULL)
if (!is.null(lrt_rs)) {
  cat(sprintf("LRT (adding w_time random slope): chi2=%.2f, p=%.4f\n",
              lrt_rs[2, "Chisq"], lrt_rs[2, "Pr(>Chisq)"]))
}
# sanity: within-subject conditional slope SD (from 99c logic) vs its noise floor
subj_slopes <- numeric()
for (s in levels(d$subject)) {
  ds <- d[d$subject == s, ]
  if (sd(ds$w_time_cwc, na.rm = TRUE) < 1e-6) next
  subj_slopes <- c(subj_slopes,
                   coef(lm(decision_pupil_corrected ~ w_time_cwc + trial_cwc + trial_cwc_sq,
                           data = ds))["w_time_cwc"])
}
cat(sprintf("Observed per-subject conditional slopes: n=%d, M=%.1f, SD=%.1f, range=[%.1f, %.1f]\n",
            length(subj_slopes), mean(subj_slopes), sd(subj_slopes),
            min(subj_slopes), max(subj_slopes)))

# ════════════════════════════════════════════════════════════════
# C. Per-subject within-SS of w_time (predictor information imbalance)
# ════════════════════════════════════════════════════════════════
cat("\n═══ C. WITHIN-SUBJECT VARIANCE OF w_time (info contribution) ═══\n")
ss <- tapply(d$w_time_cwc, d$subject, function(x) sum(x^2))
cat(sprintf("Per-subject within-SS(w_time): total=%.1f, mean=%.1f, min=%.1f, max=%.1f\n",
            sum(ss), mean(ss), min(ss), max(ss)))
ord <- order(ss)
for (s in names(ss)[ord]) {
  cat(sprintf("  %-4s SS=%-7.1f  (%.1f%% of total)\n",
              s, ss[[s]], 100 * ss[[s]] / sum(ss)))
}
cat(sprintf("\nTop-3 subjects contribute %.1f%% of all within-subject w variance\n",
            100 * sum(sort(ss, decreasing = TRUE)[1:3]) / sum(ss)))

# ════════════════════════════════════════════════════════════════
# D. Parametric-bootstrap power analysis
# ════════════════════════════════════════════════════════════════
cat("\n═══ D. POWER TO DETECT w_time EFFECT AT LARGER n ═══\n")

fit0 <- m0
beta_true <- fixef(fit0)                      # use observed fixed effects as truth
RE_fix <- beta_true["w_time_cwc"]             # observed b_w (t=2.15, p=0.034)
VC <- VarCorr(fit0)
S_re <- as.matrix(VC$subject)                 # random-effects covariance (intercept, trial)
n_trials <- table(d$subject)                  # per-subject trial counts (real)
subj_id <- names(n_trials)

# predictor matrices per real subject (keep collinearity structure intact)
X_subj <- lapply(subj_id, function(s) {
  ds <- d[d$subject == s, ]
  as.matrix(ds[, c("trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
                   "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
                   "transition_proximity_cwc")])
})
names(X_subj) <- subj_id

power_sim <- function(n_subj, b_w, n_rep = 100) {
  keep <- numeric(n_rep)
  fails <- 0
  for (r in 1:n_rep) {
    chosen <- sample(subj_id, n_subj, replace = TRUE)
    sim <- data.frame()
    for (s in chosen) {
      X <- X_subj[[s]]
      nt <- nrow(X)
      # random effects for this subject (intercept, trial slope)
      be <- as.numeric(MASS::mvrnorm(1, c(0, 0), S_re))
      mu <- beta_true["(Intercept)"] + be[1] +
        (beta_true["trial_cwc"] + be[2]) * X[, "trial_cwc"] +
        beta_true["trial_cwc_sq"] * X[, "trial_cwc_sq"] +
        beta_true["rt_cwc"] * X[, "rt_cwc"] +
        beta_true["blink_count_trial"] * X[, "blink_count_trial"] +
        b_w * X[, "w_time_cwc"] +
        beta_true["unsigned_pe_cwc"] * X[, "unsigned_pe_cwc"] +
        beta_true["belief_update_cwc"] * X[, "belief_update_cwc"] +
        beta_true["transition_proximity_cwc"] * X[, "transition_proximity_cwc"]
      y <- mu + rnorm(nt, 0, sigma_e)
      sim <- rbind(sim, data.frame(subject = s, trial_cwc = X[, "trial_cwc"],
                                   trial_cwc_sq = X[, "trial_cwc_sq"],
                                   rt_cwc = X[, "rt_cwc"],
                                   blink_count_trial = X[, "blink_count_trial"],
                                   w_time_cwc = X[, "w_time_cwc"],
                                   unsigned_pe_cwc = X[, "unsigned_pe_cwc"],
                                   belief_update_cwc = X[, "belief_update_cwc"],
                                   transition_proximity_cwc = X[, "transition_proximity_cwc"],
                                   decision_pupil_corrected = y))
    }
    mfit <- tryCatch(lmer(FULL, data = sim, REML = FALSE, control = lmer_opt),
                     error = function(e) NULL)
    if (is.null(mfit)) { fails <- fails + 1; next }
    pval <- tryCatch(summary(mfit)$coefficients["w_time_cwc", "Pr(>|t|)"],
                     error = function(e) NA)
    keep[r] <- ifelse(is.na(pval), 0, pval < 0.05)
  }
  c(power = mean(keep), fails = fails)
}

cat(sprintf("Using observed fixed effects as truth; residual SD=%.2f; trial random slope preserved\n", sigma_e))
cat("Monte Carlo: subjects resampled with replacement (parametric bootstrap); 100 reps per cell\n\n")
cat(sprintf("%-8s | %-8s | %-8s | %-8s\n", "b_w_true", "n=13", "n=20", "n=30", "n=40"))
cat("--------------------------------------------------------\n")
results <- list()
for (bw in c(63, 40, 24)) {
  cells <- c()
  for (nsub in c(13, 20, 30, 40)) {
    res <- power_sim(nsub, bw, n_rep = 100)
    cells <- c(cells, sprintf("%.0f%%", 100 * res["power"]))
    cat(sprintf("  done: b_w=%d, n=%d -> power=%.0f%% (fails=%d)\n",
                bw, nsub, 100 * res["power"], res["fails"]))
  }
  cat(sprintf("%-8d | %-8s | %-8s | %-8s | %-8s\n", bw, cells[1], cells[2], cells[3], cells[4]))
}

cat("\nNote: n=13 row is a sanity check — should approximate the observed p=0.034 being borderline.\n")
cat("Interpretation: power >= 80%% needed for a formal experiment.\n")
sink()
close(out)
cat("Done. Results written to output/99d_power_analysis.txt\n")
