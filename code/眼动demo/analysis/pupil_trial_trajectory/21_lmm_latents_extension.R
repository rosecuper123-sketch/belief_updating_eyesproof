#
# 21_lmm_latents_extension.R — Import the remaining M3.1 latents into the LMM regressions
#
# Extends 04_lmm_latents.R. 04 only uses 4 latents (w_time, unsigned_pe,
# belief_update, transition_proximity). This script adds one-at-a-time screening
# of the remaining 5 (lr_pos_time, lr_neg_time, signed_pe, alpha_used, delta_w),
# plus theory-motivated combined/substitution/between-subject models.
#
# Key structural fact (verified numerically): within a subject,
#   lr_pos_time = (1-w)*lr_pos1 + w*lr_pos2   =>   lr_pos_time_cwc == b_s * w_time_cwc
# so lr_pos/lr_neg/lr_asymmetry are ~perfectly collinear with w_time WITHIN subject.
# They can only be tested via (a) substitution models (replace w_time) or
# (b) between-subject (_btw) L2 predictors.  See Step D.
#
# User decisions (2026-08-12):
#   - Decision window uses ONLY temporally clean variables (w_time,
#     transition_proximity, p_time, delta_w-with-caveat). Outcome latents
#     (signed_pe, alpha_used, belief_update, unsigned_pe) are tested ONLY in
#     feedback windows. Baseline is a negative control (all screened).
#   - delta_w is a forward difference w[t+1]-w[t]; its 13 NAs are at trial 60
#     (04's "trial 1" comment is wrong). Models with delta_w drop trial 60
#     (N = 763 -> 750).
#
# Input : output/analysis_ready.csv  +  ../alignment/aligned/aligned_eye_latents.csv
# Output: output/tables/latent_corr_matrix.csv, latent_corr_pairs.csv,
#         latent_vif.csv, latent_screening.csv, latent_combined.csv
#         output/figures/latent_corr_heatmap.pdf/png, latent_screening_forest.pdf/png,
#         latent_combined_forest.pdf/png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(lme4)
  library(lmerTest)
  library(performance)
  library(ggplot2)
  library(dplyr)
  library(tidyr)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
dir.create("output/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("output/figures", recursive = TRUE, showWarnings = FALSE)

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ── Load & merge ──────────────────────────────────────────────────────────
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)
cat(sprintf("analysis_ready (include): %d rows, %d subjects\n",
            nrow(d), length(unique(d$subject))))

al <- read.csv("../alignment/aligned/aligned_eye_latents.csv",
               stringsAsFactors = FALSE, encoding = "UTF-8")
al$subject <- factor(al$subject)
d <- merge(d, al[, c("subject", "global_trial_id", "reward_y", "choice_y",
                     "p_time_mean", "L_time_mean", "choice_pred_mean")],
           by = c("subject", "global_trial_id"), all.x = TRUE)
cat(sprintf("After merge with aligned: %d rows, reward_y missing=%d\n",
            nrow(d), sum(is.na(d$reward_y))))

# p_time / L_time within-subject centering (they are not in analysis_ready CWC columns)
d$p_time_cwc <- d$p_time_mean - ave(d$p_time_mean, d$subject, FUN = function(x) mean(x, na.rm = TRUE))
d$L_time_cwc <- d$L_time_mean - ave(d$L_time_mean, d$subject, FUN = function(x) mean(x, na.rm = TRUE))

# LR asymmetry (12_lr_asymmetry_fb_valence.R conventions)
d$lr_asymmetry <- d$lr_pos_time_mean - d$lr_neg_time_mean
d$lr_asymmetry_cwc <- d$lr_pos_time_cwc - d$lr_neg_time_cwc
d$lr_asym_btw <- d$lr_pos_time_btw - d$lr_neg_time_btw

# delta_w models drop trial 60 (forward difference undefined at last trial)
d_now <- subset(d, !is.na(delta_w_mean))

# ── Shared helpers (copied from 04 / 08, not refactored) ─────────────────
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

# Fit an lmer safely: try (1+trial_cwc|subject), fall back to (1|subject)
# if error or singular. Returns list(fit, re_used, singular_flag).
# dv = outcome column; fixed_part = fixed-effects terms WITHOUT "dv ~".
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

extract_coef <- function(m, term) {
  if (is.null(m) || !(term %in% rownames(summary(m)$coefficients))) {
    return(data.frame(estimate = NA_real_, se = NA_real_, df = NA_real_,
                      t = NA_real_, p = NA_real_))
  }
  s <- summary(m)$coefficients[term, ]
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

# ── Window / base-model definitions ───────────────────────────────────────
# BASE_CLEAN: temporally clean latent predictors (decision window, baseline control)
# BASE_FULL : + outcome latents (feedback windows only)
COV <- "trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial"
BASE_CLEAN <- paste(COV, "+ w_time_cwc + transition_proximity_cwc")
BASE_FULL  <- paste(BASE_CLEAN, "+ unsigned_pe_cwc + belief_update_cwc")

ALL5  <- c("lr_pos_time_cwc", "lr_neg_time_cwc", "signed_pe_cwc",
           "alpha_used_cwc", "delta_w_cwc")
CLEAN3 <- c("lr_pos_time_cwc", "lr_neg_time_cwc", "delta_w_cwc")  # decision window

windows <- list(
  baseline = list(dv = "baseline_pupil_mean",        base = BASE_CLEAN, screen = ALL5,
                  label = "Baseline (neg control)"),
  decision = list(dv = "decision_pupil_corrected",   base = BASE_CLEAN, screen = CLEAN3,
                  label = "Decision (clean vars)"),
  fb_early = list(dv = "fb_early_prefb_corrected",   base = BASE_FULL,  screen = ALL5,
                  label = "FB Early"),
  fb_mid   = list(dv = "fb_mid_prefb_corrected",     base = BASE_FULL,  screen = ALL5,
                  label = "FB Mid"),
  fb_late  = list(dv = "fb_late_prefb_corrected",    base = BASE_FULL,  screen = ALL5,
                  label = "FB Late"),
  feedback = list(dv = "feedback_pupil_corrected",   base = BASE_FULL,  screen = ALL5,
                  label = "Feedback (2s)")
)

# ═════════════════════════════════════════════════════════════════════════
# Step A — Collinearity map (Pearson r among CWC latents + p_time + L_time)
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Step A: collinearity map ═══\n")
latent_cwc <- c("w_time_cwc", "lr_pos_time_cwc", "lr_neg_time_cwc",
                "signed_pe_cwc", "unsigned_pe_cwc", "alpha_used_cwc",
                "belief_update_cwc", "transition_proximity_cwc",
                "delta_w_cwc", "p_time_cwc", "L_time_cwc")
cor_vars <- intersect(latent_cwc, names(d))
cc <- d[complete.cases(d[, cor_vars]), ]
cor_mat <- cor(cc[, cor_vars], use = "pairwise.complete.obs")
write.csv(round(cor_mat, 3), "output/tables/latent_corr_matrix.csv", fileEncoding = "UTF-8")

cor_long <- data.frame(
  var1 = character(), var2 = character(), r = numeric(), flag = character()
)
for (i in seq_along(cor_vars)) {
  for (j in seq_along(cor_vars)) {
    if (j > i) {
      r <- cor_mat[i, j]
      flag <- ifelse(abs(r) > 0.7,
                     ifelse(abs(r) > 0.99, "exact_dependence", "high"),
                     "")
      cor_long <- rbind(cor_long, data.frame(var1 = cor_vars[i], var2 = cor_vars[j],
                                             r = round(r, 4), flag = flag))
    }
  }
}
cor_long$pair <- sprintf("%s ~ %s", cor_long$var1, cor_long$var2)
write.csv(cor_long, "output/tables/latent_corr_pairs.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Flagged pairs (|r|>0.7):\n")
print(cor_long[cor_long$flag != "", c("pair", "r", "flag")], row.names = FALSE)

# Heatmap (fallback to base-R if ggplot headless fails)
tryCatch({
  cm <- as.data.frame(cor_mat)
  cm$v1 <- rownames(cm)
  cm <- pivot_longer(cm, cols = -v1, names_to = "v2", values_to = "value")
  g <- ggplot(cm, aes(v1, v2, fill = value)) +
    geom_tile(color = "white") +
    geom_text(aes(label = sprintf("%.2f", value)), size = 2.6) +
    scale_fill_gradient2(low = "steelblue", mid = "white", high = "firebrick",
                         midpoint = 0, limits = c(-1, 1)) +
    theme_bw(base_size = 9) +
    theme(axis.text.x = element_text(angle = 45, hjust = 1)) +
    labs(title = "Within-subject centered M3.1 latent correlations", x = "", y = "")
  ggsave("output/figures/latent_corr_heatmap.pdf", g, width = 9, height = 8)
  ggsave("output/figures/latent_corr_heatmap.png", g, width = 9, height = 8, dpi = 150)
  cat("-> output/figures/latent_corr_heatmap.pdf/png\n")
}, error = function(e) cat("Heatmap skipped:", conditionMessage(e), "\n"))

# ═════════════════════════════════════════════════════════════════════════
# Step B — VIF of all 9 CWC latents together (baseline DV as placeholder lm)
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Step B: VIF of the full latent block ═══\n")
vif_vars <- intersect(c("w_time_cwc", "lr_pos_time_cwc", "lr_neg_time_cwc",
                        "signed_pe_cwc", "unsigned_pe_cwc", "alpha_used_cwc",
                        "belief_update_cwc", "transition_proximity_cwc",
                        "delta_w_cwc"), names(d))
vif_lm <- lm(as.formula(paste("baseline_pupil_mean ~", COV, "+",
                              paste(vif_vars, collapse = " + "))), data = d)
vif_df <- calc_vif(vif_lm)
vif_df$flag <- ifelse(is.infinite(vif_df$vif) | is.na(vif_df$vif), "structural (infinite)",
                      ifelse(vif_df$vif > 10, "high", ""))
vif_df <- vif_df[order(-ifelse(is.infinite(vif_df$vif), 1e9, vif_df$vif)), ]
write.csv(vif_df, "output/tables/latent_vif.csv", row.names = FALSE, fileEncoding = "UTF-8")
print(vif_df, row.names = FALSE)

# ═════════════════════════════════════════════════════════════════════════
# Step C — One-at-a-time additive screening
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Step C: one-at-a-time additive screening ═══\n")
screen_rows <- list()
for (wn in names(windows)) {
  win <- windows[[wn]]
  dv <- win$dv
  for (L in win$screen) {
    # delta_w needs the trial-60-excluded subset; everything else uses full set
    use_data <- if (L == "delta_w_cwc") d_now else d
    base_f <- win$base
    add_f  <- paste(win$base, "+", L)

    dat_cc <- use_data[complete.cases(use_data[, c(dv, "trial_cwc", "trial_cwc_sq",
                                                  "rt_cwc", "blink_count_trial",
                                                  "w_time_cwc", "transition_proximity_cwc",
                                                  "unsigned_pe_cwc", "belief_update_cwc",
                                                  L)]), ]
    n_used <- nrow(dat_cc)

    mb <- fit_safe(dv, base_f, dat_cc)
    ma <- fit_safe(dv, add_f, dat_cc)

    coef <- extract_coef(ma$fit, L)
    delta_r2m <- r2m(ma$fit) - r2m(mb$fit)
    lrt_p <- lrt_pval(mb$fit, ma$fit)

    # VIF of the added term in an lm (fixed-effects-only view)
    add_lm <- tryCatch(lm(as.formula(paste(dv, "~", add_f)), data = dat_cc),
                       error = function(e) NULL)
    vif_L <- if (!is.null(add_lm) && L %in% calc_vif(add_lm)$term)
      calc_vif(add_lm)$vif[calc_vif(add_lm)$term == L] else NA_real_

    collinear <- if (is.infinite(vif_L) || (is.finite(vif_L) && vif_L > 10) ||
                     (!is.null(ma$fit) && isSingular(ma$fit)))
      "collinear-with-w_time" else ""

    screen_rows[[length(screen_rows) + 1]] <- data.frame(
      window = wn, window_label = win$label, dv = dv, latent = L,
      estimate = coef$estimate, se = coef$se, df = coef$df,
      t = coef$t, p = coef$p, q_BH = NA_real_,
      delta_R2m_add = delta_r2m, lrt_p = lrt_p, vif = vif_L,
      collinear_flag = collinear, n = n_used,
      stringsAsFactors = FALSE)
  }
}
screening <- do.call(rbind, screen_rows)
screening$q_BH <- p.adjust(screening$p, method = "BH")
write.csv(screening, "output/tables/latent_screening.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat(sprintf("Screening: %d model fits (%d rows in table)\n", nrow(screening), nrow(screening)))
cat("\n--- Screening summary (p<.10 raw shown) ---\n")
sig <- screening[!is.na(screening$p) & screening$p < 0.10, ]
if (nrow(sig)) print(sig[, c("window", "latent", "estimate", "t", "p", "q_BH", "delta_R2m_add", "n")],
                     row.names = FALSE)
cat("Full table: output/tables/latent_screening.csv\n")

# ═════════════════════════════════════════════════════════════════════════
# Step D — Theory-motivated combined / substitution / between-subject models
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Step D: combined / substitution / between-subject models ═══\n")
combined_rows <- list()
add_row <- function(window, dv, model, term, base_f, add_f, data, term_of_interest) {
  mb <- fit_safe(dv, base_f, data)
  ma <- fit_safe(dv, add_f, data)
  coef <- extract_coef(ma$fit, term_of_interest)
  vif_t <- tryCatch({
    v <- calc_vif(lm(as.formula(paste(dv, "~", add_f)), data = data))
    v$vif[v$term == term_of_interest]
  }, error = function(e) NA_real_)
  collinear <- if (is.infinite(vif_t) || (is.finite(vif_t) && vif_t > 10) ||
                   (!is.null(ma$fit) && isSingular(ma$fit))) "collinear" else ""
  data.frame(window = window, dv = dv, model = model, term = term_of_interest,
             estimate = coef$estimate, se = coef$se, df = coef$df,
             t = coef$t, p = coef$p, q_BH = NA_real_,
             delta_R2m_add = r2m(ma$fit) - r2m(mb$fit),
             lrt_p = lrt_pval(mb$fit, ma$fit), vif = vif_t,
             collinear_flag = collinear, n = nrow(data),
             stringsAsFactors = FALSE)
}

# ── Decision window: substitution + gate-delta models ─────────────────────
dec <- windows$decision
dv_dec <- dec$dv
# m_sub_asym: replace w_time_cwc with lr_asymmetry_cwc
sub_asym_base <- gsub("w_time_cwc", "lr_asymmetry_cwc", dec$base)
combined_rows[[length(combined_rows) + 1]] <-
  add_row("decision", dv_dec, "m_sub_asym", "lr_asymmetry_cwc",
          dec$base, sub_asym_base, d, "lr_asymmetry_cwc")
# m_sub_p: replace w_time_cwc with p_time_cwc
sub_p_base <- gsub("w_time_cwc", "p_time_cwc", dec$base)
combined_rows[[length(combined_rows) + 1]] <-
  add_row("decision", dv_dec, "m_sub_p", "p_time_cwc",
          dec$base, sub_p_base, d, "p_time_cwc")
# m_add_deltaW: + delta_w_cwc (trial-60 excluded)
combined_rows[[length(combined_rows) + 1]] <-
  add_row("decision", dv_dec, "m_add_deltaW", "delta_w_cwc",
          dec$base, paste(dec$base, "+ delta_w_cwc"), d_now, "delta_w_cwc")

# ── Feedback windows: belief_update decomposition + delta_w + L2 ─────────
for (wn in c("fb_early", "fb_mid", "fb_late", "feedback")) {
  win <- windows[[wn]]
  dv <- win$dv
  base_f <- win$base
  dat <- d[complete.cases(d[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                "blink_count_trial", "w_time_cwc",
                                "transition_proximity_cwc", "unsigned_pe_cwc",
                                "belief_update_cwc", "signed_pe_cwc",
                                "alpha_used_cwc", "delta_w_cwc")]), ]

  # m_add_pe_alpha: + signed_pe_cwc + alpha_used_cwc (VIF check first)
  add_f <- paste(base_f, "+ signed_pe_cwc + alpha_used_cwc")
  vif_check <- tryCatch(calc_vif(lm(as.formula(paste(dv, "~", add_f)), data = dat)),
                        error = function(e) NULL)
  if (!is.null(vif_check)) {
    v_sp <- if ("signed_pe_cwc" %in% vif_check$term) vif_check$vif[vif_check$term == "signed_pe_cwc"] else NA
    v_au <- if ("alpha_used_cwc" %in% vif_check$term) vif_check$vif[vif_check$term == "alpha_used_cwc"] else NA
  } else { v_sp <- NA; v_au <- NA }

  if ((is.finite(v_sp) && v_sp > 5) || (is.finite(v_au) && v_au > 5) || is.na(v_sp) || is.na(v_au)) {
    cat(sprintf("  %s: pe/alpha VIF>5 or NA (VIF pe=%.1f alpha=%.1f) -> single adds\n",
                wn, v_sp, v_au))
    combined_rows[[length(combined_rows) + 1]] <-
      add_row(wn, dv, "m_add_signed_pe", "signed_pe_cwc", base_f,
              paste(base_f, "+ signed_pe_cwc"), dat, "signed_pe_cwc")
    combined_rows[[length(combined_rows) + 1]] <-
      add_row(wn, dv, "m_add_alpha_used", "alpha_used_cwc", base_f,
              paste(base_f, "+ alpha_used_cwc"), dat, "alpha_used_cwc")
  } else {
    combined_rows[[length(combined_rows) + 1]] <-
      add_row(wn, dv, "m_add_pe_alpha", "signed_pe_cwc", base_f, add_f, dat, "signed_pe_cwc")
    combined_rows[[length(combined_rows) + 1]] <-
      add_row(wn, dv, "m_add_pe_alpha", "alpha_used_cwc", base_f, add_f, dat, "alpha_used_cwc")
  }

  # m_add_deltaW
  dat_now <- d_now[complete.cases(d_now[, c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc",
                                            "blink_count_trial", "w_time_cwc",
                                            "transition_proximity_cwc", "unsigned_pe_cwc",
                                            "belief_update_cwc", "delta_w_cwc")]), ]
  combined_rows[[length(combined_rows) + 1]] <-
    add_row(wn, dv, "m_add_deltaW", "delta_w_cwc", base_f,
            paste(base_f, "+ delta_w_cwc"), dat_now, "delta_w_cwc")

  # Between-subject L2: + lr_pos_time_btw + lr_neg_time_btw + lr_asym_btw
  btw_f <- paste(base_f, "+ lr_pos_time_btw + lr_neg_time_btw")
  combined_rows[[length(combined_rows) + 1]] <-
    add_row(wn, dv, "m_add_L2_btw", "lr_pos_time_btw", base_f, btw_f,
            dat, "lr_pos_time_btw")
  combined_rows[[length(combined_rows) + 1]] <-
    add_row(wn, dv, "m_add_L2_btw", "lr_neg_time_btw", base_f, btw_f,
            dat, "lr_neg_time_btw")

  # Valence sensitivity: refit m_add_pe_alpha on win/loss subsets
  for (rv in c(0, 1)) {
    sub_d <- dat[dat$reward_y == rv, ]
    if (nrow(sub_d) > 50) {
      sub_f <- paste(base_f, "+ signed_pe_cwc + alpha_used_cwc")
      r <- add_row(wn, dv, sprintf("m_add_pe_alpha_%s", if (rv) "win" else "loss"),
                   "signed_pe_cwc", base_f, sub_f, sub_d, "signed_pe_cwc")
      r$model <- sprintf("m_add_pe_alpha_%s", if (rv) "win" else "loss")
      combined_rows[[length(combined_rows) + 1]] <- r
    }
  }
}

combined <- do.call(rbind, combined_rows)
combined$q_BH <- p.adjust(combined$p, method = "BH")
write.csv(combined, "output/tables/latent_combined.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("\n--- Combined model results (p<.10 raw shown) ---\n")
sigc <- combined[!is.na(combined$p) & combined$p < 0.10, ]
if (nrow(sigc)) print(sigc[, c("window", "model", "term", "estimate", "t", "p",
                               "q_BH", "delta_R2m_add", "vif", "n")], row.names = FALSE)
cat("Full table: output/tables/latent_combined.csv\n")

# ═════════════════════════════════════════════════════════════════════════
# Step E — Forest plots
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Step E: forest plots ═══\n")

tryCatch({
  sf <- screening
  sf$ci_low <- sf$estimate - 1.96 * sf$se
  sf$ci_high <- sf$estimate + 1.96 * sf$se
  sf <- sf[complete.cases(sf[, c("estimate", "se")]), ]
  sf$latent_lab <- gsub("_cwc$", "", sf$latent)
  sf$window_lab <- factor(sf$window_label, levels = unique(sf$window_label))
  g1 <- ggplot(sf, aes(x = estimate, y = latent_lab)) +
    geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
    geom_point(aes(color = q_BH < 0.05), size = 2.2) +
    geom_errorbar(aes(xmin = ci_low, xmax = ci_high), width = 0.3) +
    facet_wrap(~ window_lab, ncol = 2, scales = "free_x") +
    scale_color_manual(values = c("FALSE" = "grey50", "TRUE" = "firebrick"),
                       guide = "none") +
    labs(x = "Added-latent estimate (95% CI)", y = "",
         title = "Screening: each remaining latent added to base model",
         subtitle = "red = q_BH < 0.05; lr_pos/lr_neg collinear with w_time (see VIF)") +
    theme_bw(base_size = 10)
  ggsave("output/figures/latent_screening_forest.pdf", g1, width = 10, height = 8)
  ggsave("output/figures/latent_screening_forest.png", g1, width = 10, height = 8, dpi = 150)
  cat("-> output/figures/latent_screening_forest.pdf/png\n")
}, error = function(e) cat("Screening forest skipped:", conditionMessage(e), "\n"))

tryCatch({
  cf <- combined[complete.cases(combined[, c("estimate", "se")]), ]
  cf$ci_low <- cf$estimate - 1.96 * cf$se
  cf$ci_high <- cf$estimate + 1.96 * cf$se
  cf$term_lab <- gsub("_cwc$|_btw$", "", cf$term)
  cf$model_lab <- factor(cf$model, levels = unique(cf$model))
  g2 <- ggplot(cf, aes(x = estimate, y = model_lab)) +
    geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
    geom_point(aes(color = q_BH < 0.05), size = 2.2) +
    geom_errorbar(aes(xmin = ci_low, xmax = ci_high), width = 0.3) +
    facet_wrap(~ window, ncol = 2, scales = "free_x") +
    scale_color_manual(values = c("FALSE" = "grey50", "TRUE" = "firebrick"), guide = "none") +
    labs(x = "Estimate (95% CI)", y = "",
         title = "Combined / substitution / between-subject models") +
    theme_bw(base_size = 10)
  ggsave("output/figures/latent_combined_forest.pdf", g2, width = 10, height = 9)
  ggsave("output/figures/latent_combined_forest.png", g2, width = 10, height = 9, dpi = 150)
  cat("-> output/figures/latent_combined_forest.pdf/png\n")
}, error = function(e) cat("Combined forest skipped:", conditionMessage(e), "\n"))

# ═════════════════════════════════════════════════════════════════════════
# Console summary
# ═════════════════════════════════════════════════════════════════════════
cat("\n\n========== 21_lmm_latents_extension.R SUMMARY ==========\n")
cat(sprintf("Sample: %d valid trials, %d subjects (S11, S22-S33)\n",
            nrow(d), length(unique(d$subject))))
cat(sprintf("delta_w models: %d trials (trial 60 dropped)\n", nrow(d_now)))
cat("\nScreening — all window x latent (BH-corrected):\n")
print(screening[, c("window", "latent", "estimate", "se", "t", "p", "q_BH",
                    "delta_R2m_add", "vif", "collinear_flag")], row.names = FALSE)
cat("\nCombined models:\n")
print(combined[, c("window", "model", "term", "estimate", "t", "p", "q_BH",
                   "delta_R2m_add")], row.names = FALSE)
cat("\nOutputs:\n")
cat("  output/tables/latent_corr_matrix.csv / latent_corr_pairs.csv\n")
cat("  output/tables/latent_vif.csv\n")
cat("  output/tables/latent_screening.csv\n")
cat("  output/tables/latent_combined.csv\n")
cat("  output/figures/latent_corr_heatmap.pdf/png\n")
cat("  output/figures/latent_screening_forest.pdf/png\n")
cat("  output/figures/latent_combined_forest.pdf/png\n")
cat("\n=== 21 done ===\n")
