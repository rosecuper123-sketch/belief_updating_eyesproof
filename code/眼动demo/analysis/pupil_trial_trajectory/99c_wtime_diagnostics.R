#
# 99c_wtime_diagnostics.R — Is the w_time -> decision pupil effect an artifact?
#
# Tests three competing explanations for the significant conditional effect (b=63.2, p=0.034):
#   1) Genuine weak within-subject suppression effect
#   2) Statistical artifact: w_time is a deterministic function of trial, may absorb
#      non-linear fatigue dynamics that quadratic trial term misses
#   3) Non-universal: effect present only in a subset of subjects
#
# Diagnostics:
#   A. Sign-consistency tests (binomial) for simple vs CONDITIONAL per-subject slopes
#   B. Higher-order trial polynomials (cubic/quartic): does w_time survive?
#   C. Within-subject permutation test: null distribution of b_w
#   D. Split-half reliability: first vs second half of block
#   E. Influence: leave-one-out already done; here exclude extreme-slope subjects
#
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib", .libPaths()))
library(lme4)
library(lmerTest)
library(performance)
setwd("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory")
set.seed(20260807)

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)
vars <- c("decision_pupil_corrected", "trial_cwc", "trial_cwc_sq",
          "rt_cwc", "blink_count_trial", "w_time_cwc", "unsigned_pe_cwc",
          "belief_update_cwc", "transition_proximity_cwc")
d <- d[complete.cases(d[, vars]), ]
cat(sprintf("Data: %d rows, %d subjects\n", nrow(d), length(unique(d$subject))))
lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

full_formula <- decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
  rt_cwc + blink_count_trial + w_time_cwc + unsigned_pe_cwc +
  belief_update_cwc + transition_proximity_cwc + (1 + trial_cwc | subject)

sep <- function(t) cat(sprintf("\n%s\n%s\n", t, paste(rep("=", nchar(t)), collapse = "")))

# ══════════════════════════════════════════════════════════════════
# A. Per-subject CONDITIONAL slopes (w_time partial, controlling trial+trial^2)
#    vs SIMPLE slopes. Test sign consistency with binomial test.
# ══════════════════════════════════════════════════════════════════
sep("A. PER-SUBJECT SLOPES: SIMPLE vs CONDITIONAL + sign tests")

subj <- data.frame()
for (s in levels(d$subject)) {
  ds <- d[d$subject == s, ]
  if (sd(ds$w_time_cwc, na.rm = TRUE) < 1e-6) {
    subj <- rbind(subj, data.frame(subject = s, simple = NA, cond = NA,
                                   simple_p = NA, cond_p = NA, note = "no w var"))
    next
  }
  m_simple <- lm(decision_pupil_corrected ~ w_time_cwc, data = ds)
  m_cond <- lm(decision_pupil_corrected ~ w_time_cwc + trial_cwc + trial_cwc_sq,
               data = ds)  # control trial (as in LMM), no RT/blinks for per-subject df
  subj <- rbind(subj, data.frame(
    subject = s,
    simple = coef(m_simple)["w_time_cwc"],
    cond   = coef(m_cond)["w_time_cwc"],
    simple_p = summary(m_simple)$coefficients["w_time_cwc","Pr(>|t|)"],
    cond_p   = summary(m_cond)$coefficients["w_time_cwc","Pr(>|t|)"],
    note = ""))
}
print(subj, digits = 3, row.names = FALSE)

est <- subj[!is.na(subj$simple), ]
n_est <- nrow(est)
# Simple-slope sign test
k_simple <- sum(est$simple > 0)
p_simple <- binom.test(k_simple, n_est, p = 0.5, alternative = "greater")$p.value
# Conditional-slope sign test
k_cond <- sum(est$cond > 0)
p_cond <- binom.test(k_cond, n_est, p = 0.5, alternative = "greater")$p.value
cat(sprintf("\nSimple slopes:    %d/%d positive, binom p=%.4f (one-sided)\n", k_simple, n_est, p_simple))
cat(sprintf("Conditional slopes: %d/%d positive, binom p=%.4f (one-sided)\n", k_cond, n_est, p_cond))
cat(sprintf("\nMean simple=%.2f, mean conditional=%.2f\n",
            mean(est$simple), mean(est$cond)))
cat("Note: conditional slope = partial effect of w_time controlling trial+trial^2 per subject\n")

# ══════════════════════════════════════════════════════════════════
# B. Higher-order trial polynomials: does w_time survive beyond cubic/quartic time?
# ══════════════════════════════════════════════════════════════════
sep("B. HIGHER-ORDER TIME CONTROL: w_time vs cubic/quartic trial")

d$trial_cwc_3 <- d$trial_cwc^3
d$trial_cwc_4 <- d$trial_cwc^4

base_lin  <- lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + (1 + trial_cwc | subject), data = d, REML = FALSE, control = lmer_opt)
base_quad <- base_lin
base_cub  <- lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq + trial_cwc_3 + rt_cwc + blink_count_trial + (1 + trial_cwc | subject), data = d, REML = FALSE, control = lmer_opt)
base_quar <- lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq + trial_cwc_3 + trial_cwc_4 + rt_cwc + blink_count_trial + (1 + trial_cwc | subject), data = d, REML = FALSE, control = lmer_opt)

for (nm in c("base_quad", "base_cub", "base_quar")) {
  m0 <- get(nm)
  m1 <- lmer(as.formula(paste("decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +",
                              if (nm %in% c("base_cub","base_quar")) "trial_cwc_3 +" else "",
                              if (nm == "base_quar") "trial_cwc_4 +" else "",
                              "rt_cwc + blink_count_trial + w_time_cwc + unsigned_pe_cwc +",
                              "belief_update_cwc + transition_proximity_cwc + (1 + trial_cwc | subject)")),
             data = d, REML = FALSE, control = lmer_opt)
  lrt <- anova(m0, m1)
  sw <- summary(m1)$coefficients["w_time_cwc", ]
  cat(sprintf("Time control = %-6s: w_time beta=%7.2f, t=%5.2f, p=%6.4f | LRT(adding latents) p=%5.3f\n",
              nm, sw["Estimate"], sw["t value"], sw["Pr(>|t|)"], lrt[2,"Pr(>Chisq)"]))
}

# ══════════════════════════════════════════════════════════════════
# C. WITHIN-SUBJECT PERMUTATION TEST of full-model b_w
# ══════════════════════════════════════════════════════════════════
sep("C. PERMUTATION TEST: null distribution of b_w (within-subject shuffle w_time)")

N_PERM <- 200
orig_w <- d$w_time_cwc  # save original before permutation loop
obs_bw <- fixef(lmer(full_formula, data = d, REML = FALSE, control = lmer_opt))["w_time_cwc"]
null_bw <- numeric(N_PERM)
for (i in 1:N_PERM) {
  d$w_time_cwc <- ave(d$w_time_cwc, d$subject, FUN = function(x) sample(x))
  m <- lmer(full_formula, data = d, REML = FALSE, control = lmer_opt)
  null_bw[i] <- fixef(m)["w_time_cwc"]
}
d$w_time_cwc <- orig_w  # restore
p_perm <- mean(abs(null_bw) >= abs(obs_bw))
cat(sprintf("Observed b_w = %.2f\n", obs_bw))
cat(sprintf("Null: M=%.2f, SD=%.2f, range=[%.2f, %.2f]\n",
            mean(null_bw), sd(null_bw), min(null_bw), max(null_bw)))
cat(sprintf("Permutation p (two-sided) = %.4f (%d perms)\n", p_perm, N_PERM))
cat(sprintf("Null quantiles: 2.5%%=%.2f, 97.5%%=%.2f\n",
            quantile(null_bw, 0.025), quantile(null_bw, 0.975)))

# ══════════════════════════════════════════════════════════════════
# D. SPLIT-HALF RELIABILITY: first 30 vs last 30 trials
# ══════════════════════════════════════════════════════════════════
sep("D. SPLIT-HALF: first vs last 30 trials of block")

# use trial_in_block to split
d$half <- ifelse(d$trial_in_block <= 30, "first", "last")
for (h in c("first", "last")) {
  dh <- d[d$half == h, ]
  m <- lmer(full_formula, data = dh, REML = FALSE, control = lmer_opt)
  sw <- summary(m)$coefficients["w_time_cwc", ]
  cat(sprintf("  %s half (n=%d): w_time beta=%7.2f, t=%5.2f, p=%6.4f\n",
              h, nrow(dh), sw["Estimate"], sw["t value"], sw["Pr(>|t|)"]))
}

# ══════════════════════════════════════════════════════════════════
# E. Does the effect replicate with w_time MEAN (posterior mean) vs point estimate?
#    Already using _mean. Check sensitivity to w_time_cwc definition:
#    use w_time_btw (between) and raw together.
# ══════════════════════════════════════════════════════════════════
sep("E. REFIT excluding subjects with extreme conditional slopes")

extreme <- subj[!is.na(subj$cond) & abs(subj$cond) > 100, "subject"]
cat("Subjects with |conditional slope| > 100:", if(length(extreme)) paste(extreme, collapse=", ") else "none", "\n")
for (s_ex in extreme) {
  d2 <- d[d$subject != s_ex, ]
  m <- lmer(full_formula, data = d2, REML = FALSE, control = lmer_opt)
  sw <- summary(m)$coefficients["w_time_cwc", ]
  cat(sprintf("  drop %s: w_time beta=%7.2f, t=%5.2f, p=%6.4f\n",
              s_ex, sw["Estimate"], sw["t value"], sw["Pr(>|t|)"]))
}

cat("\n=== 99c_wtime_diagnostics.R done ===\n")
