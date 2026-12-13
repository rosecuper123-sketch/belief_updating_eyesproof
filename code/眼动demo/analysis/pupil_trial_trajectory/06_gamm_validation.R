#
# 06_gamm_validation.R — GAMM validation of LMM trial trajectory assumptions
#
# Uses mgcv::bam for efficient GAMM fitting with factor smooths per subject.
# Validates whether the linear+quadratic LMM trend assumption is adequate.
#
# Input:  output/analysis_ready.csv
# Output: output/figures/gamm_*.pdf, output/tables/gamm_results.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(mgcv)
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
df$subject <- factor(df$subject)
cat(sprintf("Data: %d rows, %d subjects\n", nrow(df), length(unique(df$subject))))

# ---- GAMM per window ----
pupil_windows <- list(
  baseline = list(var = "baseline_pupil_mean", label = "Baseline"),
  decision = list(var = "decision_pupil_corrected", label = "Decision"),
  feedback = list(var = "feedback_pupil_corrected", label = "Feedback")
)

gamm_results <- list()

for (win_name in names(pupil_windows)) {
  win <- pupil_windows[[win_name]]
  dv <- win$var
  cat(sprintf("\n========================================\n"))
  cat(sprintf("GAMM: %s (%s)\n", win_name, dv))
  cat(sprintf("========================================\n"))

  # Complete cases
  df_cc <- df[complete.cases(df[, c(dv, "trial_in_block", "rt_ms",
                                     "blink_count_trial", "subject")]), ]
  cat(sprintf("  Complete cases: %d\n", nrow(df_cc)))

  # GAMM with factor smooth per subject
  f <- as.formula(paste(dv, "~ s(trial_in_block, k=10) + s(rt_ms, k=5) + blink_count_trial +",
                        "s(trial_in_block, subject, bs=\"fs\", k=6)"))
  m_gamm <- bam(f, data = df_cc, method = "fREML", discrete = TRUE)

  cat(sprintf("  AIC=%.1f, deviance explained=%.1f%%\n",
              AIC(m_gamm), summary(m_gamm)$dev.expl * 100))

  # Summary of smooth terms
  sm <- summary(m_gamm)
  cat("\n  Smooth terms:\n")
  print(sm$s.table, digits = 4)

  # Diagnostic check
  pdf(sprintf("output/figures/gamm_diag_%s.pdf", win_name), width = 10, height = 8)
  gam.check(m_gamm, old.style = FALSE)
  dev.off()
  cat(sprintf("  -> output/figures/gamm_diag_%s.pdf\n", win_name))

  gamm_results[[win_name]] <- m_gamm
}

# ---- Group-level smooth plots ----
cat("\nGenerating group-level smooth plots...\n")

pdf("output/figures/gamm_smooth_trajectories.pdf", width = 12, height = 5)
par(mfrow = c(1, 3))
for (win_name in names(pupil_windows)) {
  m <- gamm_results[[win_name]]
  plot(m, select = 1, shade = TRUE, shade.col = rgb(0.27, 0.51, 0.71, 0.2),
       main = pupil_windows[[win_name]]$label,
       xlab = "Trial in block", ylab = "Partial effect on pupil (a.u.)",
       rug = FALSE)
}
dev.off()
cat("-> output/figures/gamm_smooth_trajectories.pdf\n")

# ---- Per-subject smooth overlay ----
for (win_name in names(pupil_windows)) {
  m <- gamm_results[[win_name]]
  win_label <- pupil_windows[[win_name]]$label
  dv <- pupil_windows[[win_name]]$var

  subjects <- levels(df$subject)
  n_subj <- length(subjects)

  pdf(sprintf("output/figures/gamm_per_subject_%s.pdf", win_name),
      width = 14, height = 10)
  par(mfrow = c(4, 4))

  for (s in subjects) {
    sub_df <- subset(df, subject == s & analysis_include == TRUE)
    if (nrow(sub_df) < 5) next

    plot(sub_df$trial_in_block, sub_df[[dv]],
         main = s, xlab = "Trial", ylab = "Pupil (a.u.)",
         pch = 16, col = rgb(0, 0, 0, 0.3), cex = 0.8)

    # Add subject-specific smooth
    lo <- loess(as.formula(paste(dv, "~ trial_in_block")),
                data = sub_df, span = 0.5)
    newx <- seq(min(sub_df$trial_in_block), max(sub_df$trial_in_block), length.out = 100)
    lines(newx, predict(lo, newdata = data.frame(trial_in_block = newx)),
          col = "steelblue", lwd = 2)
  }
  dev.off()
  cat(sprintf("-> output/figures/gamm_per_subject_%s.pdf\n", win_name))
}

# ---- GAMM vs LMM comparison ----
cat("\n===== GAMM vs LMM MODEL COMPARISON =====\n")
cat(sprintf("%-12s %12s %12s\n", "Window", "GAMM AIC", "LMM AIC"))
for (win_name in names(pupil_windows)) {
  cat(sprintf("%-12s %12.1f %12s\n",
              win_name, AIC(gamm_results[[win_name]]),
              "(see 03_lmm)"))
}

cat("\n=== 06_gamm_validation.R done ===\n")
