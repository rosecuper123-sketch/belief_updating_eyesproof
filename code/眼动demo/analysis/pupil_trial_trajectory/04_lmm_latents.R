#
# 04_lmm_latents.R — LMM with M3.1 latent variables as predictors
#
# Checks VIF, then fits for each window:
#   M2_full: baseline model + w_time_cwc + unsigned_pe_cwc + belief_update_cwc + transition_proximity_cwc
#   M2_final: simplified model (AIC-driven backward selection)
#
# Input:  output/analysis_ready.csv (must have CWC latent columns)
# Output: output/tables/lmm_latents_results.csv
#         output/figures/lmm_latents_*.pdf
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)
library(ggplot2)
library(dplyr)
library(tidyr)

# ---- Setup ----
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

# Complete-case filter for all model variables
model_vars <- c("baseline_pupil_mean", "decision_pupil_corrected",
                "feedback_pupil_corrected", "trial_cwc", "trial_cwc_sq",
                "rt_cwc", "blink_count_trial",
                "w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
                "transition_proximity_cwc")
df <- df[complete.cases(df[, intersect(model_vars, names(df))]), ]
cat(sprintf("After complete-case filter: %d rows, %d subjects\n",
            nrow(df), length(unique(df$subject))))

# ---- Check VIF for latent variables ----
cat("\n===== VIF Check (within-subject centered latents) =====\n")
latent_cwc <- c("w_time_cwc", "unsigned_pe_cwc", "belief_update_cwc",
                "transition_proximity_cwc", "delta_w_cwc")
# Simple linear model for VIF (ignoring random effects for this check)
vif_formula <- as.formula(paste("baseline_pupil_mean ~ trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
                                paste(latent_cwc, collapse = " + ")))
vif_lm <- lm(vif_formula, data = df)

# Manual VIF calculation (since car package may not be available)
calc_vif <- function(fit) {
  v <- vcov(fit)
  # Remove intercept
  assign <- attr(model.matrix(fit), "assign")
  terms <- labels(terms(fit))
  n_terms <- length(terms)
  if (n_terms == 0) return(data.frame(term = character(), vif = numeric()))
  vif_vals <- setNames(numeric(n_terms), terms)
  for (i in seq_len(n_terms)) {
    t_i <- terms[i]
    # Regress term i on all others
    others <- setdiff(terms, t_i)
    if (length(others) == 0) {
      vif_vals[i] <- NA
      next
    }
    f <- as.formula(paste(t_i, "~", paste(others, collapse = " + ")))
    r2 <- summary(lm(f, data = model.frame(fit)))$r.squared
    vif_vals[i] <- ifelse(r2 >= 1, Inf, 1 / (1 - r2))
  }
  data.frame(term = names(vif_vals), vif = unname(vif_vals))
}

vif_df <- calc_vif(vif_lm)
print(vif_df, digits = 3)

problematic <- subset(vif_df, vif > 5)
if (nrow(problematic) > 0) {
  cat("\nWARNING: Variables with VIF > 5:\n")
  print(problematic)
} else {
  cat("\nAll VIF < 5 — no severe multicollinearity.\n")
}

# ---- Fit M2 models per window ----
pupil_windows <- list(
  baseline = list(var = "baseline_pupil_mean", label = "Baseline"),
  decision = list(var = "decision_pupil_corrected", label = "Decision"),
  feedback = list(var = "feedback_pupil_corrected", label = "Feedback")
)

# Use latent vars with VIF < 5, excluding delta_w (has NAs for trial 1 per subject)
good_latents <- subset(vif_df, vif < 5)$term
good_latents <- intersect(good_latents, names(df))
good_latents <- grep("_cwc$", good_latents, value = TRUE)
good_latents <- setdiff(good_latents, "delta_w_cwc")  # NAs at trial 1
cat(sprintf("\nLatent variables included (VIF<5, no NA): %s\n",
            paste(good_latents, collapse = ", ")))

all_latent_results <- list()

for (win_name in names(pupil_windows)) {
  win <- pupil_windows[[win_name]]
  dv <- win$var
  cat(sprintf("\n========================================\n"))
  cat(sprintf("Window: %s (%s)\n", win_name, dv))
  cat(sprintf("========================================\n"))

  # M1_quad (baseline for comparison)
  f_base <- as.formula(paste(dv,
      "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial + (1 + trial_cwc | subject)"))
  m_base <- lmer(f_base, data = df, REML = FALSE,
                 control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
  cat(sprintf("  M1_quad AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m_base), r2_nakagawa(m_base)$R2_marginal,
              r2_nakagawa(m_base)$R2_conditional))

  # M2_full: baseline + all good latents
  f_full <- as.formula(paste(dv,
      "~ 1 + trial_cwc + trial_cwc_sq + rt_cwc + blink_count_trial +",
      paste(good_latents, collapse = " + "),
      "+ (1 + trial_cwc | subject)"))
  m_full <- lmer(f_full, data = df, REML = FALSE,
                 control = lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
  cat(sprintf("  M2_full  AIC=%.1f, R2m=%.4f, R2c=%.4f\n",
              AIC(m_full), r2_nakagawa(m_full)$R2_marginal,
              r2_nakagawa(m_full)$R2_conditional))

  # Compare
  lrt_full <- anova(m_base, m_full)
  cat(sprintf("  M1_quad vs M2_full: χ²(%.0f)=%.2f, p=%.4f\n",
              lrt_full[2, "Df"][[1]], lrt_full[2, "Chisq"], lrt_full[2, "Pr(>Chisq)"][[1]]))

  # Individual term tests from M2_full
  cat("\n  M2_full fixed effects:\n")
  s <- summary(m_full)
  print(round(s$coefficients, 4))

  # Store results
  coefs <- s$coefficients
  coef_df <- data.frame(
    window = win_name,
    model = "M2_full",
    term = rownames(coefs),
    estimate = coefs[, "Estimate"],
    se = coefs[, "Std. Error"],
    df = coefs[, "df"],
    t = coefs[, "t value"],
    p = coefs[, "Pr(>|t|)"],
    stringsAsFactors = FALSE
  )
  rownames(coef_df) <- NULL
  coef_df$ci_lower <- coef_df$estimate - 1.96 * coef_df$se
  coef_df$ci_upper <- coef_df$estimate + 1.96 * coef_df$se

  # ΔR² from adding latents
  delta_r2m <- r2_nakagawa(m_full)$R2_marginal - r2_nakagawa(m_base)$R2_marginal
  coef_df$delta_R2m <- delta_r2m

  all_latent_results[[win_name]] <- list(
    m_base = m_base, m_full = m_full,
    coef_df = coef_df,
    delta_r2m = delta_r2m,
    lrt_p = lrt_full[2, "Pr(>Chisq)"][[1]]
  )
}

# ---- Combine and save ----
results_df <- do.call(rbind, lapply(all_latent_results, function(x) x$coef_df))
write.csv(results_df, "output/tables/lmm_latents_results.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/lmm_latents_results.csv\n")

# ---- Forest plot: latent variable effects ----
cat("Generating latent forest plot...\n")
latent_terms <- grep("_cwc$", unique(results_df$term), value = TRUE)
forest_latent <- subset(results_df, term %in% latent_terms)
if (nrow(forest_latent) > 0) {
  forest_latent$window_label <- factor(forest_latent$window,
    levels = c("baseline", "decision", "feedback"),
    labels = c("Baseline", "Decision", "Feedback"))
  forest_latent$term_label <- factor(forest_latent$term,
    levels = latent_terms,
    labels = gsub("_cwc$", "", latent_terms))

  g_latent <- ggplot(forest_latent,
                     aes(x = estimate, y = term_label, color = window_label)) +
    geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
    geom_point(position = position_dodge(width = 0.6), size = 2.5) +
    geom_errorbar(aes(xmin = ci_lower, xmax = ci_upper),
                  position = position_dodge(width = 0.6), width = 0.3) +
    facet_wrap(~ window_label, ncol = 1) +
    scale_color_brewer(palette = "Set1", guide = "none") +
    labs(x = "Fixed effect estimate (95% CI)", y = "",
         title = "LMM: M3.1 latent variable effects on pupil size",
         subtitle = paste0("Controlling for trial, trial², RT, and blinks\n",
                           "CWC = within-subject centered")) +
    theme_bw(base_size = 11) +
    theme(panel.grid.minor = element_blank(),
          strip.background = element_rect(fill = "grey90"))

  ggsave("output/figures/lmm_latents_forest.pdf", g_latent, width = 8, height = 8)
  ggsave("output/figures/lmm_latents_forest.png", g_latent, width = 8, height = 8, dpi = 150)
}
cat("-> output/figures/lmm_latents_forest.pdf/png\n")

# ---- Summary table ----
cat("\n===== LATENT EFFECTS SUMMARY =====\n")
cat(sprintf("%-12s %-25s %10s %8s %8s %8s %8s\n",
            "Window", "Term", "Estimate", "SE", "t", "p", "ΔR²m"))
for (win_name in names(pupil_windows)) {
  x <- all_latent_results[[win_name]]
  coefs <- x$coef_df
  lat_rows <- coefs[coefs$term %in% latent_terms, ]
  for (i in seq_len(nrow(lat_rows))) {
    r <- lat_rows[i, ]
    cat(sprintf("%-12s %-25s %10.4f %8.4f %8.2f %8.4f %8.4f\n",
                win_name, r$term, r$estimate, r$se, r$t, r$p, x$delta_r2m))
  }
}

cat(sprintf("\nΔR²m from adding latents:\n"))
for (win_name in names(pupil_windows)) {
  x <- all_latent_results[[win_name]]
  cat(sprintf("  %s: +%.4f (LRT p=%.4f)\n",
              win_name, x$delta_r2m, x$lrt_p))
}

cat("\n=== 04_lmm_latents.R done ===\n")
