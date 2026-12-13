#
# 24_lmm_pe_trial_coupling.R — PE–pupil coupling as a continuous function of trial number
#
# Question (user, 2026-08-12): does the PE→pupil coupling strength weaken as trial
# number increases? The existing "coupling decay" narrative is built entirely on
# state/dichotomous paths (low/high w, pre/post crossing). Because crossing happens
# mid-block, "post-crossing = later trials" confounds state with elapsed time.
# This script tests the continuous trial-number account directly:
#   pupil ~ ... + PE_cwc * trial_cwc + ...
# and then adjudicates trial-vs-state in a joint model (Step D).
#
# Decision rule (user): if PE×trial ≈ 0 (coupling has no direct time relation),
# the w/crossing conclusions cannot be explained by time → theory value rises.
#
# Input : output/analysis_ready.csv   (763 valid rows / 13 subjects)
# Output: output/tables/pe_trial_{screening,slopes,nonlinear,joint,consolidated}.csv
#         output/figures/pe_trial_{forest,slopes,nonlinear,gamm}.pdf/png
#
# Conventions copied from 04/08/09/10/21 (bobyqa, REML=FALSE, CWC, fit_safe).

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(lme4)
  library(lmerTest)
  library(performance)
  library(mgcv)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
dir.create("output/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("output/figures", recursive = TRUE, showWarnings = FALSE)

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ── Load data ─────────────────────────────────────────────────────────────
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)
cat(sprintf("analysis_ready (include): %d rows, %d subjects\n",
            nrow(d), length(unique(d$subject))))

# Crossing-alignment vars (10_crossing_alignment.R conventions, line 52-54)
d$trial_rel_crossing <- d$trial_in_block - d$crossing_trial_median
d$post_crossing      <- d$trial_rel_crossing >= 0
d$crossing_valid     <- d$crossing_trial_prob >= 0.5
d_cross <- subset(d, crossing_valid == TRUE)   # n = 11 subjects
cat(sprintf("crossing-valid subset: %d rows, %d subjects\n",
            nrow(d_cross), length(unique(d_cross$subject))))

# reward split (0 = loss, 1 = win)
d$reward_win <- as.logical(d$reward_x)

# ── Shared helpers (copied from 21, not refactored) ──────────────────────
calc_vif <- function(fit) {
  v <- vcov(fit)
  assign <- attr(model.matrix(fit), "assign")
  terms <- labels(terms(fit))
  n_terms <- length(terms)
  if (n_terms == 0) return(data.frame(term = character(), vif = numeric()))
  vif_vals <- setNames(numeric(n_terms), terms)
  for (i in seq_len(n_terms)) {
    t_i <- terms[i]
    others <- setdiff(terms, t_i)
    if (length(others) == 0) { vif_vals[i] <- NA; next }
    f <- as.formula(paste(t_i, "~", paste(others, collapse = " + ")))
    r2 <- summary(lm(f, data = model.frame(fit)))$r.squared
    vif_vals[i] <- ifelse(r2 >= 1, Inf, 1 / (1 - r2))
  }
  data.frame(term = names(vif_vals), vif = unname(vif_vals))
}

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

# Interaction coefficient names in lmer output follow first-appearance order in
# the formula (trial_cwc appears first in COV, so it comes first in "a:trial_cwc"),
# NOT alphabetical order. match_term() resolves either ordering.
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

r2m <- function(m) {
  if (is.null(m)) return(NA_real_)
  tryCatch(as.numeric(r2_nakagawa(m)$R2_marginal), error = function(e) NA_real_)
}

lrt_pval <- function(m_small, m_big) {
  if (is.null(m_small) || is.null(m_big)) return(NA_real_)
  tryCatch(anova(m_small, m_big)$`Pr(>Chisq)`[2], error = function(e) NA_real_)
}

# Construct a candidate interaction term name; actual lmer naming follows
# first-appearance order (see match_term), so this is only a starting guess.
iterm <- function(a, b) paste(sort(c(a, b)), collapse = ":")

# ── Model / window definitions ────────────────────────────────────────────
COV <- "trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial"

FB_WINDOWS <- list(
  fb_early = list(dv = "fb_early_prefb_corrected", label = "FB Early (prefb)"),
  fb_mid   = list(dv = "fb_mid_prefb_corrected",   label = "FB Mid (prefb)"),
  fb_late  = list(dv = "fb_late_prefb_corrected",  label = "FB Late (prefb)"),
  feedback = list(dv = "feedback_pupil_corrected", label = "Feedback (2s)")
)
FB_WINDOWS_FIX <- list(
  fb_early = list(dv = "fb_early_fix_corrected", label = "FB Early (fix)"),
  fb_mid   = list(dv = "fb_mid_fix_corrected",   label = "FB Mid (fix)"),
  fb_late  = list(dv = "fb_late_fix_corrected",  label = "FB Late (fix)")
)

# ==========================================================================
# Step 0 — Replication check: reproduce 发现3 (uPE → fb_late_prefb, β≈74.6, p=.021)
# Uses 08's M2_full formula exactly.
# ==========================================================================
cat("\n═══ Step 0: replication check (08 M2_full, fb_late uPE) ═══\n")
rep_vars <- c("fb_late_prefb_corrected", "trial_cwc", "trial_cwc_sq", "rt_cwc",
              "blink_count_trial", "w_time_cwc", "unsigned_pe_cwc",
              "belief_update_cwc", "transition_proximity_cwc")
rep_data <- d[complete.cases(d[, rep_vars]), ]
rep_fit <- tryCatch(
  lmer(fb_late_prefb_corrected ~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +
         w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +
         (1 + trial_cwc | subject),
       data = rep_data, REML = FALSE, control = lmer_opt),
  error = function(e) NULL)
rep_coef <- extract_coef(rep_fit, "unsigned_pe_cwc")
cat(sprintf("  REPLICATION uPE: beta=%.2f, t=%.2f, p=%.4f  (expected ≈74.6, p≈.021), n=%d\n",
            rep_coef$estimate, rep_coef$t, rep_coef$p, nrow(rep_data)))

# ==========================================================================
# Step A — Direct time test: PE × trial_cwc interaction (no w in model)
# ==========================================================================
cat("\n═══ Step A: direct trial × PE interaction ═══\n")
PE_TYPES <- c("unsigned_pe_cwc", "signed_pe_cwc")
screen_rows <- list()
for (PE in PE_TYPES) {
  for (wn in names(FB_WINDOWS)) {
    dv <- FB_WINDOWS[[wn]]$dv
    dat_cc <- d[complete.cases(d[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                     "blink_count_trial", "belief_update_cwc", PE)]), ]
    n_used <- nrow(dat_cc)
    base_f  <- paste(COV, "+ belief_update_cwc +", PE)
    int_f   <- paste(base_f, "+", paste0(PE, ":trial_cwc"))
    mb <- fit_safe(dv, base_f, dat_cc)
    ma <- fit_safe(dv, int_f, dat_cc)

    int_term <- iterm(PE, "trial_cwc")
    coef <- extract_coef(ma$fit, int_term)
    pe_main <- extract_coef(mb$fit, PE)
    screen_rows[[length(screen_rows) + 1]] <- data.frame(
      window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
      pe = PE,
      pe_main_beta = pe_main$estimate, pe_main_p = pe_main$p,
      int_beta = coef$estimate, int_se = coef$se, int_df = coef$df,
      int_t = coef$t, int_p = coef$p,
      delta_R2m = r2m(ma$fit) - r2m(mb$fit),
      lrt_p = lrt_pval(mb$fit, ma$fit),
      re_used = ma$re_used, singular = ma$singular, n = n_used,
      stringsAsFactors = FALSE)
    cat(sprintf("  [%s] %s × trial: beta=%.2f, t=%.2f, p=%.4f, n=%d | PE main=%.2f (p=%.3f) | LRT=%.3f\n",
                FB_WINDOWS[[wn]]$label, PE, coef$estimate, coef$t, coef$p,
                n_used, pe_main$estimate, pe_main$p, lrt_pval(mb$fit, ma$fit)))
  }
}
screening <- do.call(rbind, screen_rows)
screening$q_BH <- p.adjust(screening$int_p, method = "BH")
# uPE-only family (the primary family per findings)
screening$q_BH_uPE <- p.adjust(screening$int_p[screening$pe == "unsigned_pe_cwc"],
                               method = "BH")
write.csv(screening, "output/tables/pe_trial_screening.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
cat("\nStep A table -> output/tables/pe_trial_screening.csv\n")

# uPE interaction forest (primary)
sub_upe <- screening[screening$pe == "unsigned_pe_cwc", ]
sub_upe <- sub_upe[!is.na(sub_upe$int_beta), ]
if (nrow(sub_upe)) {
  pdf("output/figures/pe_trial_forest.pdf", width = 9, height = 5)
  par(mar = c(5, 10, 4, 2))
  sub_upe <- sub_upe[order(sub_upe$int_beta), ]
  ylim_n <- nrow(sub_upe)
  xlim <- max(abs(range(c(sub_upe$int_beta - 1.96 * sub_upe$int_se,
                          sub_upe$int_beta + 1.96 * sub_upe$int_se))), 1)
  plot(0, type = "n", xlim = c(-xlim, xlim), ylim = c(0.5, ylim_n + 0.5),
       xlab = "Interaction β (PE × trial) ± 95% CI", ylab = "",
       yaxt = "n", main = "PE×trial interaction on feedback pupil (uPE)")
  abline(v = 0, lty = 2, col = "grey50")
  axis(2, at = seq_len(ylim_n), labels = sub_upe$window_label, las = 2, cex.axis = 0.9)
  cols <- ifelse(sub_upe$int_p < 0.05, "#E41A1C", "grey30")
  points(sub_upe$int_beta, seq_len(ylim_n), pch = 16, col = cols, cex = 1.2)
  arrows(sub_upe$int_beta - 1.96 * sub_upe$int_se, seq_len(ylim_n),
         sub_upe$int_beta + 1.96 * sub_upe$int_se, seq_len(ylim_n),
         angle = 90, code = 3, length = 0.03, col = cols)
  sig <- which(sub_upe$int_p < 0.05)
  if (length(sig)) text(sub_upe$int_beta[sig], sig + 0.15, "*", col = "red", cex = 1.2)
  legend("topright", legend = c("p<.05", "n.s."), pch = 16, col = c("#E41A1C", "grey30"),
         bty = "n", cex = 0.9)
  dev.off()
  cat("-> output/figures/pe_trial_forest.pdf\n")
} else {
  cat("(!) no non-NA interaction estimates; forest plot skipped\n")
}

# ==========================================================================
# Step B — Simple slopes of uPE → pupil at early/mid/late trials
# ==========================================================================
cat("\n═══ Step B: simple slopes across trial ═══\n")
PE_P <- "unsigned_pe_cwc"
slope_rows <- list()
for (wn in names(FB_WINDOWS)) {
  dv <- FB_WINDOWS[[wn]]$dv
  dat_cc <- d[complete.cases(d[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                   "blink_count_trial", "belief_update_cwc", PE_P)]), ]
  base_f <- paste(COV, "+ belief_update_cwc +", PE_P)
  int_f  <- paste(base_f, "+", paste0(PE_P, ":trial_cwc"))
  ma <- fit_safe(dv, int_f, dat_cc)
  if (is.null(ma$fit)) next
  sm <- summary(ma$fit)$coefficients
  int_term <- match_term(rownames(sm), iterm(PE_P, "trial_cwc"))
  if (is.na(int_term) || !(PE_P %in% rownames(sm))) next
  b_pe <- sm[PE_P, "Estimate"]; b_int <- sm[int_term, "Estimate"]
  vc <- vcov(ma$fit)
  v_pe <- vc[PE_P, PE_P]; v_int <- vc[int_term, int_term]
  cov_pe_int <- vc[PE_P, int_term]
  sd_trial <- sd(dat_cc$trial_cwc, na.rm = TRUE)
  for (tv in c(-1, 0, 1)) {
    T <- tv * sd_trial
    slope <- b_pe + b_int * T
    se_slope <- sqrt(v_pe + T^2 * v_int + 2 * T * cov_pe_int)
    slope_rows[[length(slope_rows) + 1]] <- data.frame(
      window = wn, window_label = FB_WINDOWS[[wn]]$label, dv = dv,
      pe = PE_P,
      trial_pos = tv, trial_value = round(T, 1),
      slope = slope, se = se_slope,
      ci_low = slope - 1.96 * se_slope, ci_high = slope + 1.96 * se_slope,
      z = slope / se_slope, p = 2 * pnorm(-abs(slope / se_slope)), n = nrow(dat_cc),
      stringsAsFactors = FALSE)
  }
}
slopes <- do.call(rbind, slope_rows)
write.csv(slopes, "output/tables/pe_trial_slopes.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Step B table -> output/tables/pe_trial_slopes.csv\n")

# Slope trajectory plot (primary window fb_late)
late_slopes <- slopes[slopes$window == "fb_late" & slopes$pe == "unsigned_pe_cwc", ]
if (nrow(late_slopes)) {
  pdf("output/figures/pe_trial_slopes.pdf", width = 8, height = 6)
  par(mar = c(5, 5, 4, 2))
  plot(late_slopes$trial_value, late_slopes$slope, type = "b", pch = 16, col = "#377EB8",
       xlab = "Trial (within-subject, −1/0/+1 SD)", ylab = "uPE → pupil slope (±95% CI)",
       main = "uPE–pupil coupling across trial number (FB Late)", ylim = range(c(late_slopes$ci_low, late_slopes$ci_high)))
  arrows(late_slopes$trial_value, late_slopes$ci_low, late_slopes$trial_value, late_slopes$ci_high,
         angle = 90, code = 3, length = 0.06, col = "#377EB8")
  abline(h = 0, lty = 2, col = "grey50")
  dev.off()
  cat("-> output/figures/pe_trial_slopes.pdf\n")
}

# ==========================================================================
# Step C — Nonlinearity: is any coupling change gradual or step-like?
#  C1: LMM with PE × trial² (quadratic interaction)
#  C2: GAMM by-smooth (PE × s(trial)) shape
# ==========================================================================
cat("\n═══ Step C: nonlinearity ═══\n")
nonlin_rows <- list()

# C1 — quadratic interaction, fb_late uPE
dv <- "fb_late_prefb_corrected"
dat_cc <- d[complete.cases(d[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                 "blink_count_trial", "belief_update_cwc", PE_P)]), ]
quad_f <- paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc"),
                "+", paste0(PE_P, ":trial_cwc_sq"))
mq <- fit_safe(dv, quad_f, dat_cc)
cq <- extract_coef(mq$fit, iterm(PE_P, "trial_cwc_sq"))
lin_row <- screening[screening$pe == PE_P & screening$window == "fb_late", ]
nonlin_rows[[length(nonlin_rows) + 1]] <- data.frame(
  test = "LMM quad interaction", window = "fb_late", term = "unsigned_pe_cwc:trial_cwc_sq",
  estimate = cq$estimate, se = cq$se, t = cq$t, p = cq$p,
  linear_int_p = if (nrow(lin_row)) lin_row$int_p else NA_real_,
  n = nrow(dat_cc), stringsAsFactors = FALSE)
cat(sprintf("  C1 quad interaction (fb_late): beta=%.2f, t=%.2f, p=%.4f\n",
            cq$estimate, cq$t, cq$p))

# C2 — GAMM by-smooth (mgcv::bam)
gamm_data <- d[complete.cases(d[, c(dv, "trial_in_block", "rt_ms", "blink_count_trial", PE_P)]), ]
tryCatch({
  g <- bam(fb_late_prefb_corrected ~
             s(trial_in_block, k = 8) +
             s(trial_in_block, by = unsigned_pe_cwc, k = 8) +
             s(rt_ms, k = 5) + blink_count_trial +
             s(trial_in_block, subject, bs = "fs", k = 6),
           data = gamm_data, method = "fREML", discrete = TRUE)
  gs <- summary(g)
  # by-smooth term name
  by_names <- rownames(gs$s.table)[grepl("unsigned_pe_cwc", rownames(gs$s.table))]
  for (bn in by_names) {
    row <- gs$s.table[bn, ]
    nonlin_rows[[length(nonlin_rows) + 1]] <- data.frame(
      test = "GAMM by-smooth", window = "fb_late", term = bn,
      estimate = NA_real_, se = NA_real_, t = NA_real_,
      p = as.numeric(row[["p-value"]]),
      linear_int_p = NA_real_, n = nrow(gamm_data), stringsAsFactors = FALSE)
    cat(sprintf("  C2 GAMM by-smooth %s: edf=%.2f, F=%.2f, p=%.4f\n",
                bn, row[["edf"]], row[["F"]], row[["p-value"]]))
  }
  # Plot the by-smooth (coupling trajectory)
  pdf("output/figures/pe_trial_gamm.pdf", width = 9, height = 6)
  plot(g, select = which(grepl("unsigned_pe_cwc", rownames(gs$s.table))),
       main = "GAMM: uPE coupling as smooth function of trial (FB Late)",
       xlab = "Trial in block", shade = TRUE, seWithMean = TRUE)
  dev.off()
  cat("-> output/figures/pe_trial_gamm.pdf\n")
  gamm_ok <- TRUE
}, error = function(e) {
  cat("  C2 GAMM failed:", conditionMessage(e), "\n")
  gamm_ok <<- FALSE
})

nonlin <- do.call(rbind, nonlin_rows)
write.csv(nonlin, "output/tables/pe_trial_nonlinear.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Step C table -> output/tables/pe_trial_nonlinear.csv\n")

# ==========================================================================
# Step D — Discriminating model: trial AND state (w) jointly
# ==========================================================================
cat("\n═══ Step D: trial vs state discrimination ═══\n")
joint_rows <- list()

# VIF of trial vs w in an lm of the full fixed structure.
# Model-matrix based VIF (handles interaction columns correctly; calc_vif's
# term-as-response approach fails on interactions).
vif_data <- d[complete.cases(d[, c("fb_late_prefb_corrected", "trial_cwc", "trial_cwc_sq",
                                   "rt_cwc", "blink_count_trial", "belief_update_cwc",
                                   "unsigned_pe_cwc", "w_time_cwc")]), ]
vif_lm <- lm(fb_late_prefb_corrected ~ trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +
               belief_update_cwc + unsigned_pe_cwc * w_time_cwc +
               unsigned_pe_cwc:trial_cwc, data = vif_data)
vif_mm <- function(mm) {
  X <- mm[, -1, drop = FALSE]   # drop intercept column
  p <- ncol(X)
  out <- numeric(p)
  for (j in seq_len(p)) {
    if (p == 1) { out[j] <- 1; next }
    r2 <- summary(lm(X[, j] ~ X[, -j]))$r.squared
    out[j] <- ifelse(r2 >= 1, Inf, 1 / (1 - r2))
  }
  data.frame(term = colnames(X), vif = out, stringsAsFactors = FALSE)
}
vif_df <- vif_mm(model.matrix(vif_lm))
vif_keep <- vif_df[vif_df$term %in% c("trial_cwc", "w_time_cwc",
                                      "unsigned_pe_cwc", "unsigned_pe_cwc:w_time_cwc",
                                      "unsigned_pe_cwc:trial_cwc",
                                      "trial_cwc:unsigned_pe_cwc", "w_time_cwc:unsigned_pe_cwc"), ]
cat("\n  VIF (fb_late, fixed-effects lm):\n")
print(vif_keep, row.names = FALSE)
write.csv(vif_keep, "output/tables/pe_trial_joint_vif.csv", row.names = FALSE, fileEncoding = "UTF-8")

# Model 1: PE × trial only (no w interaction)   [= Step A fb_late]
# Model 2: PE × w only (no trial interaction)
# Model 3: both
f_trial <- paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc"))
f_w     <- paste(COV, "+ belief_update_cwc +", PE_P, "* w_time_cwc")
f_joint <- paste(COV, "+ belief_update_cwc +", PE_P, "* w_time_cwc +",
                 paste0(PE_P, ":trial_cwc"))

specs <- list(
  D_trial = list(f = f_trial, terms = iterm(PE_P, "trial_cwc")),
  D_w     = list(f = f_w,     terms = iterm(PE_P, "w_time_cwc")),
  D_joint = list(f = f_joint, terms = c(iterm(PE_P, "trial_cwc"), iterm(PE_P, "w_time_cwc")))
)
joint_fits <- list()
for (nm in names(specs)) {
  m <- fit_safe("fb_late_prefb_corrected", specs[[nm]]$f, vif_data)
  joint_fits[[nm]] <- m
  for (term in specs[[nm]]$terms) {
    c_ <- extract_coef(m$fit, term)
    joint_rows[[length(joint_rows) + 1]] <- data.frame(
      model = nm, term = term,
      estimate = c_$estimate, se = c_$se, df = c_$df, t = c_$t, p = c_$p,
      re_used = m$re_used, singular = m$singular, n = nrow(vif_data),
      stringsAsFactors = FALSE)
    cat(sprintf("  %s %s: beta=%.2f, t=%.2f, p=%.4f\n", nm, term, c_$estimate, c_$t, c_$p))
  }
}
joint <- do.call(rbind, joint_rows)
write.csv(joint, "output/tables/pe_trial_joint.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Step D table -> output/tables/pe_trial_joint.csv\n")

# --- post_crossing (binary) variant, on crossing-valid subset ---
cat("\n  --- post_crossing variant (crossing-valid subset) ---\n")
cross_data <- d_cross[complete.cases(d_cross[, c("fb_late_prefb_corrected", "trial_cwc",
                                                 "trial_cwc_sq", "rt_cwc", "blink_count_trial",
                                                 "belief_update_cwc", "unsigned_pe_cwc",
                                                 "post_crossing")]), ]
f_pc_trial <- paste(COV, "+ belief_update_cwc +", PE_P, "* post_crossing +",
                    paste0(PE_P, ":trial_cwc"))
m_pc <- fit_safe("fb_late_prefb_corrected", f_pc_trial, cross_data)
pc_terms <- c(iterm(PE_P, "post_crossingTRUE"), iterm(PE_P, "trial_cwc"))
for (term in pc_terms) {
  c_ <- extract_coef(m_pc$fit, term)
  joint_rows[[length(joint_rows) + 1]] <- data.frame(
    model = "D_post_crossing", term = term,
    estimate = c_$estimate, se = c_$se, df = c_$df, t = c_$t, p = c_$p,
    re_used = m_pc$re_used, singular = m_pc$singular, n = nrow(cross_data),
    stringsAsFactors = FALSE)
  cat(sprintf("  D_post_crossing %s: beta=%.2f, t=%.2f, p=%.4f\n",
              term, c_$estimate, c_$t, c_$p))
}
joint <- do.call(rbind, joint_rows)
write.csv(joint, "output/tables/pe_trial_joint.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Step D table (updated w/ post_crossing) -> output/tables/pe_trial_joint.csv\n")

# ==========================================================================
# Step E — Robustness: fix-corrected windows, win/loss split
# ==========================================================================
cat("\n═══ Step E: robustness ═══\n")
rob_rows <- list()

# E1 — fix-corrected sub-windows (uPE × trial)
for (wn in names(FB_WINDOWS_FIX)) {
  dv <- FB_WINDOWS_FIX[[wn]]$dv
  dat_cc <- d[complete.cases(d[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                   "blink_count_trial", "belief_update_cwc", PE_P)]), ]
  int_f <- paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc"))
  ma <- fit_safe(dv, int_f, dat_cc)
  coef <- extract_coef(ma$fit, iterm(PE_P, "trial_cwc"))
  rob_rows[[length(rob_rows) + 1]] <- data.frame(
    group = "all", window = wn, window_label = FB_WINDOWS_FIX[[wn]]$label,
    pe = PE_P, estimate = coef$estimate, se = coef$se, t = coef$t, p = coef$p,
    n = nrow(dat_cc), stringsAsFactors = FALSE)
}

# E2 — win/loss split (uPE × trial, fb_late).
# NOTE: reward_x is NA throughout the aligned data chain (reward was never
# merged into aligned_eye_latents.csv by 05_align_eye_latents.py), so the
# split is impossible without re-merging; skip and document rather than emit NA rows.
if (all(is.na(d$reward_x))) {
  cat("  E2 win/loss split SKIPPED: reward_x all NA (never merged into aligned CSV; see 研究日志 [问题])\n")
} else {
  for (rw in c(TRUE, FALSE)) {
    sub <- d[d$reward_x == rw, ]
    dv <- "fb_late_prefb_corrected"
    dat_cc <- sub[complete.cases(sub[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                         "blink_count_trial", "belief_update_cwc", PE_P)]), ]
    int_f <- paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc"))
    ma <- fit_safe(dv, int_f, dat_cc)
    coef <- extract_coef(ma$fit, iterm(PE_P, "trial_cwc"))
    rob_rows[[length(rob_rows) + 1]] <- data.frame(
      group = ifelse(rw, "win", "loss"), window = "fb_late",
      window_label = "FB Late (prefb)",
      pe = PE_P, estimate = coef$estimate, se = coef$se, t = coef$t, p = coef$p,
      n = nrow(dat_cc), stringsAsFactors = FALSE)
  }
}

# E3 — crossing-valid subset (uPE × trial, fb_late) for comparability with 发现5
dat_cc <- d_cross[complete.cases(d_cross[, c("fb_late_prefb_corrected", "trial_cwc",
                                             "trial_cwc_sq", "rt_cwc", "blink_count_trial",
                                             "belief_update_cwc", PE_P)]), ]
int_f <- paste(COV, "+ belief_update_cwc +", PE_P, "+", paste0(PE_P, ":trial_cwc"))
ma <- fit_safe("fb_late_prefb_corrected", int_f, dat_cc)
coef <- extract_coef(ma$fit, iterm(PE_P, "trial_cwc"))
rob_rows[[length(rob_rows) + 1]] <- data.frame(
  group = "crossing_valid", window = "fb_late", window_label = "FB Late (prefb)",
  pe = PE_P, estimate = coef$estimate, se = coef$se, t = coef$t, p = coef$p,
  n = nrow(dat_cc), stringsAsFactors = FALSE)

rob <- do.call(rbind, rob_rows)
rob$q_BH <- p.adjust(rob$p, method = "BH")
write.csv(rob, "output/tables/pe_trial_consolidated.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Step E table -> output/tables/pe_trial_consolidated.csv\n")

# ==========================================================================
# Console summary — decision framing
# ==========================================================================
cat("\n══════════════════════════════════════════════════════════════════════\n")
cat("PE × trial interaction summary (uPE family, BH-corrected):\n")
print(screening[screening$pe == "unsigned_pe_cwc",
                c("window_label", "int_beta", "int_t", "int_p", "q_BH", "q_BH_uPE", "n")],
      row.names = FALSE)
cat("\nDecision framing:\n")
late_row <- screening[screening$pe == "unsigned_pe_cwc" & screening$window == "fb_late", ]
if (nrow(late_row)) {
  if (!is.na(late_row$int_p) && late_row$int_p < 0.05) {
    cat("  fb_late uPE × trial interaction SIGNIFICANT → coupling changes across trials;\n")
    cat("  check Step D joint model to separate time vs state.\n")
  } else {
    cat("  fb_late uPE × trial interaction NS → no direct linear time trend in coupling;\n")
    cat("  w/crossing conclusions NOT explained by elapsed trials → theory value supported.\n")
  }
}
cat("══════════════════════════════════════════════════════════════════════\n")
