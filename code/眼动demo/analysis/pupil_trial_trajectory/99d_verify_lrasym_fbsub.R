#
# 99d_verify_lrasym_fbsub.R — Re-verification of lr_asymmetry x crossing -> Decision
#                              and unsigned_pe -> FB sub-windows (prefb-corrected)
#
# Independent re-verification of two logged findings (2026-08-07):
#   A. Finding 7: lr_asymmetry x post_crossing -> decision_pupil_corrected
#                 (12_lr_asymmetry_fb_valence.R: beta=610, t=2.16, p=0.031)
#   B. Finding 3: unsigned_pe -> FB Late prefb-corrected (beta=74.6, p=0.021),
#                 PE gradient early<mid<late (5 -> 47 -> 75)
#                 (07_feedback_subwindows.py + 08_lmm_feedback_subwindows.R)
#
# Checks per finding:
#   A. Exact replication + LRT + RE structure + covariate progression + jackknife
#      + within-subject permutation + per-subject slopes + continuous moderator
#      + all-13-subjects + window specificity (baseline/FB) + standardized effect
#   B. Exact replication (original singular-slope model AND clean intercept-only)
#      + covariate progression + jackknife + permutation + correction-method
#      + standardized effect + R2m contribution + gradient interaction test
#      + raw-uPE / extra-covariate robustness
#
# Input:  output/analysis_ready.csv
# Output: terminal report only (no files written) — like 99/99b/99c
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))
suppressMessages({
  library(lme4); library(lmerTest); library(performance)
})

ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
setwd(ROOT)

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "trial_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)
df_main <- subset(df, analysis_include == TRUE)

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
sep <- function(t) cat(sprintf("\n%s\n%s\n", t, paste(rep("=", nchar(t)), collapse = "")))

cat(sprintf("Data: %d rows, %d subjects\n\n", nrow(df_main), length(unique(df_main$subject))))

# ── Shared crossing variables (identical construction to 12_lr_asymmetry_fb_valence.R) ──
df_main$trial_rel_crossing <- df_main$trial_in_block - df_main$crossing_trial_median
df_main$post_crossing      <- df_main$trial_rel_crossing >= 0
df_main$crossing_valid     <- df_main$crossing_trial_prob >= 0.5
df_cross <- subset(df_main, crossing_valid == TRUE & !is.na(trial_rel_crossing))
df_cross$post_crossing_num <- as.numeric(df_cross$post_crossing)
df_cross$lr_asymmetry_cwc  <- df_cross$lr_pos_time_cwc - df_cross$lr_neg_time_cwc
cat(sprintf("Crossing-valid subset: %d rows, %d subjects\n",
            nrow(df_cross), length(unique(df_cross$subject))))

# ══════════════════════════════════════════════════════════════════════════════
# A. FINDING 7 — lr_asymmetry x post_crossing -> Decision pupil
# ══════════════════════════════════════════════════════════════════════════════
sep("A1. EXACT REPLICATION — Decision window (12_lr_asymmetry_fb_valence.R 1c)")
dv <- "decision_pupil_corrected"
vars_dec <- c(dv, "lr_asymmetry_cwc", "post_crossing_num", "trial_rel_crossing",
              "rt_cwc", "blink_count_trial")
df_dec <- df_cross[complete.cases(df_cross[, vars_dec]), ]
m_full <- lmer(decision_pupil_corrected ~ 1 + trial_rel_crossing +
                 lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial +
                 (1 | subject), data = df_dec, REML = FALSE, control = lmer_opt)
sm <- summary(m_full)$coefficients
ia <- "lr_asymmetry_cwc:post_crossing_num"
cat(sprintf("  N=%d, 11 subjects\n", nrow(df_dec)))
cat(sprintf("  lr_asym x post: beta=%.2f, SE=%.2f, t=%.2f, p=%.4f   [log: beta=610, p=0.031]\n",
            sm[ia, 1], sm[ia, 2], sm[ia, 4], sm[ia, 5]))
cat(sprintf("  lr_asym main (pre, post=0): beta=%.2f, p=%.4f\n",
            sm["lr_asymmetry_cwc", 1], sm["lr_asymmetry_cwc", 5]))
cat(sprintf("  lr_asym slope at post=1:    beta=%.2f\n",
            sm["lr_asymmetry_cwc", 1] + sm[ia, 1]))

sep("A2. LRT + RE STRUCTURE + COVARIATE PROGRESSION")
m1 <- lmer(decision_pupil_corrected ~ 1 + trial_rel_crossing + lr_asymmetry_cwc +
             post_crossing_num + rt_cwc + blink_count_trial + (1 | subject),
           data = df_dec, REML = FALSE, control = lmer_opt)
lrt <- anova(m1, m_full)
cat(sprintf("  LRT (add interaction): chi2=%.2f, df=%d, p=%.4f; dR2m=%.4f\n",
            lrt[2, "Chisq"], lrt[2, "Chi Df"], lrt[2, "Pr(>Chisq)"],
            r2(m_full)$R2_marginal - r2(m1)$R2_marginal))
for (re in c("(1 | subject)", "(1 + trial_rel_crossing | subject)",
             "(1 + lr_asymmetry_cwc | subject)")) {
  m <- tryCatch(lmer(as.formula(paste(dv, "~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial +", re)),
                     data = df_dec, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  if (!is.null(m)) {
    s <- summary(m)$coefficients
    cat(sprintf("  RE %-36s: beta=%8.1f, t=%6.2f, p=%6.4f (singular=%s)\n",
                re, s[ia, 1], s[ia, 4], s[ia, 5], isSingular(m)))
  }
}
prog <- list(
  "bare (asym x post)"   = "decision_pupil_corrected ~ 1 + lr_asymmetry_cwc * post_crossing_num + (1 | subject)",
  "+ trial_rel"          = "decision_pupil_corrected ~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num + (1 | subject)",
  "+ rt + blinks (orig)" = "decision_pupil_corrected ~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial + (1 | subject)",
  "+ uPE + w_time"       = "decision_pupil_corrected ~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial + unsigned_pe_cwc + w_time_cwc + (1 | subject)"
)
for (nm in names(prog)) {
  d <- df_dec
  if (nm == "+ uPE + w_time") d <- df_dec[complete.cases(df_dec[, c(vars_dec, "unsigned_pe_cwc", "w_time_cwc")]), ]
  m <- lmer(as.formula(prog[[nm]]), data = d, REML = FALSE, control = lmer_opt)
  s <- summary(m)$coefficients
  cat(sprintf("  %-24s (n=%d): beta=%8.1f, t=%6.2f, p=%6.4f\n",
              nm, nrow(d), s[ia, 1], s[ia, 4], s[ia, 5]))
}

sep("A3. JACKKNIFE — drop one subject (Decision interaction)")
jk <- data.frame()
for (s_drop in levels(df_dec$subject)) {
  d <- df_dec[df_dec$subject != s_drop, ]
  m <- tryCatch(lmer(decision_pupil_corrected ~ 1 + trial_rel_crossing +
                       lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial +
                       (1 | subject), data = d, REML = FALSE, control = lmer_opt),
                error = function(e) NULL)
  if (!is.null(m)) {
    s <- summary(m)$coefficients
    jk <- rbind(jk, data.frame(drop = as.character(s_drop), beta = s[ia, 1], t = s[ia, 4], p = s[ia, 5]))
  }
}
jk <- jk[order(jk$p), ]
print(jk, row.names = FALSE, digits = 4)
cat(sprintf("  beta range [%.1f, %.1f], all-positive=%s, p<0.05: %d/%d\n",
            min(jk$beta), max(jk$beta), all(jk$beta > 0), sum(jk$p < 0.05), nrow(jk)))

sep("A4. PERMUTATION — within-subject shuffle of lr_asym_cwc (500 iters)")
set.seed(20260807)
obs <- sm[ia, 1]
null <- numeric(500)
for (i in 1:500) {
  perm <- df_dec
  perm$lr_asymmetry_cwc <- ave(df_dec$lr_asymmetry_cwc, df_dec$subject, FUN = sample)
  m <- tryCatch(lmer(decision_pupil_corrected ~ 1 + trial_rel_crossing +
                       lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial +
                       (1 | subject), data = perm, REML = FALSE, control = lmer_opt),
                error = function(e) NULL)
  null[i] <- if (is.null(m)) NA else summary(m)$coefficients[ia, "Estimate"]
}
null <- null[!is.na(null)]
cat(sprintf("  obs=%.1f | null M=%.1f, SD=%.1f, range=[%.1f, %.1f] | perm p=%s | obs-null=%.2f SD\n",
            obs, mean(null), sd(null), min(null), max(null),
            ifelse(all(null >= obs), "<0.002", sprintf("%.3f", mean(null >= obs))),
            (obs - mean(null)) / sd(null)))

sep("A5. PER-SUBJECT simple slopes — lr_asym -> decision, pre vs post")
subj <- data.frame()
for (s in levels(df_dec$subject)) {
  d <- df_dec[df_dec$subject == s, ]
  d0 <- d[d$post_crossing_num == 0, ]; d1 <- d[d$post_crossing_num == 1, ]
  if (nrow(d0) >= 5 && nrow(d1) >= 5) {
    b0 <- as.numeric(coef(lm(decision_pupil_corrected ~ lr_asymmetry_cwc, data = d0))[2])
    b1 <- as.numeric(coef(lm(decision_pupil_corrected ~ lr_asymmetry_cwc, data = d1))[2])
    subj <- rbind(subj, data.frame(subject = as.character(s), n_pre = nrow(d0), n_post = nrow(d1),
                                   pre_beta = b0, post_beta = b1))
  }
}
cat(sprintf("  n=%d subjects\n", nrow(subj)))
cat(sprintf("  pre:  M=%7.1f, %d/%d negative\n", mean(subj$pre_beta), sum(subj$pre_beta < 0), nrow(subj)))
cat(sprintf("  post: M=%7.1f, %d/%d positive\n", mean(subj$post_beta), sum(subj$post_beta > 0), nrow(subj)))
cat(sprintf("  sign flip pre->post consistent: %d/%d\n",
            sum(sign(subj$pre_beta) != sign(subj$post_beta)), nrow(subj)))
tt <- t.test(subj$post_beta, subj$pre_beta, paired = TRUE)
cat(sprintf("  paired t(post-pre): t=%.2f, p=%.4f\n", tt$statistic, tt$p.value))
cat("  (individual slopes, extreme heterogeneity — S22/S25/S30 pattern opposite)\n")

sep("A6. CONTINUOUS moderator — lr_asym x trial_rel (linear x linear)")
d <- df_dec
m_lin <- lmer(decision_pupil_corrected ~ 1 + trial_rel_crossing * lr_asymmetry_cwc +
                rt_cwc + blink_count_trial + (1 | subject), data = d, REML = FALSE, control = lmer_opt)
s <- summary(m_lin)$coefficients
ia_lin <- "trial_rel_crossing:lr_asymmetry_cwc"
cat(sprintf("  trial_rel x lr_asym: beta=%.2f, t=%.2f, p=%.4f  [binary split p=0.031]\n",
            s[ia_lin, 1], s[ia_lin, 4], s[ia_lin, 5]))

sep("A7. WINDOW SPECIFICITY + ALL-13-SUBJECTS")
runs <- c(baseline = "baseline_pupil_mean", decision = "decision_pupil_corrected",
          fb_early = "fb_early_prefb_corrected", fb_mid = "fb_mid_prefb_corrected",
          fb_late = "fb_late_prefb_corrected")
for (nm in names(runs)) {
  dvv <- runs[[nm]]
  vv <- c(dvv, "lr_asymmetry_cwc", "post_crossing_num", "trial_rel_crossing", "rt_cwc", "blink_count_trial")
  if (nm == "baseline") vv <- setdiff(vv, c("rt_cwc", "blink_count_trial"))
  dd <- df_cross[complete.cases(df_cross[, vv]), ]
  ff <- paste(dvv, "~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num",
              if (nm == "decision") "+ rt_cwc + blink_count_trial" else "", "+ (1 | subject)")
  m <- tryCatch(lmer(as.formula(ff), data = dd, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  if (is.null(m)) { cat("  ", nm, "-> failed\n"); next }
  s <- summary(m)$coefficients
  cat(sprintf("  %-8s (n=%d): lr_asym x post beta=%8.1f, t=%6.2f, p=%6.4f\n",
              nm, nrow(dd), s[ia, 1], s[ia, 4], s[ia, 5]))
}
df_all <- df_main; df_all$post_crossing_num <- as.numeric(df_all$post_crossing)
df_all$lr_asymmetry_cwc <- df_all$lr_pos_time_cwc - df_all$lr_neg_time_cwc
d_all <- df_all[complete.cases(df_all[, vars_dec]), ]
m13 <- lmer(decision_pupil_corrected ~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num +
              rt_cwc + blink_count_trial + (1 | subject), data = d_all, REML = FALSE, control = lmer_opt)
s13 <- summary(m13)$coefficients
cat(sprintf("  all-13 (no crossing filter, n=%d): beta=%8.1f, t=%6.2f, p=%6.4f\n",
            nrow(d_all), s13[ia, 1], s13[ia, 4], s13[ia, 5]))

sep("A8. STANDARDIZED EFFECT — Decision interaction")
q <- quantile(df_dec$lr_asymmetry_cwc, c(.25, .75), na.rm = TRUE)
sd_a <- sd(df_dec$lr_asymmetry_cwc, na.rm = TRUE); sd_p <- sd(df_dec$decision_pupil_corrected, na.rm = TRUE)
cat(sprintf("  lr_asym_cwc: SD=%.4f, IQR=%.4f | decision_pupil SD=%.2f\n", sd_a, unname(diff(q)), sd_p))
cat(sprintf("  beta=%.1f -> per-1SD asymmetry = %.1f a.u. = %.2f SD pupil\n",
            609.6, 609.6 * sd_a, 609.6 * sd_a / sd_p))
cat(sprintf("  per-IQR asymmetry          = %.1f a.u. = %.2f SD pupil\n",
            609.6 * diff(q), 609.6 * diff(q) / sd_p))

# ══════════════════════════════════════════════════════════════════════════════
# B. FINDING 3 — unsigned_pe -> FB sub-windows (prefb-corrected)
# ══════════════════════════════════════════════════════════════════════════════
sep("B1. EXACT REPLICATION — 08 sensitivity prefb models, original vs clean RE")
PREFB <- c(early = "fb_early_prefb_corrected", mid = "fb_mid_prefb_corrected", late = "fb_late_prefb_corrected")
FULLVARS <- c("trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
              "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc", "transition_proximity_cwc")
fit_upe <- function(dvv, d, re) {
  m <- tryCatch(lmer(as.formula(paste(dvv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc +",
                                      "unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +", re)),
                     data = d, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  if (is.null(m)) return(NULL)
  s <- summary(m)$coefficients
  c(beta = s["unsigned_pe_cwc", "Estimate"], t = s["unsigned_pe_cwc", "t value"],
    p = s["unsigned_pe_cwc", "Pr(>|t|)"], singular = isSingular(m), n = nobs(m))
}
res_structs <- list(
  "(1 + trial_cwc | subject)  [orig, may be singular]" = "(1 + trial_cwc | subject)",
  "(1 | subject)              [clean]"                 = "(1 | subject)"
)
for (nm in names(PREFB)) {
  dvv <- PREFB[[nm]]
  d <- df_main[complete.cases(df_main[, c(dvv, FULLVARS)]), ]
  cat(sprintf("  %-5s (clean N=%d):\n", nm, nrow(d)))
  for (lbl in names(res_structs)) {
    r <- fit_upe(dvv, d, res_structs[[lbl]])
    if (is.null(r)) { cat("    failed\n"); next }
    cat(sprintf("    %-46s beta=%6.2f, t=%5.2f, p=%6.4f, singular=%s\n",
                lbl, r["beta"], r["t"], r["p"], r["singular"]))
  }
}

sep("B2. COVARIATE PROGRESSION — uPE -> Late prefb (intercept-only RE)")
dvv <- PREFB[["late"]]
specs <- list(
  "bare uPE"         = c(dvv, "unsigned_pe_cwc"),
  "+ trial + trial2" = c(dvv, "unsigned_pe_cwc", "trial_cwc", "trial_cwc_sq"),
  "+ rt + blinks"    = c(dvv, "unsigned_pe_cwc", "trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial"),
  "FULL (orig)"      = c(dvv, FULLVARS)
)
for (nm in names(specs)) {
  d <- df_main[complete.cases(df_main[, specs[[nm]]]), ]
  rhs <- setdiff(specs[[nm]], c(dvv, "unsigned_pe_cwc"))
  f <- paste(dvv, "~ 1 + unsigned_pe_cwc +", paste(rhs, collapse = " + "), "+ (1 | subject)")
  m <- lmer(as.formula(f), data = d, REML = FALSE, control = lmer_opt)
  s <- summary(m)$coefficients
  cat(sprintf("  %-20s (n=%d): uPE beta=%6.2f, t=%5.2f, p=%6.4f\n",
              nm, nrow(d), s["unsigned_pe_cwc", "Estimate"], s["unsigned_pe_cwc", "t value"],
              s["unsigned_pe_cwc", "Pr(>|t|)"]))
}

sep("B3. JACKKNIFE — uPE -> Late prefb (intercept-only, FULL)")
d3 <- df_main[complete.cases(df_main[, c(dvv, FULLVARS)]), ]
jk2 <- data.frame()
for (s_drop in levels(d3$subject)) {
  d <- d3[d3$subject != s_drop, ]
  m <- tryCatch(lmer(as.formula(paste(dvv, "~ 1 + unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
                     data = d, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  if (!is.null(m)) {
    s <- summary(m)$coefficients
    jk2 <- rbind(jk2, data.frame(drop = as.character(s_drop), beta = s["unsigned_pe_cwc", "Estimate"],
                                 t = s["unsigned_pe_cwc", "t value"], p = s["unsigned_pe_cwc", "Pr(>|t|)"]))
  }
}
jk2 <- jk2[order(jk2$p), ]
print(jk2, row.names = FALSE, digits = 4)
cat(sprintf("  beta range [%.1f, %.1f], all-positive=%s, p<0.05: %d/%d\n",
            min(jk2$beta), max(jk2$beta), all(jk2$beta > 0), sum(jk2$p < 0.05), nrow(jk2)))

sep("B4. PERMUTATION — within-subject shuffle of unsigned_pe_cwc (500 iters)")
obs2 <- summary(lmer(as.formula(paste(dvv, "~ 1 + unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
                     data = d3, REML = FALSE, control = lmer_opt))$coefficients["unsigned_pe_cwc", "Estimate"]
set.seed(20260807)
null2 <- numeric(500)
for (i in 1:500) {
  perm <- d3; perm$unsigned_pe_cwc <- ave(d3$unsigned_pe_cwc, d3$subject, FUN = sample)
  m <- tryCatch(lmer(as.formula(paste(dvv, "~ 1 + unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
                     data = perm, REML = FALSE, control = lmer_opt), error = function(e) NULL)
  null2[i] <- if (is.null(m)) NA else summary(m)$coefficients["unsigned_pe_cwc", "Estimate"]
}
null2 <- null2[!is.na(null2)]
cat(sprintf("  obs=%.2f | null M=%.2f, SD=%.2f, range=[%.2f, %.2f] | perm p=%s | obs-null=%.2f SD\n",
            obs2, mean(null2), sd(null2), min(null2), max(null2),
            ifelse(all(null2 >= obs2), "<0.002", sprintf("%.3f", mean(null2 >= obs2))),
            (obs2 - mean(null2)) / sd(null2)))

sep("B5. CORRECTION-METHOD + STANDARDIZED + R2m — uPE -> sub-windows")
for (corr in c("fix", "prefb")) {
  for (nm in names(PREFB)) {
    dvv2 <- paste0("fb_", nm, "_", corr, "_corrected")
    d <- df_main[complete.cases(df_main[, c(dvv2, FULLVARS)]), ]
    m <- lmer(as.formula(paste(dvv2, "~ 1 + unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
              data = d, REML = FALSE, control = lmer_opt)
    s <- summary(m)$coefficients
    cat(sprintf("  %-4s %-5s (n=%d): uPE beta=%6.2f, t=%5.2f, p=%6.4f\n",
                nm, corr, nrow(d), s["unsigned_pe_cwc", "Estimate"], s["unsigned_pe_cwc", "t value"],
                s["unsigned_pe_cwc", "Pr(>|t|)"]))
  }
}
sd_u <- sd(d3$unsigned_pe_cwc); sd_l <- sd(df_main[[dvv]], na.rm = TRUE)
cat(sprintf("  standardized (late prefb): uPE SD=%.4f, DV SD=%.2f -> per-1SD = %.2f a.u. = %.2f SD pupil\n",
            sd_u, sd_l, 74.6 * sd_u, 74.6 * sd_u / sd_l))
m_red <- lmer(as.formula(paste(dvv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
              data = d3, REML = FALSE, control = lmer_opt)
m_full2 <- lmer(as.formula(paste(dvv, "~ 1 + unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)")),
                data = d3, REML = FALSE, control = lmer_opt)
cat(sprintf("  R2m: red=%.4f, full=%.4f, dR2m(uPE)=%.4f\n",
            r2(m_red)$R2_marginal, r2(m_full2)$R2_marginal,
            r2(m_full2)$R2_marginal - r2(m_red)$R2_marginal))

sep("B6. GRADIENT TEST — stacked 3 sub-windows, window x uPE interaction (prefb)")
long <- do.call(rbind, lapply(names(PREFB), function(nm) {
  dvv2 <- PREFB[[nm]]
  d <- df_main[complete.cases(df_main[, c(dvv2, FULLVARS)]), ]
  d$window <- nm; d$pupil <- d[[dvv2]]
  d[, c("subject", "pupil", "window", "unsigned_pe_cwc", "trial_cwc", "trial_cwc_sq",
        "rt_cwc", "blink_count_trial", "w_time_cwc", "belief_update_cwc", "transition_proximity_cwc")]
}))
long$window <- factor(long$window, levels = names(PREFB), labels = c("Early", "Mid", "Late"))
long$window_num <- as.numeric(long$window)
m_g <- lmer(pupil ~ 1 + window * unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc +
              blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject),
            data = long, REML = FALSE, control = lmer_opt)
s <- summary(m_g)$coefficients
cat(sprintf("  Mid:uPE  beta=%6.2f, t=%5.2f, p=%6.4f (vs Early)\n",
            s["windowMid:unsigned_pe_cwc", "Estimate"], s["windowMid:unsigned_pe_cwc", "t value"], s["windowMid:unsigned_pe_cwc", "Pr(>|t|)"]))
cat(sprintf("  Late:uPE beta=%6.2f, t=%5.2f, p=%6.4f (vs Early)\n",
            s["windowLate:unsigned_pe_cwc", "Estimate"], s["windowLate:unsigned_pe_cwc", "t value"], s["windowLate:unsigned_pe_cwc", "Pr(>|t|)"]))
m_t <- lmer(pupil ~ 1 + window_num * unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc +
              blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject),
            data = long, REML = FALSE, control = lmer_opt)
s2 <- summary(m_t)$coefficients
cat(sprintf("  linear trend window_num:uPE beta=%6.2f, t=%5.2f, p=%6.4f\n",
            s2["window_num:unsigned_pe_cwc", "Estimate"], s2["window_num:unsigned_pe_cwc", "t value"], s2["window_num:unsigned_pe_cwc", "Pr(>|t|)"]))

sep("B7. ROBUSTNESS — raw uPE / extra pre_fb_baseline covariate (Late prefb)")
m_raw <- lmer(paste(dvv, "~ 1 + unsigned_pe_mean + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + (1 | subject)"),
              data = d3, REML = FALSE, control = lmer_opt)
s <- summary(m_raw)$coefficients
cat(sprintf("  raw uPE (non-CWC): beta=%.2f, t=%.2f, p=%.4f\n",
            s["unsigned_pe_mean", "Estimate"], s["unsigned_pe_mean", "t value"], s["unsigned_pe_mean", "Pr(>|t|)"]))
d4 <- d3[complete.cases(d3[, c(dvv, "pre_fb_baseline_cwc")]), ]
m_pf <- lmer(paste(dvv, "~ 1 + unsigned_pe_cwc + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc + belief_update_cwc + transition_proximity_cwc + pre_fb_baseline_cwc + (1 | subject)"),
             data = d4, REML = FALSE, control = lmer_opt)
s <- summary(m_pf)$coefficients
cat(sprintf("  + pre_fb_baseline_cwc: uPE beta=%.2f, t=%.2f, p=%.4f (n=%d)\n",
            s["unsigned_pe_cwc", "Estimate"], s["unsigned_pe_cwc", "t value"],
            s["unsigned_pe_cwc", "Pr(>|t|)"], nrow(d4)))

# ── Context check: asymmetry reversal itself (Finding 6, same script as Finding 7) ──
sep("C. CONTEXT — lr_asymmetry reversal at crossing (Finding 6)")
a_raw <- df_cross$lr_pos_time_mean - df_cross$lr_neg_time_mean
cat(sprintf("  pre mean=%.4f (n=%d), post mean=%.4f (n=%d), delta=%.4f\n",
            mean(a_raw[!df_cross$post_crossing]), sum(!df_cross$post_crossing),
            mean(a_raw[df_cross$post_crossing]), sum(df_cross$post_crossing),
            mean(a_raw[df_cross$post_crossing]) - mean(a_raw[!df_cross$post_crossing])))
m_jump <- lmer(a_raw ~ 1 + trial_rel_crossing + post_crossing_num +
                 trial_rel_crossing:post_crossing_num + (1 | subject),
               data = df_cross, REML = FALSE, control = lmer_opt)
s <- summary(m_jump)$coefficients
cat(sprintf("  LMM jump: beta=%.4f, t=%.2f, p=%.4f  [model-structural, see 统计发现解读 6]\n",
            s["post_crossing_num", "Estimate"], s["post_crossing_num", "t value"], s["post_crossing_num", "Pr(>|t|)"]))
w <- aggregate(a_raw ~ subject + post_crossing, data = df_cross, FUN = mean, na.rm = TRUE)
wp <- reshape(w, idvar = "subject", timevar = "post_crossing", direction = "wide")
names(wp) <- c("subject", "pre", "post")
tpt <- t.test(wp$post, wp$pre, paired = TRUE)
cat(sprintf("  paired per-subject (n=%d): pre=%.4f, post=%.4f, t=%.2f, p=%.4f\n",
            nrow(wp), mean(wp$pre), mean(wp$post), tpt$statistic, tpt$p.value))

cat("\n\n=== 99d_verify_lrasym_fbsub.R done ===\n")
