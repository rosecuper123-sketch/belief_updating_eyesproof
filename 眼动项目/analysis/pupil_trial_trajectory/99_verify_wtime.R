#
# 99_verify_wtime.R — Re-verification of all w_time-related results
#
# Goal: independently re-run and robustness-check the two w_time findings:
#   1) w_time_cwc -> decision_pupil_corrected   (04_lmm_latents.R: beta=63.2, p=0.034)
#   2) w_time_cwc -> feedback sub-windows        (08_lmm_feedback_subwindows.R: all p>0.70)
#
# Robustness checks:
#   A. Exact replication (same model formula as 04/08)
#   B. Random effect structure: intercept-only vs random slope
#   C. Jackknife (leave-one-subject-out)
#   D. No-covariate model (bare w_time -> pupil)
#   E. w_time raw (un-centered) -> pupil (between+within combined)
#   F. Cross-subject: per-subject w_time slope on decision pupil
#   G. w_time as factor: low/med/high bins -> decision pupil means
#
# Input:  output/analysis_ready.csv
# Output: terminal report only (no files written)
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)
library(dplyr)

ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
setwd(ROOT)

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "all_windows_valid", "trial_valid",
              "baseline_valid", "decision_valid", "feedback_valid",
              "fb_early_valid", "fb_mid_valid", "fb_late_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)
df_main <- subset(df, analysis_include == TRUE)
cat(sprintf("Data: %d rows, %d subjects\n", nrow(df_main), length(unique(df_main$subject))))

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

sep <- function(t) { cat(sprintf("\n%s\n%s\n", t, paste(rep("=", nchar(t)), collapse = ""))) }

# ══════════════════════════════════════════════════════════════════════
# A. EXACT REPLICATION — Decision window (04_lmm_latents.R M2_full)
# ══════════════════════════════════════════════════════════════════════
sep("A. EXACT REPLICATION: Decision window M2_full (04_lmm_latents.R)")

dec_vars <- c("decision_pupil_corrected", "trial_cwc", "trial_cwc_sq",
              "rt_cwc", "blink_count_trial",
              "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
              "transition_proximity_cwc")
df_dec <- df_main[complete.cases(df_main[, dec_vars]), ]
cat(sprintf("Complete cases: %d rows, %d subjects\n",
            nrow(df_dec), length(unique(df_dec$subject))))

# M1_quad baseline (same as 04)
m_base <- lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
                 rt_cwc + blink_count_trial + (1 + trial_cwc | subject),
               data = df_dec, REML = FALSE, control = lmer_opt)
cat(sprintf("\nM1_quad: AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
            AIC(m_base), r2_nakagawa(m_base)$R2_marginal, r2_nakagawa(m_base)$R2_conditional))

# M2_full (same as 04)
m_full <- lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
                 rt_cwc + blink_count_trial +
                 w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +
                 (1 + trial_cwc | subject),
               data = df_dec, REML = FALSE, control = lmer_opt)
cat(sprintf("M2_full: AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
            AIC(m_full), r2_nakagawa(m_full)$R2_marginal, r2_nakagawa(m_full)$R2_conditional))

lrt <- anova(m_base, m_full)
cat(sprintf("LRT M1 vs M2: chi2=%.2f, df=%.0f, p=%.4f, dR2m=%.4f\n",
            lrt[2,"Chisq"], lrt[2,"Chi Df"], lrt[2,"Pr(>Chisq)"],
            r2_nakagawa(m_full)$R2_marginal - r2_nakagawa(m_base)$R2_marginal))

cat("\nM2_full fixed effects (full table):\n")
s <- summary(m_full)
print(round(s$coefficients, 4))
cat(sprintf("\n*** KEY: w_time_cwc beta=%.2f, t=%.2f, p=%.4f (original: beta=63.2, p=0.034)\n",
            fixef(m_full)["w_time_cwc"], s$coefficients["w_time_cwc","t value"],
            s$coefficients["w_time_cwc","Pr(>|t|)"]))

# ══════════════════════════════════════════════════════════════════════
# B. RANDOM EFFECT STRUCTURE — Decision window
# ══════════════════════════════════════════════════════════════════════
sep("B. RANDOM EFFECT SENSITIVITY — Decision window")

for (re in c("(1 | subject)", "(1 + trial_cwc | subject)")) {
  f <- as.formula(paste("decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +",
                        "rt_cwc + blink_count_trial +",
                        "w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +",
                        re))
  m <- lmer(f, data = df_dec, REML = FALSE, control = lmer_opt)
  s <- summary(m)$coefficients
  cat(sprintf("\nRE = %s\n", re))
  cat(sprintf("  w_time_cwc: beta=%.2f, t=%.2f, p=%.4f | singular=%s\n",
              s["w_time_cwc","Estimate"], s["w_time_cwc","t value"],
              s["w_time_cwc","Pr(>|t|)"], isSingular(m)))
}

# ══════════════════════════════════════════════════════════════════════
# C. JACKKNIFE — Decision window, drop one subject at a time
# ══════════════════════════════════════════════════════════════════════
sep("C. JACKKNIFE — Decision window (drop each subject)")

jk <- data.frame()
for (s_drop in levels(df_dec$subject)) {
  d <- df_dec[df_dec$subject != s_drop, ]
  m <- tryCatch(lmer(decision_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
                       rt_cwc + blink_count_trial +
                       w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +
                       (1 + trial_cwc | subject),
                     data = d, REML = FALSE, control = lmer_opt),
                error = function(e) NULL)
  if (!is.null(m)) {
    s <- summary(m)$coefficients["w_time_cwc", ]
    jk <- rbind(jk, data.frame(drop = s_drop, beta = s["Estimate"], t = s["t value"], p = s["Pr(>|t|)"]))
  }
}
print(jk[, c("drop", "beta", "t", "p")], digits = 3, row.names = FALSE)
cat(sprintf("\nJackknife: beta range [%.1f, %.1f], all-positive=%s, %d/%d p<0.05\n",
            min(jk$beta), max(jk$beta), all(jk$beta > 0),
            sum(jk$p < 0.05), nrow(jk)))

# ══════════════════════════════════════════════════════════════════════
# D. BARE MODEL — w_time alone (no covariates) on decision pupil
# ══════════════════════════════════════════════════════════════════════
sep("D. BARE MODEL — decision pupil ~ w_time_cwc (+ random slope)")

m_bare <- lmer(decision_pupil_corrected ~ 1 + w_time_cwc + (1 + w_time_cwc | subject),
               data = df_dec, REML = FALSE, control = lmer_opt)
sb <- summary(m_bare)$coefficients
cat(sprintf("  w_time_cwc: beta=%.2f, t=%.2f, p=%.4f | singular=%s\n",
            sb["w_time_cwc","Estimate"], sb["w_time_cwc","t value"],
            sb["w_time_cwc","Pr(>|t|)"], isSingular(m_bare)))

m_bare_fix <- lmer(decision_pupil_corrected ~ 1 + w_time_cwc + (1 | subject),
                   data = df_dec, REML = FALSE, control = lmer_opt)
sb2 <- summary(m_bare_fix)$coefficients
cat(sprintf("  (intercept-only RE) w_time_cwc: beta=%.2f, t=%.2f, p=%.4f\n",
            sb2["w_time_cwc","Estimate"], sb2["w_time_cwc","t value"],
            sb2["w_time_cwc","Pr(>|t|)"]))

# Raw w_time (un-centered, between+within pooled)
m_raw <- lmer(decision_pupil_corrected ~ 1 + w_time_mean + (1 | subject),
              data = df_dec, REML = FALSE, control = lmer_opt)
sr <- summary(m_raw)$coefficients
cat(sprintf("  raw w_time_mean: beta=%.2f, t=%.2f, p=%.4f\n",
            sr["w_time_mean","Estimate"], sr["w_time_mean","t value"],
            sr["w_time_mean","Pr(>|t|)"]))

# Between-subject only: subject mean w vs subject mean decision pupil
subj_agg <- aggregate(cbind(decision_pupil_corrected, w_time_mean) ~ subject,
                      data = df_dec, FUN = mean, na.rm = TRUE)
r_btw <- cor(subj_agg$w_time_mean, subj_agg$decision_pupil_corrected)
cat(sprintf("  Between-subject r(mean_w, mean_decision_pupil) = %.3f (n=%d)\n",
            r_btw, nrow(subj_agg)))

# ══════════════════════════════════════════════════════════════════════
# D2. COVARIATE PROGRESSION — how w_time coefficient grows as covariates added
# ══════════════════════════════════════════════════════════════════════
sep("D2. COVARIATE PROGRESSION — decision pupil ~ w_time + covariates (intercept-only RE)")

progress_formulas <- list(
  "w_time only"                 = "decision_pupil_corrected ~ 1 + w_time_cwc + (1 | subject)",
  "+ trial + trial2"            = "decision_pupil_corrected ~ 1 + w_time_cwc + trial_cwc + trial_cwc_sq + (1 | subject)",
  "+ trial2 (intercept+slope)"  = "decision_pupil_corrected ~ 1 + w_time_cwc + trial_cwc + trial_cwc_sq + (1 + trial_cwc | subject)",
  "+ RT + blinks"               = "decision_pupil_corrected ~ 1 + w_time_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + (1 + trial_cwc | subject)",
  "FULL (+ other latents)"      = "decision_pupil_corrected ~ 1 + w_time_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc + (1 + trial_cwc | subject)"
)
for (nm in names(progress_formulas)) {
  m <- lmer(as.formula(progress_formulas[[nm]]), data = df_dec, REML = FALSE, control = lmer_opt)
  sm <- summary(m)$coefficients
  cat(sprintf("  %-28s: w_time beta=%8.2f, t=%6.2f, p=%6.4f\n",
              nm, sm["w_time_cwc","Estimate"], sm["w_time_cwc","t value"],
              sm["w_time_cwc","Pr(>|t|)"]))
}

# ══════════════════════════════════════════════════════════════════════
# E. PER-SUBJECT w_time slope on decision pupil (individual regressions)
# ══════════════════════════════════════════════════════════════════════
sep("E. PER-SUBJECT w_time -> decision pupil slopes")

subj_slopes <- data.frame()
for (s_id in levels(df_dec$subject)) {
  d <- df_dec[df_dec$subject == s_id, ]
  n_valid <- sum(complete.cases(d[, c("decision_pupil_corrected", "w_time_cwc")]))
  if (n_valid < 10) next
  # Skip subjects with zero within-subject variance in w_time (no switching, e.g. S26)
  if (sd(d$w_time_cwc, na.rm = TRUE) < 1e-6) {
    subj_slopes <- rbind(subj_slopes, data.frame(
      subject = s_id, beta = NA, p = NA, n = n_valid,
      note = "no w variance (constant w)"))
    next
  }
  m <- lm(decision_pupil_corrected ~ w_time_cwc, data = d)
  sm <- summary(m)$coefficients
  subj_slopes <- rbind(subj_slopes, data.frame(
    subject = s_id,
    beta = sm["w_time_cwc","Estimate"],
    p = sm["w_time_cwc","Pr(>|t|)"],
    n = n_valid,
    note = ""))
}
cat(sprintf("%d subjects with >=10 valid trials\n", nrow(subj_slopes)))
est <- subj_slopes[!is.na(subj_slopes$beta), ]
cat(sprintf("  slope (estimable, n=%d): M=%.2f, SD=%.2f, range=[%.2f, %.2f]\n",
            nrow(est), mean(est$beta), sd(est$beta), min(est$beta), max(est$beta)))
cat(sprintf("  significant positive (p<0.05): %d/%d\n",
            sum(est$p < 0.05 & est$beta > 0), nrow(est)))
cat(sprintf("  direction positive: %d/%d\n", sum(est$beta > 0), nrow(est)))
subj_print <- subj_slopes
subj_print$p <- round(subj_print$p, 3)
subj_print$beta <- round(subj_print$beta, 2)
print(subj_print, row.names = FALSE)

# ══════════════════════════════════════════════════════════════════════
# F. w_time bins -> decision pupil (descriptive, all subjects pooled)
# ══════════════════════════════════════════════════════════════════════
sep("F. DESCRIPTIVE: decision pupil by w_time bins")

df_dec$w_bin <- cut(df_dec$w_time_mean,
                    breaks = c(-Inf, 0.1, 0.9, Inf),
                    labels = c("w<0.1 (learning)", "0.1-0.9 (transition)", "w>0.9 (consolidated)"))
agg <- aggregate(decision_pupil_corrected ~ w_bin, data = df_dec,
                 FUN = function(x) c(mean = mean(x, na.rm = TRUE),
                                     sd = sd(x, na.rm = TRUE), n = sum(!is.na(x))))
for (i in 1:nrow(agg)) {
  cat(sprintf("  %-22s: M=%.1f, SD=%.1f, n=%d\n",
              as.character(agg$w_bin[i]), agg$decision_pupil_corrected[i][1],
              agg$decision_pupil_corrected[i][2], agg$decision_pupil_corrected[i][3]))
}

# ══════════════════════════════════════════════════════════════════════
# G. FEEDBACK SUB-WINDOWS — exact replication of 08 (w_time rows only)
# ══════════════════════════════════════════════════════════════════════
sep("G. FEEDBACK SUB-WINDOWS — w_time_cwc effect (08_lmm_feedback_subwindows.R)")

FB_DVS <- list(
  fb_early = list(var = "fb_early_prefb_corrected", label = "Early (prefb)"),
  fb_mid   = list(var = "fb_mid_prefb_corrected",   label = "Mid (prefb)"),
  fb_late  = list(var = "fb_late_prefb_corrected",  label = "Late (prefb)")
)
for (nm in names(FB_DVS)) {
  dv <- FB_DVS[[nm]]$var
  vars <- c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
            "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc", "transition_proximity_cwc")
  d <- df_main[complete.cases(df_main[, vars]), ]
  re_str <- "(1 + trial_cwc | subject)"
  m <- tryCatch(lmer(as.formula(paste(dv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                              "w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +", re_str)),
                     data = d, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  if (is.null(m) || isSingular(m)) {
    m <- lmer(as.formula(paste(dv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                        "w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
              data = d, REML = FALSE, control = lmer_opt)
  }
  sm <- summary(m)$coefficients
  cat(sprintf("\n%s (n=%d):\n", FB_DVS[[nm]]$label, nrow(d)))
  for (term in c("w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc")) {
    if (term %in% rownames(sm)) {
      cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
                  term, sm[term,"Estimate"], sm[term,"t value"], sm[term,"Pr(>|t|)"]))
    }
  }
}

# Fixation-corrected versions too (as in 08)
sep("H. FEEDBACK SUB-WINDOWS (fixation-corrected) — w_time effect")
FB_FIX <- list(
  fb_early = list(var = "fb_early_fix_corrected", label = "Early (fix)"),
  fb_mid   = list(var = "fb_mid_fix_corrected",   label = "Mid (fix)"),
  fb_late  = list(var = "fb_late_fix_corrected",  label = "Late (fix)")
)
for (nm in names(FB_FIX)) {
  dv <- FB_FIX[[nm]]$var
  vars <- c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
            "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc", "transition_proximity_cwc")
  d <- df_main[complete.cases(df_main[, vars]), ]
  m <- tryCatch(lmer(as.formula(paste(dv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                              "w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc + (1 + trial_cwc | subject)")),
                     data = d, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  if (is.null(m) || isSingular(m)) {
    m <- lmer(as.formula(paste(dv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                        "w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
              data = d, REML = FALSE, control = lmer_opt)
  }
  sm <- summary(m)$coefficients
  if ("w_time_cwc" %in% rownames(sm)) {
    cat(sprintf("  %s: w_time beta=%.2f, t=%.2f, p=%.4f\n",
                FB_FIX[[nm]]$label, sm["w_time_cwc","Estimate"],
                sm["w_time_cwc","t value"], sm["w_time_cwc","Pr(>|t|)"]))
  }
}

# ══════════════════════════════════════════════════════════════════════
# I. Full 2s feedback window — w_time (04 original)
# ══════════════════════════════════════════════════════════════════════
sep("I. FULL 2s FEEDBACK WINDOW — w_time (04_lmm_latents.R)")

fb_vars <- c("feedback_pupil_corrected", "trial_cwc", "trial_cwc_sq",
             "rt_cwc", "blink_count_trial", "w_time_cwc", "unsigned_pe_cwc",
             "belief_update_cwc", "transition_proximity_cwc")
d_fb <- df_main[complete.cases(df_main[, fb_vars]), ]
m_fb <- lmer(feedback_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +
               w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +
               (1 + trial_cwc | subject),
             data = d_fb, REML = FALSE, control = lmer_opt)
sm_fb <- summary(m_fb)$coefficients
cat(sprintf("  feedback (2s): w_time beta=%.2f, t=%.2f, p=%.4f\n",
            sm_fb["w_time_cwc","Estimate"], sm_fb["w_time_cwc","t value"],
            sm_fb["w_time_cwc","Pr(>|t|)"]))

cat("\n\n=== 99_verify_wtime.R done ===\n")
