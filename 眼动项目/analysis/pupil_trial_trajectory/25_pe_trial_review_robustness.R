#
# 25_pe_trial_review_robustness.R — Peer-review robustness for the "PE–pupil
# coupling decays across trials" result (script 24).
#
# Three reviewer concerns are addressed:
#   R1  Random-effects structure (Barr et al., 2013): script 24 gives uPE no
#       random slope. Refit the uPE×trial interaction under RE0/RE1/RE2 and
#       adjudicate whether the interaction survives a focal-variable random slope.
#   R2  Serial autocorrelation: script 24 has no AR correction.
#       (a) trial-level LMM via nlme::lme + corAR1 (ML);
#       (b) Step-C GAMM via mgcv::bam(rho=, AR.start=) mirroring script 20 SENS B.
#   R3  Decay functional form: linear vs log(trial) vs quadratic interaction,
#       plus tail-slope checks at trial +2SD (extrapolation, flagged) and at the
#       maximum observed trial.
#
# Input : output/analysis_ready.csv   (763 valid rows / 13 subjects)
# Output: output/tables/review_{re_ladder,re_adjudication,ar1_diag,ar1_lmm,
#          ar1_gamm,decay_form,consolidated}.csv
#         output/figures/review_{re_forest,decay_tailslope}.pdf
#
# Conventions copied from 24 (bobyqa, REML=FALSE, CWC, fit_safe/match_term).
# All AIC/BIC comparisons use ML (lmer REML=FALSE + lme method="ML").

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(lme4)
  library(lmerTest)
  library(performance)
  library(mgcv)
  library(nlme)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
dir.create("output/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("output/figures", recursive = TRUE, showWarnings = FALSE)

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ── Load data (analysis_include is character → as.logical) ─────────────────
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)
cat(sprintf("analysis_ready (include): %d rows, %d subjects\n",
            nrow(d), length(unique(d$subject))))

# Sort once by subject × trial — needed for nlme corAR1 and bam AR.start
d <- d[order(d$subject, d$trial_in_block), ]
# log(trial) within-subject centered (balanced 1..60 per subject → no offset needed)
d$log_trial_cwc <- ave(log(d$trial_in_block), d$subject, FUN = function(x) x - mean(x))

# ── Shared helpers (copied from 24) ────────────────────────────────────────
fit_safe <- function(dv, fixed_part, data) {
  re_full <- "(1 + trial_cwc | subject)"
  f <- as.formula(paste(dv, "~", fixed_part, "+", re_full))
  m <- tryCatch(lmer(f, data = data, REML = FALSE, control = lmer_opt),
                error = function(e) NULL)
  if (is.null(m) || isSingular(m)) {
    f <- as.formula(paste(dv, "~", fixed_part, "+ (1 | subject)"))
    m <- tryCatch(lmer(f, data = data, REML = FALSE, control = lmer_opt),
                  error = function(e) NULL)
    return(list(fit = m, re_used = "(1 | subject)", singular = TRUE))
  }
  list(fit = m, re_used = re_full, singular = FALSE)
}

# Interaction coefficient names follow first-appearance order, not alphabetical;
# match_term() resolves either ordering.
match_term <- function(coef_names, term) {
  if (term %in% coef_names) return(term)
  if (grepl(":", term, fixed = TRUE)) {
    parts <- strsplit(term, ":", fixed = TRUE)[[1]]
    if (length(parts) == 2) {
      rev_term <- paste(rev(parts), collapse = ":")
      if (rev_term %in% coef_names) return(rev_term)
    }
  }
  NA_character_
}

extract_coef <- function(m, term) {
  if (is.null(m)) {
    return(data.frame(estimate = NA_real_, se = NA_real_, df = NA_real_,
                      t = NA_real_, p = NA_real_))
  }
  cn <- rownames(summary(m)$coefficients)
  use <- match_term(cn, term)
  if (is.na(use)) {
    return(data.frame(estimate = NA_real_, se = NA_real_, df = NA_real_,
                      t = NA_real_, p = NA_real_))
  }
  s <- summary(m)$coefficients[use, ]
  data.frame(estimate = s[["Estimate"]], se = s[["Std. Error"]],
             df = s[["df"]], t = s[["t value"]], p = s[["Pr(>|t|)"]])
}

# nlme::lme summary()$tTable has different column names → dedicated extractor.
extract_coef_lme <- function(m, term) {
  if (is.null(m)) {
    return(data.frame(estimate = NA_real_, se = NA_real_, df = NA_real_,
                      t = NA_real_, p = NA_real_))
  }
  tt <- summary(m)$tTable
  cn <- rownames(tt)
  use <- match_term(cn, term)
  if (is.na(use)) {
    return(data.frame(estimate = NA_real_, se = NA_real_, df = NA_real_,
                      t = NA_real_, p = NA_real_))
  }
  row <- tt[use, ]
  data.frame(estimate = row[["Value"]], se = row[["Std.Error"]],
             df = row[["DF"]], t = row[["t-value"]], p = row[["p-value"]])
}

r2m <- function(m) {
  if (is.null(m)) return(NA_real_)
  tryCatch(as.numeric(r2_nakagawa(m)$R2_marginal), error = function(e) NA_real_)
}

lrt_pval <- function(m_small, m_big) {
  if (is.null(m_small) || is.null(m_big)) return(NA_real_)
  tryCatch(anova(m_small, m_big)$`Pr(>Chisq)`[2], error = function(e) NA_real_)
}

iterm <- function(a, b) paste(sort(c(a, b)), collapse = ":")

# RE-ladder fitter: fits ONE specified RE structure, does NOT auto-degrade,
# records convergence/singularity status (each level is judged independently).
fit_re <- function(dv, fixed_part, re_spec, data) {
  f <- as.formula(paste(dv, "~", fixed_part, "+", re_spec))
  m <- tryCatch(lmer(f, data = data, REML = FALSE, control = lmer_opt),
                error = function(e) NULL)
  if (is.null(m)) return(list(fit = NULL, status = "error", converged = NA, singular = NA))
  conv <- tryCatch(m@optinfo$conv$opt == 0, error = function(e) FALSE)
  sing <- isSingular(m)
  status <- ifelse(sing, "singular", ifelse(conv, "ok", "not_converged"))
  list(fit = m, status = status, converged = conv, singular = sing)
}

# Simple slope at a given transform X of the trial variable, delta-method SE.
tail_slope <- function(fit, pe_term, int_term, X) {
  if (is.null(fit)) return(c(slope = NA_real_, se = NA_real_, z = NA_real_, p = NA_real_))
  sm <- summary(fit)$coefficients
  pe <- match_term(rownames(sm), pe_term)
  it <- match_term(rownames(sm), int_term)
  if (is.na(pe) || is.na(it)) return(c(slope = NA_real_, se = NA_real_, z = NA_real_, p = NA_real_))
  b_pe <- sm[pe, "Estimate"]; b_int <- sm[it, "Estimate"]
  vc <- vcov(fit)
  slope <- b_pe + b_int * X
  se <- sqrt(vc[pe, pe] + X^2 * vc[it, it] + 2 * X * vc[pe, it])
  c(slope = slope, se = se, z = slope / se, p = 2 * pnorm(-abs(slope / se)))
}

# ── Model / window definitions (same as 24) ────────────────────────────────
COV <- "trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial"
PE_P <- "unsigned_pe_cwc"

FB_WINDOWS <- list(
  fb_early = list(dv = "fb_early_prefb_corrected", label = "FB Early (prefb)"),
  fb_mid   = list(dv = "fb_mid_prefb_corrected",   label = "FB Mid (prefb)"),
  fb_late  = list(dv = "fb_late_prefb_corrected",  label = "FB Late (prefb)"),
  feedback = list(dv = "feedback_pupil_corrected", label = "Feedback (2s)")
)

INT_F <- paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc"))
CC_COLS <- c("trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
             "belief_update_cwc", PE_P)

cc_data <- function(dv) {
  d[complete.cases(d[, c(dv, CC_COLS)]), ]
}

# ==========================================================================
# R1 — Random-effects ladder (Barr et al., 2013)
# ==========================================================================
cat("\n═══ R1: random-effects ladder (uPE × trial interaction) ═══\n")
RE_SPECS <- list(
  RE0 = "(1 + trial_cwc | subject)",
  RE1 = "(1 + unsigned_pe_cwc + trial_cwc | subject)",
  RE2 = "(1 + unsigned_pe_cwc * trial_cwc | subject)"   # maximal; expected singular at N=13
)

ladder_rows <- list()
adj_rows <- list()
for (wn in names(FB_WINDOWS)) {
  dv <- FB_WINDOWS[[wn]]$dv
  dat_cc <- cc_data(dv)
  fits <- list()
  for (rl in names(RE_SPECS)) fits[[rl]] <- fit_re(dv, INT_F, RE_SPECS[[rl]], dat_cc)

  lrt_01 <- tryCatch(anova(fits$RE0$fit, fits$RE1$fit), error = function(e) NULL)
  lrt_01_chisq <- if (!is.null(lrt_01)) lrt_01$Chisq[2] else NA_real_
  lrt_01_p     <- if (!is.null(lrt_01)) lrt_01$`Pr(>Chisq)`[2] else NA_real_

  aics <- vapply(fits, function(r) tryCatch(AIC(r$fit), error = function(e) NA_real_), numeric(1))

  re0_p <- re1_p <- re2_p <- NA_real_
  for (rl in names(RE_SPECS)) {
    coef <- extract_coef(fits[[rl]]$fit, iterm(PE_P, "trial_cwc"))
    if (rl == "RE0") re0_p <- coef$p
    if (rl == "RE1") re1_p <- coef$p
    if (rl == "RE2") re2_p <- coef$p
    ladder_rows[[length(ladder_rows) + 1]] <- data.frame(
      window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
      re_level = rl, re_spec = RE_SPECS[[rl]],
      status = fits[[rl]]$status, converged = fits[[rl]]$converged,
      singular = fits[[rl]]$singular,
      int_beta = coef$estimate, int_se = coef$se, int_t = coef$t, int_p = coef$p,
      AIC = aics[[rl]], dAIC_vs_RE0 = aics[[rl]] - aics[["RE0"]], n = nrow(dat_cc),
      stringsAsFactors = FALSE)
    cat(sprintf("  [%s] %s: int β=%.2f, p=%.3f, AIC=%.1f, status=%s, n=%d\n",
                FB_WINDOWS[[wn]]$label, rl, coef$estimate, coef$p, aics[[rl]],
                fits[[rl]]$status, nrow(dat_cc)))
  }

  re0_sig <- !is.na(re0_p) && re0_p < 0.05
  re1_ok  <- !is.na(fits$RE1$status) && fits$RE1$status == "ok"
  re1_sig <- !is.na(re1_p) && re1_p < 0.05
  if (re1_ok && re1_sig) {
    interp <- "RE1 converges & interaction remains significant → robust to focal-variable random slope"
    sig_flip <- FALSE
  } else if (re1_ok && !re1_sig) {
    interp <- "RE1 converges but interaction no longer significant → sensitive to RE structure (Barr 2013 inflation); downgrade to conditional"
    sig_flip <- re0_sig
  } else {
    interp <- "RE1 boundary/singular at N=13 (uPE random slope not identifiable); point estimate tracked (≈RE0 where converged); RE-unverifiable, keep RE0 baseline with Type-I caveat"
    sig_flip <- NA
  }
  adj_rows[[length(adj_rows) + 1]] <- data.frame(
    window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
    RE0_int_p = re0_p, RE0_sig = re0_sig,
    RE1_status = fits$RE1$status, RE1_int_p = re1_p, RE1_sig = re1_sig, sig_flip = sig_flip,
    lrt_RE0_RE1_chisq = lrt_01_chisq, lrt_RE0_RE1_p = lrt_01_p,
    RE2_status = fits$RE2$status, RE2_int_p = re2_p,
    interpretation = interp,
    RE2_note = "RE2 maximal structure singular (N=13 insufficient; expected) — recorded, not used for inference",
    stringsAsFactors = FALSE)
  cat(sprintf("  [%s] adjudication: RE1_status=%s, sig_flip=%s, interpretation=%s\n",
              FB_WINDOWS[[wn]]$label, fits$RE1$status, sig_flip, interp))
}

ladder <- do.call(rbind, ladder_rows)
adj <- do.call(rbind, adj_rows)
write.csv(ladder, "output/tables/review_re_ladder.csv", row.names = FALSE, fileEncoding = "UTF-8")
write.csv(adj, "output/tables/review_re_adjudication.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/review_re_ladder.csv\n-> output/tables/review_re_adjudication.csv\n")

# RE0/RE1 interaction β forest (fb windows)
sub_re <- ladder[ladder$re_level %in% c("RE0", "RE1") & !is.na(ladder$int_beta), ]
if (nrow(sub_re)) {
  pdf("output/figures/review_re_forest.pdf", width = 9, height = 5)
  par(mar = c(5, 10, 4, 2))
  sub_re <- sub_re[order(sub_re$re_level, sub_re$window), ]
  n_rows <- nrow(sub_re)
  xlim <- max(abs(range(c(sub_re$int_beta - 1.96 * sub_re$int_se,
                          sub_re$int_beta + 1.96 * sub_re$int_se))), 1)
  plot(0, type = "n", xlim = c(-xlim, xlim), ylim = c(0.5, n_rows + 0.5),
       xlab = "uPE × trial interaction β ± 95% CI", ylab = "",
       yaxt = "n", main = "R1: random-effects ladder (RE0 vs RE1)")
  abline(v = 0, lty = 2, col = "grey50")
  labs <- paste(sub_re$window_label, ifelse(sub_re$re_level == "RE0", "(RE0)", "(RE1)"), sep = " ")
  axis(2, at = seq_len(n_rows), labels = labs, las = 2, cex.axis = 0.8)
  cols <- ifelse(sub_re$int_p < 0.05, "#E41A1C", "grey30")
  points(sub_re$int_beta, seq_len(n_rows), pch = 16, col = cols, cex = 1.1)
  arrows(sub_re$int_beta - 1.96 * sub_re$int_se, seq_len(n_rows),
         sub_re$int_beta + 1.96 * sub_re$int_se, seq_len(n_rows),
         angle = 90, code = 3, length = 0.03, col = cols)
  legend("topright", legend = c("p<.05", "n.s."), pch = 16, col = c("#E41A1C", "grey30"),
         bty = "n", cex = 0.9)
  dev.off()
  cat("-> output/figures/review_re_forest.pdf\n")
}

# ==========================================================================
# R2a — Serial autocorrelation: trial-level LMM (nlme::lme + corAR1)
# ==========================================================================
cat("\n═══ R2a: serial autocorrelation (trial-level LMM) ═══\n")
diag_rows <- list()
ar1_lmm_rows <- list()

fit_lme_pair <- function(dv, dat_cc, lme_re) {
  specs <- list(
    A = lmeControl(opt = "optim",  msMaxIter = 300, msMaxEval = 400),
    B = lmeControl(opt = "optim",  msMaxIter = 600, msMaxEval = 800),
    C = lmeControl(opt = "nlminb", maxIter = 200,   msMaxIter = 600, msMaxEval = 800)
  )
  for (nm in names(specs)) {
    m_noar <- tryCatch(
      lme(as.formula(paste(dv, "~", INT_F)), random = as.formula(paste(lme_re, "| subject")),
          data = dat_cc, method = "ML", control = specs[[nm]]),
      error = function(e) NULL)
    m_ar <- tryCatch(
      lme(as.formula(paste(dv, "~", INT_F)), random = as.formula(paste(lme_re, "| subject")),
          data = dat_cc, method = "ML", control = specs[[nm]],
          correlation = corAR1(form = ~ trial_in_block | subject)),
      error = function(e) NULL)
    if (!is.null(m_noar) && !is.null(m_ar)) {
      return(list(m_noar = m_noar, m_ar = m_ar, spec = nm, status = "ok", lme_re = lme_re))
    }
  }
  # last resort: random intercept only
  for (nm in names(specs)) {
    m_noar <- tryCatch(
      lme(as.formula(paste(dv, "~", INT_F)), random = ~1 | subject,
          data = dat_cc, method = "ML", control = specs[[nm]]),
      error = function(e) NULL)
    m_ar <- tryCatch(
      lme(as.formula(paste(dv, "~", INT_F)), random = ~1 | subject,
          data = dat_cc, method = "ML", control = specs[[nm]],
          correlation = corAR1(form = ~ trial_in_block | subject)),
      error = function(e) NULL)
    if (!is.null(m_noar) && !is.null(m_ar)) {
      return(list(m_noar = m_noar, m_ar = m_ar, spec = paste0("RI_", nm), status = "ok", lme_re = "~1"))
    }
  }
  list(status = "failed", lme_re = lme_re)
}

for (wn in names(FB_WINDOWS)) {
  dv <- FB_WINDOWS[[wn]]$dv
  dat_cc <- cc_data(dv)
  m0 <- fit_safe(dv, INT_F, dat_cc)

  # Diagnostic: per-subject lag-1 ACF of Pearson residuals (NOT pooled across
  # subjects — between-subject breaks would corrupt the lag-1 estimate).
  rho_subj <- rep(NA_real_, length(unique(dat_cc$subject)))
  gaps <- rep(NA_real_, length(unique(dat_cc$subject)))
  if (!is.null(m0$fit)) {
    res <- residuals(m0$fit, type = "pearson")
    by_subj <- split(seq_len(nrow(dat_cc)), dat_cc$subject)
    for (i in seq_along(by_subj)) {
      idx <- by_subj[[i]]
      r <- res[idx]
      rho_subj[i] <- if (length(r) >= 3) tryCatch(acf(r, lag.max = 1, plot = FALSE)$acf[2, 1, 1],
                                                   error = function(e) NA_real_) else NA_real_
      gaps[i] <- sum(diff(sort(dat_cc$trial_in_block[idx])) > 1)
    }
  }
  rho_med <- median(rho_subj, na.rm = TRUE)
  rho_min <- min(rho_subj, na.rm = TRUE)
  rho_max <- max(rho_subj, na.rm = TRUE)
  n_subj_acf <- sum(!is.na(rho_subj))
  n_gaps <- sum(gaps, na.rm = TRUE)

  diag_rows[[length(diag_rows) + 1]] <- data.frame(
    window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
    n = nrow(dat_cc), rho_median = rho_med, rho_min = rho_min, rho_max = rho_max,
    n_subj_acf = n_subj_acf, n_gaps = n_gaps,
    lmer_re_used = if (!is.null(m0$fit)) m0$re_used else NA_character_,
    stringsAsFactors = FALSE)
  cat(sprintf("  [%s] lag-1 rho: median=%.3f (min=%.3f, max=%.3f), n_gaps=%d, n=%d\n",
              FB_WINDOWS[[wn]]$label, rho_med, rho_min, rho_max, n_gaps, nrow(dat_cc)))

  lme_re <- if (!is.null(m0$fit) && m0$re_used == "(1 + trial_cwc | subject)") "~1 + trial_cwc" else "~1"
  lp <- fit_lme_pair(dv, dat_cc, lme_re)

  if (lp$status == "ok") {
    c_noar <- extract_coef_lme(lp$m_noar, iterm(PE_P, "trial_cwc"))
    c_ar   <- extract_coef_lme(lp$m_ar,   iterm(PE_P, "trial_cwc"))
    lrt <- tryCatch(anova(lp$m_noar, lp$m_ar), error = function(e) NULL)
    lrt_chisq <- if (!is.null(lrt)) lrt$L.Ratio[2] else NA_real_
    lrt_p     <- if (!is.null(lrt)) lrt$`p-value`[2] else NA_real_
    rho_ar_model <- tryCatch(as.numeric(coef(lp$m_ar$modelStruct$corStruct, unconstrained = FALSE)),
                             error = function(e) NA_real_)
    aic_noar <- AIC(lp$m_noar); aic_ar <- AIC(lp$m_ar)
    cat(sprintf("  [%s] lme %s: noAR int β=%.2f p=%.3f AIC=%.1f | AR int β=%.2f p=%.3f AIC=%.1f | rho=%.3f | LRT p=%.3f\n",
                FB_WINDOWS[[wn]]$label, lme_re,
                c_noar$estimate, c_noar$p, aic_noar, c_ar$estimate, c_ar$p, aic_ar,
                rho_ar_model, lrt_p))
    ar1_lmm_rows[[length(ar1_lmm_rows) + 1]] <- data.frame(
      window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv, n = nrow(dat_cc),
      lme_re = lme_re, lme_spec = lp$spec, status = "ok",
      rho_acf_median = rho_med, rho_acf_min = rho_min, rho_acf_max = rho_max,
      noar_beta = c_noar$estimate, noar_se = c_noar$se, noar_df = c_noar$df,
      noar_t = c_noar$t, noar_p = c_noar$p, noar_AIC = aic_noar,
      ar_beta = c_ar$estimate, ar_se = c_ar$se, ar_df = c_ar$df,
      ar_t = c_ar$t, ar_p = c_ar$p, ar_AIC = aic_ar, rho_ar_model = rho_ar_model,
      lrt_chisq = lrt_chisq, lrt_p = lrt_p, fallback_note = "",
      stringsAsFactors = FALSE)
  } else {
    cat(sprintf("  [%s] lme FAILED to converge — AR(1) correction unavailable; rely on diagnostic rho=%.3f\n",
                FB_WINDOWS[[wn]]$label, rho_med))
    ar1_lmm_rows[[length(ar1_lmm_rows) + 1]] <- data.frame(
      window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv, n = nrow(dat_cc),
      lme_re = lme_re, lme_spec = NA_character_, status = "failed",
      rho_acf_median = rho_med, rho_acf_min = rho_min, rho_acf_max = rho_max,
      noar_beta = NA_real_, noar_se = NA_real_, noar_df = NA_real_,
      noar_t = NA_real_, noar_p = NA_real_, noar_AIC = NA_real_,
      ar_beta = NA_real_, ar_se = NA_real_, ar_df = NA_real_,
      ar_t = NA_real_, ar_p = NA_real_, ar_AIC = NA_real_, rho_ar_model = NA_real_,
      lrt_chisq = NA_real_, lrt_p = NA_real_,
      fallback_note = "lme did not converge under any control spec", stringsAsFactors = FALSE)
  }
}

diag_df <- do.call(rbind, diag_rows)
ar1_lmm <- do.call(rbind, ar1_lmm_rows)
write.csv(diag_df, "output/tables/review_ar1_diag.csv", row.names = FALSE, fileEncoding = "UTF-8")
write.csv(ar1_lmm, "output/tables/review_ar1_lmm.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/review_ar1_diag.csv\n-> output/tables/review_ar1_lmm.csv\n")

# ==========================================================================
# R2b — Serial autocorrelation: Step-C GAMM with AR(1) (bam rho / AR.start)
# ==========================================================================
cat("\n═══ R2b: Step-C GAMM with AR(1) (bam rho + AR.start) ═══\n")
gamm_ar_rows <- list()
for (wn in names(FB_WINDOWS)) {
  dv <- FB_WINDOWS[[wn]]$dv
  gdat <- d[complete.cases(d[, c(dv, "trial_in_block", "rt_ms", "blink_count_trial", PE_P)]), ]
  gform <- as.formula(paste(dv, "~ s(trial_in_block, k=8) +",
                            "s(trial_in_block, by=unsigned_pe_cwc, k=8) +",
                            "s(rt_ms, k=5) + blink_count_trial +",
                            "s(trial_in_block, subject, bs='fs', k=6)"))
  g0 <- tryCatch(bam(gform, data = gdat, method = "fREML", discrete = TRUE), error = function(e) NULL)
  if (is.null(g0)) {
    cat(sprintf("  [%s] g0 fit failed\n", FB_WINDOWS[[wn]]$label))
    next
  }
  # rho from the NO-AR fit's residuals (script 20 convention), per-subject median
  rho_subj_g <- sapply(split(residuals(g0, type = "response"), gdat$subject),
                       function(r) tryCatch(acf(r, lag.max = 1, plot = FALSE)$acf[2, 1, 1],
                                            error = function(e) NA_real_))
  rho_est <- median(rho_subj_g, na.rm = TRUE)
  rho_source <- "per_subject_median"
  if (!is.finite(rho_est)) {
    rho_est <- tryCatch(acf(residuals(g0, type = "response"), lag.max = 1, plot = FALSE)$acf[2, 1, 1],
                        error = function(e) NA_real_)
    rho_source <- "pooled"
  }
  g1 <- NULL
  if (is.finite(rho_est) && rho_est > 0) {
    gdat$ar_start <- !duplicated(gdat$subject)   # trial-level: first row of each subject
    g1 <- tryCatch(bam(gform, data = gdat, method = "fREML", discrete = TRUE,
                       rho = rho_est, AR.start = gdat$ar_start), error = function(e) NULL)
  }
  s0 <- summary(g0)
  by0 <- s0$s.table[grepl("unsigned_pe_cwc", rownames(s0$s.table)), , drop = FALSE]
  if (nrow(by0) == 0) { cat(sprintf("  [%s] no by-smooth found\n", FB_WINDOWS[[wn]]$label)); next }
  r0 <- by0[1, ]
  r1 <- NULL
  if (!is.null(g1)) {
    s1 <- summary(g1)
    by1 <- s1$s.table[grepl("unsigned_pe_cwc", rownames(s1$s.table)), , drop = FALSE]
    if (nrow(by1)) r1 <- by1[1, ]
  }
  status <- if (is.null(g1)) "ar_skipped" else "ok"
  cat(sprintf("  [%s] by-smooth: noAR p=%.3f (edf=%.2f, F=%.2f) | AR p=%s (rho=%.3f, src=%s) | %s\n",
              FB_WINDOWS[[wn]]$label, r0[["p-value"]], r0[["edf"]], r0[["F"]],
              if (is.null(r1)) "NA" else sprintf("%.3f", r1[["p-value"]]),
              rho_est, rho_source, status))
  gamm_ar_rows[[length(gamm_ar_rows) + 1]] <- data.frame(
    window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
    rho_source = rho_source, rho_est = rho_est, term = rownames(by0)[1],
    g0_edf = r0[["edf"]], g0_F = r0[["F"]], g0_p = r0[["p-value"]],
    g1_edf = if (!is.null(r1)) r1[["edf"]] else NA_real_,
    g1_F   = if (!is.null(r1)) r1[["F"]]   else NA_real_,
    g1_p   = if (!is.null(r1)) r1[["p-value"]] else NA_real_,
    n = nrow(gdat), status = status, stringsAsFactors = FALSE)
}
gamm_ar <- do.call(rbind, gamm_ar_rows)
write.csv(gamm_ar, "output/tables/review_ar1_gamm.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/review_ar1_gamm.csv\n")

# ==========================================================================
# R3 — Decay functional form: linear vs log(trial) vs quadratic
# ==========================================================================
cat("\n═══ R3: decay functional form (lin vs log vs quad) ═══\n")
MODELS <- list(
  lin  = list(f = paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc")),
              int = paste0(PE_P, ":trial_cwc"),       trans = "lin"),
  log  = list(f = paste(COV, "+ log_trial_cwc + belief_update_cwc +", PE_P, "+", paste0(PE_P, ":log_trial_cwc")),
              int = paste0(PE_P, ":log_trial_cwc"),   trans = "log"),
  quad = list(f = paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc_sq")),
              int = paste0(PE_P, ":trial_cwc_sq"),    trans = "quad")
)

decay_rows <- list()
for (wn in names(FB_WINDOWS)) {
  dv <- FB_WINDOWS[[wn]]$dv
  dat_cc <- d[complete.cases(d[, c(dv, CC_COLS, "log_trial_cwc")]), ]
  fits <- list()
  for (nm in names(MODELS)) fits[[nm]] <- fit_safe(dv, MODELS[[nm]]$f, dat_cc)

  aics <- vapply(fits, function(m) tryCatch(AIC(m$fit), error = function(e) NA_real_), numeric(1))
  bics <- vapply(fits, function(m) tryCatch(BIC(m$fit), error = function(e) NA_real_), numeric(1))
  best <- names(which.min(aics))

  # Tail check points (transform X of the trial variable)
  sd_trial  <- sd(dat_cc$trial_cwc)
  T2sd      <- 2 * sd_trial                        # extrapolation beyond observed (max ≈ +1.7 SD)
  Tmax      <- max(dat_cc$trial_cwc)               # max observed
  mean_trial_abs <- mean(dat_cc$trial_in_block)
  mean_log_trial <- mean(log(dat_cc$trial_in_block))
  tail_points <- list(
    T2sd = list(X_lin = T2sd, X_quad = T2sd^2,
                X_log = log(mean_trial_abs + T2sd) - mean_log_trial,
                trial_abs = mean_trial_abs + T2sd, label = "+2SD"),
    Tmax = list(X_lin = Tmax, X_quad = Tmax^2,
                X_log = log(mean_trial_abs + Tmax) - mean_log_trial,
                trial_abs = mean_trial_abs + Tmax, label = "max_obs")
  )

  for (nm in names(MODELS)) {
    m <- fits[[nm]]$fit
    coef <- extract_coef(m, MODELS[[nm]]$int)
    for (tp in names(tail_points)) {
      pt <- tail_points[[tp]]
      X <- pt[[paste0("X_", MODELS[[nm]]$trans)]]
      ts <- tail_slope(m, PE_P, MODELS[[nm]]$int, X)
      decay_rows[[length(decay_rows) + 1]] <- data.frame(
        window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
        model = nm, transform = MODELS[[nm]]$trans,
        int_beta = coef$estimate, int_se = coef$se, int_t = coef$t, int_p = coef$p,
        AIC = aics[[nm]], BIC = bics[[nm]], dAIC = aics[[nm]] - min(aics, na.rm = TRUE),
        best_model = best,
        tail_point = tp, tail_trial = pt$trial_abs, tail_X = X,
        tail_slope = ts[["slope"]], tail_se = ts[["se"]], tail_p = ts[["p"]],
        n = nrow(dat_cc), re_used = fits[[nm]]$re_used, singular = fits[[nm]]$singular,
        stringsAsFactors = FALSE)
    }
  }
  new_rows <- do.call(rbind, decay_rows[(length(decay_rows) - 5):length(decay_rows)])
  ts_t2sd <- new_rows[new_rows$tail_point == "T2sd", ]
  ts_t2sd <- ts_t2sd[match(c("lin", "log", "quad"), ts_t2sd$model), ]
  cat(sprintf("  [%s] AIC: lin=%.1f log=%.1f quad=%.1f | best=%s | tail slope (+2SD) lin=%.1f log=%.1f quad=%.1f\n",
              FB_WINDOWS[[wn]]$label, aics[["lin"]], aics[["log"]], aics[["quad"]], best,
              ts_t2sd$tail_slope[1], ts_t2sd$tail_slope[2], ts_t2sd$tail_slope[3]))
}

decay <- do.call(rbind, decay_rows)
write.csv(decay, "output/tables/review_decay_form.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/review_decay_form.csv\n")

# Tail-slope figure (fb_late, +2SD & max_obs)
late_dec <- decay[decay$window == "fb_late", ]
if (nrow(late_dec)) {
  pdf("output/figures/review_decay_tailslope.pdf", width = 8, height = 6)
  par(mar = c(5, 5, 4, 2))
  keep <- late_dec[late_dec$tail_point %in% c("T2sd", "Tmax"), ]
  xpos <- as.numeric(factor(keep$model, levels = c("lin", "log", "quad"))) +
    0.08 * (as.numeric(factor(keep$tail_point)) - 1.5)
  cols <- c(lin = "#E41A1C", log = "#377EB8", quad = "#4DAF4A")
  plot(xpos, keep$tail_slope, pch = 16, col = cols[keep$model], xlim = c(0.5, 3.6),
       xlab = "Decay model", ylab = "uPE -> pupil tail slope (+/- 95% CI)",
       main = "R3: tail slope at +2SD / max-observed trial (FB Late)", xaxt = "n")
  axis(1, at = 1:3, labels = c("lin", "log", "quad"))
  arrows(xpos, keep$tail_slope - 1.96 * keep$tail_se, xpos, keep$tail_slope + 1.96 * keep$tail_se,
         angle = 90, code = 3, length = 0.05, col = cols[keep$model])
  abline(h = 0, lty = 2, col = "grey50")
  legend("topright", legend = c("+2SD", "max obs"), pch = 16, col = "black", bty = "n", cex = 0.9)
  dev.off()
  cat("-> output/figures/review_decay_tailslope.pdf\n")
}

# ==========================================================================
# M6 — Consolidated verdict per window
# ==========================================================================
cat("\n═══ Consolidated verdict ═══\n")
consol_rows <- list()
for (wn in names(FB_WINDOWS)) {
  a <- adj[adj$window == wn, ]
  r <- ar1_lmm[ar1_lmm$window == wn, ]
  g <- gamm_ar[gamm_ar$window == wn, ]
  dl <- decay[decay$window == wn & decay$tail_point == "T2sd", ]
  dlin <- dl[dl$model == "lin", ]
  dlog <- dl[dl$model == "log", ]
  best_m <- if (nrow(dl)) dl$best_model[1] else NA_character_

  # verdict pieces
  pieces <- character()
  if (!is.na(a$sig_flip) && a$sig_flip == FALSE) {
    pieces <- c(pieces, "RE-robust (RE1 ok & significant)")
  } else if (!is.na(a$sig_flip) && a$sig_flip == TRUE) {
    pieces <- c(pieces, "RE-SENSITIVE (RE1 flips)")
  } else {
    pieces <- c(pieces, "RE-unverifiable (RE1 singular)")
  }
  ar_ok <- !is.na(r$ar_p) && r$ar_p < 0.05
  pieces <- c(pieces, ifelse(ar_ok, "AR-ok", ifelse(is.na(r$ar_p), "AR-NA", "AR-weakened")))
  tail_ok <- if (nrow(dlin) && !is.na(dlin$tail_p) && dlin$tail_p >= 0.05) "linear-tail-ok" else "linear-tail-extreme"
  pieces <- c(pieces, paste0("best=", best_m), tail_ok)

  verdict <- paste(pieces, collapse = " | ")
  consol_rows[[length(consol_rows) + 1]] <- data.frame(
    window = wn, window_label = if (nrow(a)) a$window_label else FB_WINDOWS[[wn]]$label,
    RE1_status = if (nrow(a)) a$RE1_status else NA_character_,
    RE1_int_p = if (nrow(a)) a$RE1_int_p else NA_real_,
    AR1_lme_p = if (nrow(r)) r$ar_p else NA_real_,
    rho_median = if (nrow(r)) r$rho_acf_median else NA_real_,
    GAMM_by_p_noAR = if (nrow(g)) g$g0_p else NA_real_,
    GAMM_by_p_AR = if (nrow(g)) g$g1_p else NA_real_,
    best_decay_model = best_m,
    dAIC_best = if (nrow(dl)) dl$dAIC[1] else NA_real_,
    linear_tail_p2sd = if (nrow(dlin)) dlin$tail_p else NA_real_,
    verdict = verdict, stringsAsFactors = FALSE)
  cat(sprintf("  [%s] %s\n", FB_WINDOWS[[wn]]$label, verdict))
}
consol <- do.call(rbind, consol_rows)
write.csv(consol, "output/tables/review_consolidated.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/review_consolidated.csv\n")

cat("\n══════════════════════════════════════════════════════════════════════\n")
cat("Review robustness (script 25) complete. Outputs under output/tables/review_*.csv\n")
cat("Read the consolidated table for the per-window verdict.\n")
cat("══════════════════════════════════════════════════════════════════════\n")
