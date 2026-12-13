#
# 03_lmm_trajectory.R — LMM for trial-level pupil trajectories (pure time effects)
#
# Models for each window:
#   M0:   pupil ~ 1 + (1 | subject)
#   M1_linear: + trial_cwc + rt_cwc + blink_count + (1 + trial_cwc | subject)
#   M1_quad:   + trial_cwc + trial_cwc_sq + rt_cwc + blink_count + (1 + trial_cwc | subject)
#
# Input:  output/analysis_ready.csv
# Output: output/tables/lmm_trajectory_results.csv
#         output/figures/lmm_trajectory_*.pdf
#

# ---- Setup (MUST be before library calls) ----
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)
library(ggplot2)
library(dplyr)
library(tidyr)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "all_windows_valid", "trial_valid",
              "baseline_valid", "decision_valid", "feedback_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df <- subset(df, analysis_include == TRUE)

cat(sprintf("Data: %d rows, %d subjects\n", nrow(df), length(unique(df$subject))))

# ---- Model specification ----
pupil_windows <- list(
  baseline  = list(var = "baseline_pupil_mean",      label = "Baseline pupil (raw)"),
  decision  = list(var = "decision_pupil_corrected",  label = "Decision pupil (corrected)"),
  feedback  = list(var = "feedback_pupil_corrected",  label = "Feedback pupil (corrected)")
)

# ---- Fit models ----
all_results <- list()

for (win_name in names(pupil_windows)) {
  win <- pupil_windows[[win_name]]
  dv <- win$var
  cat(sprintf("\n========================================\n"))
  cat(sprintf("Window: %s (%s)\n", win_name, dv))
  cat(sprintf("========================================\n"))

  # M0: intercept only
  cat("  M0 (intercept only)...\n")
  m0 <- lmer(as.formula(paste(dv, "~ 1 + (1 | subject)")),
             data = df, REML = FALSE)
  cat(sprintf("    AIC=%.1f, BIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m0), BIC(m0),
              r2_nakagawa(m0)$R2_marginal, r2_nakagawa(m0)$R2_conditional))

  # M1_linear
  cat("  M1_linear...\n")
  f_lin <- as.formula(paste(dv,
      "~ 1 + trial_cwc + rt_cwc + blink_count_trial + (1 + trial_cwc | subject)"))
  m1_lin <- tryCatch(
    lmer(f_lin, data = df, REML = FALSE,
         control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))),
    error = function(e) {
      cat(sprintf("    WARNING: M1_linear failed: %s\n", e$message))
      cat("    Falling back to (1 | subject) random effects only\n")
      lmer(as.formula(paste(dv,
          "~ 1 + trial_cwc + rt_cwc + blink_count_trial + (1 | subject)")),
          data = df, REML = FALSE)
    }
  )
  cat(sprintf("    AIC=%.1f, BIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m1_lin), BIC(m1_lin),
              r2_nakagawa(m1_lin)$R2_marginal, r2_nakagawa(m1_lin)$R2_conditional))

  # M1_quad
  cat("  M1_quad...\n")
  f_quad <- as.formula(paste(dv,
      "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + (1 + trial_cwc | subject)"))
  m1_quad <- tryCatch(
    lmer(f_quad, data = df, REML = FALSE,
         control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))),
    error = function(e) {
      cat(sprintf("    WARNING: M1_quad failed: %s\n", e$message))
      cat("    Falling back to (1 | subject) random effects only\n")
      lmer(as.formula(paste(dv,
          "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + (1 | subject)")),
          data = df, REML = FALSE)
    }
  )
  cat(sprintf("    AIC=%.1f, BIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m1_quad), BIC(m1_quad),
              r2_nakagawa(m1_quad)$R2_marginal, r2_nakagawa(m1_quad)$R2_conditional))

  # Likelihood ratio tests
  cat("\n  Likelihood ratio tests:\n")
  lrt_lin <- anova(m0, m1_lin)
  cat(sprintf("    M0 vs M1_linear: χ²(%.0f)=%.2f, p=%.4f\n",
              lrt_lin[2, "Chi Df"], lrt_lin[2, "Chisq"], lrt_lin[2, "Pr(>Chisq)"]))
  if (!inherits(m1_lin, "try-error") && !inherits(m1_quad, "try-error")) {
    lrt_quad <- anova(m1_lin, m1_quad)
    cat(sprintf("    M1_linear vs M1_quad: χ²(%.0f)=%.2f, p=%.4f\n",
                lrt_quad[2, "Chi Df"], lrt_quad[2, "Chisq"],
                lrt_quad[2, "Pr(>Chisq)"]))
  }

  # Extract fixed effects from best model
  best <- m1_quad
  best_name <- "M1_quad"

  coefs <- summary(best)$coefficients
  coef_df <- data.frame(
    window = win_name,
    model = best_name,
    term = rownames(coefs),
    estimate = coefs[, "Estimate"],
    se = coefs[, "Std. Error"],
    df = coefs[, "df"],
    t = coefs[, "t value"],
    p = coefs[, "Pr(>|t|)"],
    stringsAsFactors = FALSE
  )
  rownames(coef_df) <- NULL

  # Add 95% CI
  coef_df$ci_lower <- coef_df$estimate - 1.96 * coef_df$se
  coef_df$ci_upper <- coef_df$estimate + 1.96 * coef_df$se

  all_results[[win_name]] <- list(
    m0 = m0, m1_lin = m1_lin, m1_quad = m1_quad,
    coef_df = coef_df,
    best = best, best_name = best_name,
    r2m = r2_nakagawa(best)$R2_marginal,
    r2c = r2_nakagawa(best)$R2_conditional
  )
}

# ---- Combine results ----
results_df <- do.call(rbind, lapply(all_results, function(x) x$coef_df))
write.csv(results_df, "output/tables/lmm_trajectory_results.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/lmm_trajectory_results.csv\n")

# ---- Forest plot of fixed effects ----
cat("\nGenerating forest plot...\n")

# Filter to key terms (exclude intercept)
key_terms <- c("trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial")
forest_df <- subset(results_df, term %in% key_terms)
forest_df$window_label <- factor(forest_df$window,
  levels = c("baseline", "decision", "feedback"),
  labels = c("Baseline", "Decision", "Feedback"))
forest_df$term_label <- factor(forest_df$term,
  levels = c("trial_cwc", "trial_cwc_sq", "rt_cwc", "blink_count_trial"),
  labels = c("Trial (linear)", "Trial (quadratic)", "RT (centered)", "Blink count"))

g_forest <- ggplot(forest_df, aes(x = estimate, y = term_label, color = window_label)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_point(position = position_dodge(width = 0.6), size = 2.5) +
  geom_errorbarh(aes(xmin = ci_lower, xmax = ci_upper),
                 position = position_dodge(width = 0.6), height = 0.3) +
  facet_wrap(~ window_label, ncol = 1, scales = "free_x") +
  scale_color_brewer(palette = "Set1", guide = "none") +
  labs(x = "Fixed effect estimate (95% CI)", y = "",
       title = "LMM fixed effects: trial trajectory predictors",
       subtitle = paste0("Model: pupil ~ trial + trial² + RT + blinks + (1+trial|subject)\n",
                         "CWC = within-subject centered")) +
  theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"))

ggsave("output/figures/lmm_trajectory_forest.pdf", g_forest, width = 8, height = 8)
ggsave("output/figures/lmm_trajectory_forest.png", g_forest, width = 8, height = 8, dpi = 150)
cat("-> output/figures/lmm_trajectory_forest.pdf/png\n")

# ---- BLUP caterpillar plots ----
cat("Generating BLUP plots...\n")
for (win_name in names(pupil_windows)) {
  best <- all_results[[win_name]]$best
  ranef_df <- as.data.frame(ranef(best)$subject)
  ranef_df$subject <- rownames(ranef_df)

  win_label <- pupil_windows[[win_name]]$label

  # Intercept BLUPs
  g_int <- ggplot(ranef_df, aes(x = reorder(subject, `(Intercept)`),
                                 y = `(Intercept)`)) +
    geom_point() +
    geom_errorbar(aes(ymin = 0, ymax = 0), width = 0) +  # placeholder
    geom_hline(yintercept = 0, linetype = "dashed") +
    coord_flip() +
    labs(x = "Subject", y = "Random intercept BLUP",
         title = paste("Random intercepts:", win_label)) +
    theme_bw(base_size = 10)

  ggsave(sprintf("output/figures/lmm_trajectory_blup_int_%s.pdf", win_name),
         g_int, width = 6, height = 5)

  # Trial slope BLUPs (if present)
  if ("trial_cwc" %in% names(ranef_df)) {
    g_slope <- ggplot(ranef_df, aes(x = reorder(subject, trial_cwc),
                                     y = trial_cwc)) +
      geom_point(color = "steelblue") +
      geom_hline(yintercept = 0, linetype = "dashed") +
      coord_flip() +
      labs(x = "Subject", y = "Random slope BLUP (trial_cwc)",
           title = paste("Random trial slopes:", win_label)) +
      theme_bw(base_size = 10)

    ggsave(sprintf("output/figures/lmm_trajectory_blup_slope_%s.pdf", win_name),
           g_slope, width = 6, height = 5)
  }
}
cat("-> output/figures/lmm_trajectory_blup_*.pdf\n")

# ---- Residual diagnostics for best models ----
cat("Generating residual diagnostics...\n")
for (win_name in names(pupil_windows)) {
  best <- all_results[[win_name]]$best
  win_label <- pupil_windows[[win_name]]$label

  pdf(sprintf("output/figures/lmm_trajectory_diag_%s.pdf", win_name),
      width = 10, height = 8)
  par(mfrow = c(2, 2))

  # Q-Q of residuals
  qqnorm(resid(best), main = paste("Q-Q Plot:", win_label))
  qqline(resid(best), col = "red")

  # Residuals vs fitted
  plot(fitted(best), resid(best),
       xlab = "Fitted", ylab = "Residuals",
       main = paste("Residuals vs Fitted:", win_label))
  abline(h = 0, col = "red", lty = 2)

  # Scale-location
  plot(fitted(best), sqrt(abs(resid(best))),
       xlab = "Fitted", ylab = "sqrt(|Residuals|)",
       main = "Scale-Location")

  # Residual histogram
  hist(resid(best), breaks = 40, main = "Residual Distribution",
       xlab = "Residuals", col = "grey80", border = "white")
  dev.off()
}
cat("-> output/figures/lmm_trajectory_diag_*.pdf\n")

# ---- Print summary table ----
cat("\n===== FIXED EFFECTS SUMMARY =====\n")
print(results_df[, c("window", "term", "estimate", "se", "t", "p")], digits = 4)

cat("\n===== MODEL COMPARISON =====\n")
for (win_name in names(pupil_windows)) {
  x <- all_results[[win_name]]
  cat(sprintf("\n%s:\n", win_name))
  cat(sprintf("  M0 AIC=%.1f, M1_linear AIC=%.1f, M1_quad AIC=%.1f\n",
              AIC(x$m0), AIC(x$m1_lin), AIC(x$m1_quad)))
  cat(sprintf("  M1_quad R²m=%.4f, R²c=%.4f\n", x$r2m, x$r2c))
}

cat("\n=== 03_lmm_trajectory.R done ===\n")
