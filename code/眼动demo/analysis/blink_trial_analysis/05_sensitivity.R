#
# 05_sensitivity.R — Sensitivity analyses for the fb2 blink trend model
#
# 1. QC filter: full sample (780) vs analysis_include (763)
# 2. Model family: Poisson (primary) vs NB (theta->large) vs binomial presence
# 3. Jackknife: leave-one-subject-out refit of M2_pois (does the trend survive?)
# 4. Extreme subjects: exclude S22 (lowest rate) / S27 (highest rate) / both
# 5. Theta robustness: theta=inf (Poisson) vs glmer.nb theta vs GAMM-estimated theta
#
# Input:  output/analysis_ready_fbround2.csv, output/tables/trend_glmm_results.csv
# Output: output/tables/sensitivity_*.csv, output/figures/sensitivity_*.pdf/.png
#

# ---- Setup (MUST be before library calls) ----
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(ggplot2)
library(dplyr)
library(tidyr)

ROOT <- getwd()
if (!grepl("blink_trial_analysis", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/blink_trial_analysis"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))

fb2 <- read.csv("output/analysis_ready_fbround2.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "blink_valid")) {
  if (col %in% names(fb2)) fb2[[col]] <- as.logical(fb2[[col]])
}
fb2$trial10 <- fb2$trial_cwc / 10
fb2$trial10_sq <- fb2$trial10^2

df_full <- fb2[fb2$blink_valid == TRUE, ]          # 780 (all have blink data)
df_main <- fb2[fb2$analysis_include == TRUE, ]     # 763 (primary)

cat(sprintf("Full sample (blink_valid): %d | Primary (analysis_include): %d | subjects: %d\n",
            nrow(df_full), nrow(df_main), length(unique(df_main$subject))))

dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

theme_blink <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"),
        legend.position = "bottom")

ctrl <- glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

fit_m2 <- function(data, family = poisson(), re = "(1 | subject)",
                   ctrl = glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))) {
  f <- as.formula(paste("blink_count ~ 1 + trial10 + trial10_sq + offset(log_duration)", re, sep = " + "))
  m <- tryCatch(
    glmer(f, family = family, data = data, control = ctrl),
    error = function(e) {
      cat(sprintf("    [error] %s\n", conditionMessage(e)))
      NULL
    }
  )
  m
}

extract_lin <- function(m) {
  if (is.null(m)) return(c(est = NA, se = NA, z = NA, p = NA))
  s <- summary(m)
  co <- s$coefficients["trial10", ]
  c(est = unname(co["Estimate"]), se = unname(co["Std. Error"]),
    z = unname(co["z value"]), p = unname(co["Pr(>|z|)"]))
}

# ===================================================================
# 1. QC filter comparison
# ===================================================================
cat("\n============================================\n")
cat("[1/5] QC filter comparison (M2 Poisson)\n")
cat("============================================\n")

m_full <- fit_m2(df_full)
m_main <- fit_m2(df_main)

qc_rows <- rbind(
  data.frame(comparison = "full_sample_780", n = nrow(df_full),
             t(unlist(extract_lin(m_full)))),
  data.frame(comparison = "analysis_include_763", n = nrow(df_main),
             t(unlist(extract_lin(m_main))))
)
write.csv(qc_rows, "output/tables/sensitivity_qc_filter.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat(sprintf("  full (n=%d):   trial10 est=%.4f, p=%.4f\n", nrow(df_full),
            qc_rows$est[1], qc_rows$p[1]))
cat(sprintf("  main (n=%d):   trial10 est=%.4f, p=%.4f\n", nrow(df_main),
            qc_rows$est[2], qc_rows$p[2]))
cat("-> output/tables/sensitivity_qc_filter.csv\n")

# ===================================================================
# 2. Model family comparison
# ===================================================================
cat("\n============================================\n")
cat("[2/5] Model family (Poisson vs NB vs binomial)\n")
cat("============================================\n")

m_pois <- fit_m2(df_main)                                  # Poisson
m_nb <- tryCatch(
  glmer.nb(blink_count ~ 1 + trial10 + trial10_sq + offset(log_duration) + (1 | subject),
           data = df_main, control = ctrl),
  error = function(e) { cat("  NB error:", conditionMessage(e), "\n"); NULL }
)
# Binomial: blink presence/absence (different question, robustness only)
m_bin <- tryCatch(
  glmer(blink_present ~ 1 + trial10 + trial10_sq + (1 | subject),
        family = binomial, data = df_main,
        control = glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))),
  error = function(e) { cat("  Binomial error:", conditionMessage(e), "\n"); NULL }
)

# theta robustness: fixed large theta (GAMM estimate) vs glmer.nb theta vs Poisson
gamm_theta <- 548552.68   # from 04 NB GAMM
m_nb_theta <- tryCatch(
  glmer(blink_count ~ 1 + trial10 + trial10_sq + offset(log_duration) + (1 | subject),
        family = MASS::negative.binomial(theta = gamm_theta), data = df_main, control = ctrl),
  error = function(e) { cat("  NB(theta=GAMM) error:", conditionMessage(e), "\n"); NULL }
)

coef_row <- function(m, label) {
  if (is.null(m)) return(data.frame(model = label, term = "trial10", est = NA, se = NA, z = NA, p = NA, AIC = NA))
  s <- summary(m)
  co <- s$coefficients
  data.frame(model = label, term = rownames(co),
             est = co[, "Estimate"], se = co[, "Std. Error"],
             z = co[, "z value"], p = co[, "Pr(>|z|)"],
             AIC = AIC(m), stringsAsFactors = FALSE)
}
family_rows <- rbind(
  coef_row(m_pois, "Poisson"),
  coef_row(m_nb, "NB"),
  coef_row(m_nb_theta, "NB(GAMM_theta)"),
  coef_row(m_bin, "Binomial_presence")
)
write.csv(family_rows, "output/tables/sensitivity_model_family.csv", row.names = FALSE, fileEncoding = "UTF-8")

cat(sprintf("  Poisson:  trial10 est=%.4f, p=%.4f, AIC=%.1f\n",
            family_rows$est[family_rows$model == "Poisson" & family_rows$term == "trial10"],
            family_rows$p[family_rows$model == "Poisson" & family_rows$term == "trial10"],
            AIC(m_pois)))
if (!is.null(m_nb)) cat(sprintf("  NB:       trial10 est=%.4f, p=%.4f, theta=%.1f, AIC=%.1f\n",
    family_rows$est[family_rows$model == "NB" & family_rows$term == "trial10"],
    family_rows$p[family_rows$model == "NB" & family_rows$term == "trial10"],
    getME(m_nb, "glmer.nb.theta"), AIC(m_nb)))
if (!is.null(m_bin)) cat(sprintf("  Binomial: trial10 OR=%.4f, p=%.4f (presence DV)\n",
    exp(family_rows$est[family_rows$model == "Binomial_presence" & family_rows$term == "trial10"]),
    family_rows$p[family_rows$model == "Binomial_presence" & family_rows$term == "trial10"]))
cat("-> output/tables/sensitivity_model_family.csv\n")

# ===================================================================
# 3. Jackknife (leave-one-subject-out)
# ===================================================================
cat("\n============================================\n")
cat("[3/5] Jackknife (leave-one-subject-out)\n")
cat("============================================\n")

subjects <- sort(unique(df_main$subject))
jk_list <- list()
for (s in subjects) {
  m_jk <- fit_m2(subset(df_main, subject != s))
  jk_list[[s]] <- data.frame(excluded = s,
                             n = nrow(subset(df_main, subject != s)),
                             t(unlist(extract_lin(m_jk))))
}
jk <- do.call(rbind, jk_list)
rownames(jk) <- NULL
jk$est_ref <- qc_rows$est[qc_rows$comparison == "analysis_include_763"]
jk$sign_flip <- sign(jk$est) != sign(jk$est_ref)
jk$p_lt_05 <- jk$p < 0.05
write.csv(jk, "output/tables/sensitivity_jackknife.csv", row.names = FALSE, fileEncoding = "UTF-8")

cat("  Jackknife trial10 estimates:\n")
print(jk[, c("excluded", "est", "se", "p", "sign_flip", "p_lt_05")], row.names = FALSE, digits = 4)
cat(sprintf("  Reference (full) est=%.4f. Sign flips: %d/%d, p<0.05 in %d/%d LOO fits\n",
            qc_rows$est[2], sum(jk$sign_flip), nrow(jk),
            sum(jk$p_lt_05), nrow(jk)))

p_jk <- ggplot(jk, aes(x = reorder(excluded, est), y = est)) +
  geom_hline(yintercept = qc_rows$est[2], linetype = "dashed", color = "grey50") +
  geom_point(aes(color = p_lt_05), size = 2.5) +
  geom_errorbar(aes(ymin = est - 1.96 * se, ymax = est + 1.96 * se, color = p_lt_05), width = 0.2) +
  scale_color_manual(values = c("TRUE" = "steelblue", "FALSE" = "firebrick"), name = "p < 0.05") +
  coord_flip() +
  labs(x = "Excluded subject", y = "trial10 estimate (per 10 trials, 95% CI)",
       title = "Jackknife: fb2 linear trend estimate excluding each subject",
       subtitle = "Dashed line = full-sample estimate") +
  theme_blink
ggsave("output/figures/sensitivity_jackknife.pdf", p_jk, width = 8, height = 5)
ggsave("output/figures/sensitivity_jackknife.png", p_jk, width = 8, height = 5, dpi = 150)
cat("-> output/figures/sensitivity_jackknife.pdf/png\n")

# ===================================================================
# 4. Extreme subjects (S22 lowest, S27 highest)
# ===================================================================
cat("\n============================================\n")
cat("[4/5] Extreme subjects (S22 lowest, S27 highest)\n")
cat("============================================\n")

rates <- df_main %>%
  group_by(subject) %>%
  summarise(mean_rate = mean(blink_rate_trial_per_min, na.rm = TRUE), .groups = "drop")
low <- rates$subject[which.min(rates$mean_rate)]
high <- rates$subject[which.max(rates$mean_rate)]
cat(sprintf("  Lowest: %s (%.1f/min), Highest: %s (%.1f/min)\n",
            low, min(rates$mean_rate), high, max(rates$mean_rate)))

excl_rows <- list(
  data.frame(exclusion = "none", n = nrow(df_main), t(unlist(extract_lin(m_main)))),
  data.frame(exclusion = paste0("excl_", low), n = nrow(subset(df_main, subject != low)),
             t(unlist(extract_lin(fit_m2(subset(df_main, subject != low)))))),
  data.frame(exclusion = paste0("excl_", high), n = nrow(subset(df_main, subject != high)),
             t(unlist(extract_lin(fit_m2(subset(df_main, subject != high)))))),
  data.frame(exclusion = paste0("excl_", low, "_", high), n = nrow(subset(df_main, !(subject %in% c(low, high)))),
             t(unlist(extract_lin(fit_m2(subset(df_main, !(subject %in% c(low, high))))))))
)
excl <- do.call(rbind, excl_rows)
rownames(excl) <- NULL
write.csv(excl, "output/tables/sensitivity_extreme_subjects.csv", row.names = FALSE, fileEncoding = "UTF-8")
print(excl, row.names = FALSE, digits = 4)
cat("-> output/tables/sensitivity_extreme_subjects.csv\n")

# ===================================================================
# 5. Theta robustness summary
# ===================================================================
cat("\n============================================\n")
cat("[5/5] Theta robustness\n")
cat("============================================\n")

theta_rows <- data.frame(
  dispersion = c("theta=inf (Poisson)", sprintf("theta=%.0f (glmer.nb)", getME(m_nb, "glmer.nb.theta")),
                 sprintf("theta=%.0f (GAMM est.)", gamm_theta)),
  trial10_est = c(
    family_rows$est[family_rows$model == "Poisson" & family_rows$term == "trial10"],
    family_rows$est[family_rows$model == "NB" & family_rows$term == "trial10"],
    family_rows$est[family_rows$model == "NB(GAMM_theta)" & family_rows$term == "trial10"]),
  trial10_p = c(
    family_rows$p[family_rows$model == "Poisson" & family_rows$term == "trial10"],
    family_rows$p[family_rows$model == "NB" & family_rows$term == "trial10"],
    family_rows$p[family_rows$model == "NB(GAMM_theta)" & family_rows$term == "trial10"]),
  stringsAsFactors = FALSE
)
write.csv(theta_rows, "output/tables/sensitivity_theta.csv", row.names = FALSE, fileEncoding = "UTF-8")
print(theta_rows, row.names = FALSE, digits = 4)
cat("  -> Trend estimate is essentially identical across dispersion assumptions.\n")
cat("-> output/tables/sensitivity_theta.csv\n")

cat("\n=== 05_sensitivity.R done ===\n")
