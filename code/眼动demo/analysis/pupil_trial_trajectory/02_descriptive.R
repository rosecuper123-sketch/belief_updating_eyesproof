#
# 02_descriptive.R — Per-subject & group-level pupil trajectory visualization
#
# Input:  output/analysis_ready.csv
# Output: output/figures/descriptive_*.pdf, output/figures/descriptive_*.png
#

library(ggplot2)
library(mgcv)
library(dplyr)
library(tidyr)
library(patchwork)

# ---- Setup ----
ROOT <- getwd()
# In case script is run from a different working directory:
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE,
               encoding = "UTF-8")
# Fix boolean columns (Python True/False -> R logical)
for (col in c("analysis_include", "all_windows_valid", "trial_valid",
              "baseline_valid", "decision_valid", "feedback_valid")) {
  if (col %in% names(df)) {
    df[[col]] <- as.logical(df[[col]])
  }
}
df_valid <- subset(df, analysis_include == TRUE)

cat(sprintf("Loaded %d rows (%d valid)\n", nrow(df), nrow(df_valid)))
cat(sprintf("Subjects: %s\n", paste(sort(unique(df$subject)), collapse=", ")))

# ---- Theme ----
theme_pupil <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"),
        legend.position = "bottom")

# ===================================================================
# 1. Per-subject trajectories (scatter + GAM smooth)
# ===================================================================
cat("\n[1/4] Per-subject trajectories...\n")

subjects <- sort(unique(df_valid$subject))
pupil_vars <- c("baseline_pupil_mean", "decision_pupil_corrected", "feedback_pupil_corrected")
var_labels <- c("Baseline (raw, a.u.)", "Decision (corrected, a.u.)",
                "Feedback (corrected, a.u.)")

per_subject_plots <- list()
for (s in subjects) {
  sub_df <- subset(df_valid, subject == s)
  sub_all <- subset(df, subject == s)

  plist <- list()
  for (i in seq_along(pupil_vars)) {
    v <- pupil_vars[i]
    lbl <- var_labels[i]

    p <- ggplot(sub_df, aes(x = trial_in_block, y = .data[[v]])) +
      geom_point(data = sub_all, aes(color = analysis_include),
                 alpha = 0.3, size = 1.5) +
      scale_color_manual(values = c("TRUE" = "grey40", "FALSE" = "red"),
                         guide = "none") +
      geom_smooth(method = "gam", formula = y ~ s(x, k = 12),
                  se = TRUE, color = "steelblue", fill = "steelblue",
                  alpha = 0.2, linewidth = 1) +
      labs(title = lbl, x = "Trial in block", y = "Pupil (a.u.)") +
      theme_pupil
    plist[[i]] <- p
  }

  combined <- wrap_plots(plist, ncol = 3) +
    plot_annotation(title = paste("Subject:", s),
                    theme = theme(plot.title = element_text(face = "bold", size = 14)))

  per_subject_plots[[s]] <- combined
}

# Save multi-page PDF (2 subjects per page)
pdf("output/figures/descriptive_per_subject.pdf", width = 14, height = 8)
for (s in subjects) {
  print(per_subject_plots[[s]])
}
dev.off()
cat("  -> output/figures/descriptive_per_subject.pdf\n")

# ===================================================================
# 2. Group-level aggregated trajectories
# ===================================================================
cat("\n[2/4] Group-level aggregated trajectories...\n")

# Subject means per trial
subj_means <- df_valid %>%
  group_by(subject, trial_in_block) %>%
  summarise(
    baseline = mean(baseline_pupil_mean, na.rm = TRUE),
    decision = mean(decision_pupil_corrected, na.rm = TRUE),
    feedback = mean(feedback_pupil_corrected, na.rm = TRUE),
    .groups = "drop"
  )

# Then group-level mean and SE
group_agg <- subj_means %>%
  pivot_longer(c(baseline, decision, feedback),
               names_to = "window", values_to = "pupil") %>%
  group_by(trial_in_block, window) %>%
  summarise(
    n = n(),
    mean_pupil = mean(pupil, na.rm = TRUE),
    se_pupil = sd(pupil, na.rm = TRUE) / sqrt(n),
    .groups = "drop"
  ) %>%
  mutate(
    window_label = factor(window,
                          levels = c("baseline", "decision", "feedback"),
                          labels = c("Baseline (raw)", "Decision (corrected)",
                                     "Feedback (corrected)"))
  )

g_group <- ggplot(group_agg, aes(x = trial_in_block, y = mean_pupil,
                                  color = window_label, fill = window_label)) +
  geom_ribbon(aes(ymin = mean_pupil - se_pupil, ymax = mean_pupil + se_pupil),
              alpha = 0.15, color = NA) +
  geom_line(linewidth = 1) +
  geom_smooth(method = "gam", formula = y ~ s(x, k = 12),
              se = FALSE, linewidth = 1.5, linetype = "dashed") +
  facet_wrap(~ window_label, scales = "free_y", ncol = 3) +
  labs(x = "Trial in block", y = "Pupil (a.u.)",
       title = "Group-level pupil trajectories across trials (feedback round 2)",
       subtitle = paste0("N = ", length(unique(df_valid$subject)),
                         " subjects, ribbon = ±1 SE, dashed = GAM smooth")) +
  scale_color_brewer(palette = "Set1") +
  scale_fill_brewer(palette = "Set1") +
  theme_pupil + theme(legend.position = "none")

ggsave("output/figures/descriptive_group_trajectory.pdf", g_group,
       width = 12, height = 4.5)
ggsave("output/figures/descriptive_group_trajectory.png", g_group,
       width = 12, height = 4.5, dpi = 150)
cat("  -> output/figures/descriptive_group_trajectory.pdf/png\n")

# ===================================================================
# 3. Window-to-window correlations (within-subject centered)
# ===================================================================
cat("\n[3/4] Window correlation scatter...\n")

# Use analysis_ready data (already has CWC)
corr_df <- df_valid

g_corr1 <- ggplot(corr_df, aes(x = baseline_pupil_mean, y = decision_pupil_corrected)) +
  geom_point(alpha = 0.2, size = 1) +
  geom_smooth(method = "lm", se = TRUE, color = "steelblue") +
  facet_wrap(~ subject, scales = "free", ncol = 4) +
  labs(x = "Baseline pupil", y = "Decision pupil (corrected)") +
  theme_pupil

ggsave("output/figures/descriptive_corr_baseline_decision.pdf", g_corr1,
       width = 14, height = 10)
cat("  -> output/figures/descriptive_corr_baseline_decision.pdf\n")

g_corr2 <- ggplot(corr_df, aes(x = decision_pupil_corrected,
                                y = feedback_pupil_corrected)) +
  geom_point(alpha = 0.2, size = 1) +
  geom_smooth(method = "lm", se = TRUE, color = "darkorange") +
  facet_wrap(~ subject, scales = "free", ncol = 4) +
  labs(x = "Decision pupil (corrected)", y = "Feedback pupil (corrected)") +
  theme_pupil

ggsave("output/figures/descriptive_corr_decision_feedback.pdf", g_corr2,
       width = 14, height = 10)
cat("  -> output/figures/descriptive_corr_decision_feedback.pdf\n")

# ===================================================================
# 4. QC distribution: trial_valid vs invalid
# ===================================================================
cat("\n[4/4] QC distribution check...\n")

df$valid_label <- ifelse(df$analysis_include, "Valid (trial_valid=T)", "Excluded (trial_valid=F)")

g_qc <- df %>%
  pivot_longer(c(baseline_pupil_mean, decision_pupil_corrected, feedback_pupil_corrected),
               names_to = "window", values_to = "pupil") %>%
  mutate(window = factor(window,
                         levels = c("baseline_pupil_mean", "decision_pupil_corrected",
                                    "feedback_pupil_corrected"),
                         labels = c("Baseline", "Decision", "Feedback"))) %>%
  ggplot(aes(x = pupil, fill = valid_label)) +
  geom_density(alpha = 0.4) +
  facet_grid(subject ~ window, scales = "free") +
  scale_fill_manual(values = c("Valid (trial_valid=T)" = "steelblue",
                                "Excluded (trial_valid=F)" = "red")) +
  labs(x = "Pupil (a.u.)", y = "Density",
       title = "QC: pupil distributions by trial_valid status") +
  theme_pupil +
  theme(axis.text.y = element_blank(), axis.ticks.y = element_blank(),
        strip.text.y = element_text(size = 8))

ggsave("output/figures/descriptive_qc_distributions.pdf", g_qc,
       width = 14, height = 18)
cat("  -> output/figures/descriptive_qc_distributions.pdf\n")

# Also a summary bar chart of excluded counts
excl_summary <- df %>%
  group_by(subject) %>%
  summarise(
    total = n(),
    valid = sum(analysis_include),
    excluded = total - valid,
    valid_pct = valid / total * 100,
    .groups = "drop"
  ) %>%
  mutate(subject = factor(subject, levels = subject[order(valid_pct)]))

g_excl <- ggplot(excl_summary, aes(x = subject, y = valid_pct)) +
  geom_col(aes(fill = valid_pct >= 90)) +
  geom_text(aes(label = sprintf("%d/60", valid)), vjust = -0.5, size = 3) +
  scale_fill_manual(values = c("TRUE" = "steelblue", "FALSE" = "tomato"), guide = "none") +
  labs(x = "Subject", y = "Valid trial %",
       title = "Trial validity rate per subject (feedback round 2)") +
  ylim(0, 105) +
  theme_pupil

ggsave("output/figures/descriptive_qc_validity_bars.pdf", g_excl, width = 8, height = 4.5)
cat("  -> output/figures/descriptive_qc_validity_bars.pdf\n")

cat("\n=== 02_descriptive.R done ===\n")
