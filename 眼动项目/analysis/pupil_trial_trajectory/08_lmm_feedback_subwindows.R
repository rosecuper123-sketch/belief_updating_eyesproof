#
# 08_lmm_feedback_subwindows.R — Feedback sub-window LMM + GAMM analysis
#
# Supersedes the feedback window portion of 03_lmm_trajectory.R and 04_lmm_latents.R.
# Analyzes three temporally-separated sub-windows within the 2s feedback epoch:
#   fb_early  [0-500ms]   — PE/surprise-driven
#   fb_mid    [500-1500ms] — belief updating, peak dilation
#   fb_late   [1500-2000ms] — recovery/resolution
#
# Input:  output/analysis_ready.csv
# Output: output/figures/fb_sub_*.pdf, output/tables/fb_sub_*.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)
library(mgcv)
library(ggplot2)
library(dplyr)
library(tidyr)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

# ── Load & prep ──────────────────────────────────────────────────────────
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "all_windows_valid", "trial_valid",
              "baseline_valid", "decision_valid", "feedback_valid",
              "fb_early_valid", "fb_mid_valid", "fb_late_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)

cat(sprintf("Data: %d rows, %d subjects\n", nrow(df), length(unique(df$subject))))

# Sub-window DVs (RAW, not CWC — LMM random intercept handles between-subject variance)
SUBWINDOWS <- list(
  fb_early = list(var = "fb_early_fix_corrected", label = "Early (0-500ms)"),
  fb_mid   = list(var = "fb_mid_fix_corrected",   label = "Mid (500-1500ms)"),
  fb_late  = list(var = "fb_late_fix_corrected",  label = "Late (1500-2000ms)")
)

# GAMM uses the same raw DVs as LMM

# ── LMM fitting function ─────────────────────────────────────────────────
fit_models <- function(data, dv, window_label) {
  cat(sprintf("\n===== %s =====\n", window_label))

  model_vars <- c(dv, "trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
                  "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
                  "transition_proximity_cwc")
  df_cc <- data[complete.cases(data[, model_vars]), ]
  cat(sprintf("Complete cases for %s: %d\n", window_label, nrow(df_cc)))

  f <- as.formula
  lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

  # Determine random effects: try random slope first, fall back to intercept-only
  re_str <- "1 + trial_cwc"
  re_formula <- "(1 + trial_cwc | subject)"

  # M0: intercept only
  m0_slope <- tryCatch(
    lmer(f(paste(dv, "~ 1 +", re_formula)), data = df_cc, REML = FALSE, control = lmer_opt),
    error = function(e) NULL
  )
  if (is.null(m0_slope) || isSingular(m0_slope)) {
    re_formula <- "(1 | subject)"
    re_str <- "1"
    cat("  (Using random intercept only — random slope singular)\n")
  }
  use_re <- re_formula

  m0 <- lmer(f(paste(dv, "~ 1 +", use_re)), data = df_cc, REML = FALSE, control = lmer_opt)
  cat(sprintf("  M0 (intercept): AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m0), r2(m0)$R2_marginal, r2(m0)$R2_conditional))

  # M1_linear: trial + RT + blinks
  m1l <- lmer(f(paste(dv, "~ 1 + trial_cwc + rt_cwc + blink_count_trial +", use_re)),
              data = df_cc, REML = FALSE, control = lmer_opt)
  cat(sprintf("  M1_linear: AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m1l), r2(m1l)$R2_marginal, r2(m1l)$R2_conditional))

  # M1_quad: + quadratic trial
  m1q <- lmer(f(paste(dv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +", use_re)),
              data = df_cc, REML = FALSE, control = lmer_opt)
  cat(sprintf("  M1_quad: AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m1q), r2(m1q)$R2_marginal, r2(m1q)$R2_conditional))

  # M2_full: + M3.1 latents
  m2 <- lmer(f(paste(dv, "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                     "w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +",
                     use_re)),
             data = df_cc, REML = FALSE, control = lmer_opt)
  cat(sprintf("  M2_full: AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m2), r2(m2)$R2_marginal, r2(m2)$R2_conditional))

  # LRT: M1_quad vs M2_full
  lrt <- anova(m1q, m2)
  cat(sprintf("  LRT(M1_quad vs M2_full): chi2=%.2f, df=%d, p=%.4f, dR2m=%.4f\n",
              lrt$Chisq[2], lrt$`Chi Df`[2], lrt$`Pr(>Chisq)`[2],
              r2(m2)$R2_marginal - r2(m1q)$R2_marginal))

  # Singularity check
  if (isSingular(m2)) cat("  [WARN] M2_full is singular fit\n")

  list(m0 = m0, m1l = m1l, m1q = m1q, m2 = m2, data = df_cc, re_formula = use_re)
}

# ── Run models for all sub-windows ────────────────────────────────────────
df_main <- subset(df, analysis_include == TRUE)
results <- list()

for (sw_name in names(SUBWINDOWS)) {
  sw <- SUBWINDOWS[[sw_name]]
  results[[sw_name]] <- fit_models(df_main, sw$var, sw$label)
}

# ── Extract fixed effects table ──────────────────────────────────────────
extract_fixef_table <- function(model_list, window_label) {
  m2 <- model_list$m2
  coefs <- as.data.frame(summary(m2)$coefficients)
  coefs$term <- rownames(coefs)
  rownames(coefs) <- NULL
  coefs$window <- window_label
  # lmerTest output: cols 1-5 are Estimate, Std. Error, df, t value, Pr(>|t|)
  # Rename them for consistent downstream access
  names(coefs)[1:5] <- c("Estimate", "SE", "df", "t", "p")
  coefs <- coefs[, c("window", "term", "Estimate", "SE", "df", "t", "p")]
  coefs
}

all_coefs <- do.call(rbind, lapply(names(results), function(nm) {
  extract_fixef_table(results[[nm]], SUBWINDOWS[[nm]]$label)
}))

write.csv(all_coefs, "output/tables/fb_sub_lmm_results.csv", row.names = FALSE)
cat("\n-> output/tables/fb_sub_lmm_results.csv\n")

# ── Forest plot: 3 sub-windows side by side ──────────────────────────────
cat("\nGenerating forest plot (base R version)...\n")

plot_terms <- c("trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial",
                "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
                "transition_proximity_cwc")
term_labels <- c("Trial (linear)", "Trial (quadratic)", "RT", "Blink count",
                 "w_time (strategy)", "Unsigned PE", "Belief update",
                 "Transition proximity")

forest_df <- all_coefs[all_coefs$term %in% plot_terms, ]
forest_df$term_label <- factor(forest_df$term, levels = rev(plot_terms), labels = rev(term_labels))
forest_df$window_factor <- factor(forest_df$window, levels = sapply(SUBWINDOWS, `[[`, "label"))

forest_df$ci_low <- forest_df$Estimate - 1.96 * forest_df$SE
forest_df$ci_high <- forest_df$Estimate + 1.96 * forest_df$SE
forest_df$sig <- ifelse(forest_df$p < 0.001, "***",
                 ifelse(forest_df$p < 0.01, "**",
                 ifelse(forest_df$p < 0.05, "*",
                 ifelse(forest_df$p < 0.10, ".", ""))))

# Base R forest plot (avoids ggplot segfault on headless R)
colors <- c("#E41A1C", "#377EB8", "#4DAF4A")  # Set1 first three
names(colors) <- levels(forest_df$window_factor)

pdf("output/figures/fb_sub_forest.pdf", width = 11, height = 7)
par(mar = c(5, 10, 4, 2))
xlim <- range(c(forest_df$ci_low, forest_df$ci_high), na.rm = TRUE)
xlim <- c(min(xlim, -max(abs(xlim))), max(xlim, max(abs(xlim))))

plot(0, type = "n", xlim = xlim, ylim = c(0.5, length(term_labels) + 0.5),
     xlab = "Fixed effect estimate ± 95% CI (a.u.)", ylab = "",
     yaxt = "n", main = "Feedback sub-windows: M2_full fixed effects")
abline(v = 0, lty = 2, col = "grey50")
axis(2, at = seq_along(term_labels), labels = rev(term_labels), las = 2, cex.axis = 0.9)

# Plot each sub-window with offset
windows <- levels(forest_df$window_factor)
n_win <- length(windows)
dodge_width <- 0.25
for (i in seq_along(windows)) {
  sub <- forest_df[forest_df$window_factor == windows[i], ]
  y_pos <- seq_along(term_labels) + (i - (n_win + 1) / 2) * dodge_width
  y_pos_map <- setNames(y_pos, rev(levels(forest_df$term_label)))
  sub_y <- y_pos_map[as.character(sub$term_label)]
  points(sub$Estimate, sub_y, pch = 16, col = colors[i], cex = 1.2)
  arrows(sub$ci_low, sub_y, sub$ci_high, sub_y,
         angle = 90, code = 3, length = 0.03, col = colors[i])
  # Add significance markers
  sig_idx <- which(sub$sig != "")
  if (length(sig_idx) > 0) {
    text(sub$Estimate[sig_idx], sub_y[sig_idx] + 0.12,
         labels = sub$sig[sig_idx], cex = 0.7, col = colors[i])
  }
}
legend("bottomright", legend = windows, col = colors, pch = 16, bty = "n", cex = 0.9)
dev.off()
cat("-> output/figures/fb_sub_forest.pdf\n")

# ── Model comparison summary table ───────────────────────────────────────
cat("\n===== MODEL COMPARISON =====\n")
comp_rows <- data.frame()
for (sw_name in names(results)) {
  r <- results[[sw_name]]
  sw_label <- SUBWINDOWS[[sw_name]]$label
  for (mname in c("m0", "m1l", "m1q", "m2")) {
    m <- r[[mname]]
    r2v <- r2(m)
    comp_rows <- rbind(comp_rows, data.frame(
      window = sw_label,
      model = mname,
      AIC = AIC(m),
      BIC = BIC(m),
      R2m = r2v$R2_marginal,
      R2c = r2v$R2_conditional,
      n = nobs(m),
      stringsAsFactors = FALSE
    ))
  }
}
print(comp_rows, digits = 4)
write.csv(comp_rows, "output/tables/fb_sub_model_comparison.csv", row.names = FALSE)

# ── Key hypothesis tests ─────────────────────────────────────────────────
cat("\n===== HYPOTHESIS TESTS =====\n")
cat("\nH1: Early window — unsigned_pe_cwc positive? (PE → early pupil dilation)\n")
for (sw_name in c("fb_early", "fb_mid", "fb_late")) {
  cf <- all_coefs[all_coefs$term == "unsigned_pe_cwc" & grepl(SUBWINDOWS[[sw_name]]$label, all_coefs$window), ]
  if (nrow(cf) > 0) {
    cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
                sw_name, cf$Estimate, cf$t, cf$p))
  }
}

cat("\nH2: Mid window — belief_update_cwc strongest?\n")
for (sw_name in c("fb_early", "fb_mid", "fb_late")) {
  cf <- all_coefs[all_coefs$term == "belief_update_cwc" & grepl(SUBWINDOWS[[sw_name]]$label, all_coefs$window), ]
  if (nrow(cf) > 0) {
    cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
                sw_name, cf$Estimate, cf$t, cf$p))
  }
}

cat("\nH3: w_time — does strategy weight affect later processing?\n")
for (sw_name in c("fb_early", "fb_mid", "fb_late")) {
  cf <- all_coefs[all_coefs$term == "w_time_cwc" & grepl(SUBWINDOWS[[sw_name]]$label, all_coefs$window), ]
  if (nrow(cf) > 0) {
    cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
                sw_name, cf$Estimate, cf$t, cf$p))
  }
}

# ══════════════════════════════════════════════════════════════════════════
# GAMM VALIDATION
# ══════════════════════════════════════════════════════════════════════════
cat("\n\n===== GAMM VALIDATION =====\n")

for (sw_name in names(SUBWINDOWS)) {
  sw <- SUBWINDOWS[[sw_name]]
  dv <- sw$var

  df_gamm <- df_main[complete.cases(df_main[, c(dv, "trial_in_block", "rt_ms",
                                                  "blink_count_trial", "subject")]), ]
  cat(sprintf("\nGAMM: %s (%s), n=%d\n", sw_name, dv, nrow(df_gamm)))

  f_gamm <- as.formula(paste(dv, "~ s(trial_in_block, k=10) + s(rt_ms, k=5) + blink_count_trial +",
                              "s(trial_in_block, subject, bs=\"fs\", k=6)"))
  m_gamm <- bam(f_gamm, data = df_gamm, method = "fREML", discrete = TRUE)

  sm <- summary(m_gamm)
  cat(sprintf("  AIC=%.1f, deviance explained=%.1f%%\n",
              AIC(m_gamm), sm$dev.expl * 100))
  cat("  Smooth terms:\n")
  print(sm$s.table, digits = 4)

  # Diagnostic plots
  pdf(sprintf("output/figures/fb_sub_gamm_diag_%s.pdf", sw_name), width = 10, height = 8)
  gam.check(m_gamm, old.style = FALSE)
  dev.off()
  cat(sprintf("  -> output/figures/fb_sub_gamm_diag_%s.pdf\n", sw_name))
}

# GAMM smooth trajectories
pdf("output/figures/fb_sub_gamm_smooth.pdf", width = 14, height = 5)
par(mfrow = c(1, 3))
for (sw_name in names(SUBWINDOWS)) {
  sw <- SUBWINDOWS[[sw_name]]
  dv <- sw$var
  df_gamm <- df_main[complete.cases(df_main[, c(dv, "trial_in_block", "rt_ms",
                                                  "blink_count_trial", "subject")]), ]
  m_gamm <- bam(as.formula(paste(dv, "~ s(trial_in_block, k=10) + s(rt_ms, k=5) + blink_count_trial +",
                                  "s(trial_in_block, subject, bs=\"fs\", k=6)")),
                data = df_gamm, method = "fREML", discrete = TRUE)
  plot(m_gamm, select = 1, shade = TRUE, shade.col = rgb(0.27, 0.51, 0.71, 0.2),
       main = sw$label, xlab = "Trial in block",
       ylab = "Partial effect on pupil (a.u.)", rug = FALSE)
}
dev.off()
cat("\n-> output/figures/fb_sub_gamm_smooth.pdf\n")

# ══════════════════════════════════════════════════════════════════════════
# SENSITIVITY: fixation-corrected vs pre-fb corrected
# ══════════════════════════════════════════════════════════════════════════
cat("\n\n===== SENSITIVITY: Correction method comparison =====\n")

PREFB_SUBWINDOWS <- list(
  fb_early = list(var = "fb_early_prefb_corrected", label = "Early prefb-corrected"),
  fb_mid   = list(var = "fb_mid_prefb_corrected",   label = "Mid prefb-corrected"),
  fb_late  = list(var = "fb_late_prefb_corrected",  label = "Late prefb-corrected")
)

for (sw_name in names(PREFB_SUBWINDOWS)) {
  sw <- PREFB_SUBWINDOWS[[sw_name]]
  dv <- sw$var

  df_cc <- df_main[complete.cases(df_main[, c(dv, "trial_cwc", "trial_cwc_sq",
                                                "rt_cwc", "blink_count_trial",
                                                "w_time_cwc")]), ]
  m_prefb <- tryCatch(
    lmer(as.formula(paste(dv,
        "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + w_time_cwc +",
        "unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc +",
        "(1 + trial_cwc | subject)")),
        data = df_cc, REML = FALSE,
        control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))),
    error = function(e) NULL
  )

  if (!is.null(m_prefb)) {
    coefs <- summary(m_prefb)$coefficients
    cat(sprintf("\n%s:\n", sw$label))
    for (rn in rownames(coefs)) {
      if (rn %in% c("w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
                     "transition_proximity_cwc")) {
        cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
                    rn, coefs[rn, "Estimate"], coefs[rn, "t value"],
                    coefs[rn, "Pr(>|t|)"]))
      }
    }
  } else {
    cat(sprintf("\n%s: Model failed to converge\n", sw$label))
  }
}

# ══════════════════════════════════════════════════════════════════════════
# SENSITIVITY: Compare with original 2s feedback window
# ══════════════════════════════════════════════════════════════════════════
cat("\n\n===== SENSITIVITY: Original 2s feedback window (reference) =====\n")

df_orig <- df_main[complete.cases(df_main[, c("feedback_pupil_corrected", "trial_cwc",
                                               "trial_cwc_sq", "rt_cwc",
                                               "blink_count_trial", "w_time_cwc",
                                               "unsigned_pe_cwc", "belief_update_cwc",
                                               "transition_proximity_cwc")]), ]

m_orig_full <- lmer(feedback_pupil_corrected ~ 1 + trial_cwc + trial_cwc_sq +
                    rt_cwc + blink_count_trial + w_time_cwc + unsigned_pe_cwc +
                    belief_update_cwc + transition_proximity_cwc +
                    (1 + trial_cwc | subject),
                    data = df_orig, REML = FALSE,
                    control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))

coefs_orig <- as.data.frame(summary(m_orig_full)$coefficients)
cat(sprintf("  n=%d, AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
            nobs(m_orig_full), AIC(m_orig_full),
            r2(m_orig_full)$R2_marginal, r2(m_orig_full)$R2_conditional))
for (rn in c("w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc", "transition_proximity_cwc")) {
  cat(sprintf("  %s: beta=%.2f, t=%.2f, p=%.4f\n",
              rn, coefs_orig[rn, "Estimate"], coefs_orig[rn, 4], coefs_orig[rn, 5]))
}

# ══════════════════════════════════════════════════════════════════════════
# FINAL SUMMARY
# ══════════════════════════════════════════════════════════════════════════
cat("\n\n========================================\n")
cat("FEEDBACK SUB-WINDOW ANALYSIS COMPLETE\n")
cat("========================================\n")
cat("Output files:\n")
cat("  output/tables/fb_sub_lmm_results.csv\n")
cat("  output/tables/fb_sub_model_comparison.csv\n")
cat("  output/figures/fb_sub_forest.pdf\n")
cat("  output/figures/fb_sub_gamm_smooth.pdf\n")
cat("  output/figures/fb_sub_gamm_diag_*.pdf\n")
cat("\nKey questions to answer:\n")
cat("  1. Which sub-window shows strongest PE effect (unsigned_pe_cwc)?\n")
cat("  2. Does belief_update_cwc emerge in mid window?\n")
cat("  3. Are sub-window effects stronger than original 2s aggregate?\n")
cat("  4. Does correction method (fix vs pre-fb) matter?\n")
