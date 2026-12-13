#
# 02_descriptive.R — Descriptive statistics & QC for blink frequency
#
# Input:  output/analysis_ready_allblocks.csv, output/analysis_ready_fbround2.csv,
#         output/tables/data_qc_summary.csv
# Output: output/figures/descriptive_*.pdf/.png, output/tables/descriptive_block_summary.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib", .libPaths()))

library(ggplot2)
library(mgcv)
library(dplyr)
library(tidyr)
library(patchwork)

# ---- Setup ----
ROOT <- getwd()
if (!grepl("blink_trial_analysis", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/blink_trial_analysis"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))

ab <- read.csv("output/analysis_ready_allblocks.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
fb2 <- read.csv("output/analysis_ready_fbround2.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
qc <- read.csv("output/tables/data_qc_summary.csv", stringsAsFactors = FALSE, encoding = "UTF-8")

# Python True/False -> R logical
for (col in c("analysis_include")) {
  if (col %in% names(ab)) ab[[col]] <- as.logical(ab[[col]])
  if (col %in% names(fb2)) fb2[[col]] <- as.logical(fb2[[col]])
}
ab$block_type <- factor(ab$block_type, levels = c("no_feedback", "feedback"))
ab_valid <- subset(ab, analysis_include == TRUE)

cat(sprintf("All-blocks: %d rows (%d valid) | fb round 2: %d rows\n",
            nrow(ab), nrow(ab_valid), nrow(fb2)))
cat(sprintf("Subjects: %s\n", paste(sort(unique(ab$subject)), collapse = ", ")))

dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

theme_blink <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"),
        legend.position = "bottom")

# ===================================================================
# 1. Per-subject blink-rate trajectories (faceted by block)
# ===================================================================
cat("\n[1/5] Per-subject trajectories...\n")

subjects <- sort(unique(ab$subject))
per_subject_plots <- list()
for (s in subjects) {
  sub_df <- subset(ab, subject == s)

  p <- ggplot(sub_df, aes(x = trial_in_block, y = blink_rate_per_min)) +
    geom_point(aes(color = analysis_include), alpha = 0.4, size = 1.5) +
    scale_color_manual(values = c("TRUE" = "grey40", "FALSE" = "red"), guide = "none") +
    geom_smooth(method = "gam", formula = y ~ s(x, k = 6),
                se = TRUE, color = "steelblue", fill = "steelblue",
                alpha = 0.2, linewidth = 1) +
    facet_wrap(~ block_index, ncol = 4, scales = "free_x",
               labeller = label_bquote(Block ~ .(block_index))) +
    labs(title = paste("Subject:", s), x = "Trial in block", y = "Blink rate (/min)") +
    theme_blink
  per_subject_plots[[s]] <- p
}
ggsave("output/figures/descriptive_per_subject.pdf",
       wrap_plots(per_subject_plots, ncol = 2),
       width = 14, height = 3.2 * ceiling(length(per_subject_plots) / 2), limitsize = FALSE)
ggsave("output/figures/descriptive_per_subject.png",
       wrap_plots(per_subject_plots, ncol = 2),
       width = 14, height = 3.2 * ceiling(length(per_subject_plots) / 2), limitsize = FALSE)

# ===================================================================
# 2. Group-level trajectories (mean +/- SE per trial)
# ===================================================================
cat("\n[2/5] Group trajectories...\n")

# 2a. Feedback round 2 (block 4, 60 trials)
grp_fb2 <- fb2 %>%
  filter(!is.na(blink_rate_trial_per_min)) %>%
  group_by(trial_in_block) %>%
  summarise(m = mean(blink_rate_trial_per_min),
            se = sd(blink_rate_trial_per_min) / sqrt(n()),
            .groups = "drop")

p_fb2 <- ggplot(grp_fb2, aes(x = trial_in_block, y = m)) +
  geom_ribbon(aes(ymin = m - se, ymax = m + se), alpha = 0.2, fill = "steelblue") +
  geom_line(color = "steelblue", linewidth = 1) +
  geom_point(color = "steelblue", size = 1.2) +
  geom_smooth(method = "gam", formula = y ~ s(x, k = 12), se = FALSE,
              color = "firebrick", linetype = "dashed", linewidth = 0.8) +
  labs(x = "Trial in block (feedback round 2)", y = "Blink rate (/min) [M ± SE]",
       title = "Group trajectory — feedback round 2 (n=13)") +
  theme_blink

# 2b. All blocks, split by block_type
grp_ab <- ab_valid %>%
  filter(!is.na(blink_rate_per_min)) %>%
  group_by(block_type, trial_in_block) %>%
  summarise(m = mean(blink_rate_per_min),
            se = sd(blink_rate_per_min) / sqrt(n()),
            .groups = "drop")

p_ab <- ggplot(grp_ab, aes(x = trial_in_block, y = m, color = block_type, fill = block_type)) +
  geom_ribbon(aes(ymin = m - se, ymax = m + se), alpha = 0.15) +
  geom_line(linewidth = 1) +
  geom_point(size = 1.2) +
  facet_wrap(~ block_type, ncol = 1, scales = "free_x") +
  labs(x = "Trial in block", y = "Blink rate (/min) [M ± SE]",
       title = "Group trajectories by block type") +
  scale_color_manual(values = c("no_feedback" = "grey50", "feedback" = "steelblue"), guide = "none") +
  scale_fill_manual(values = c("no_feedback" = "grey50", "feedback" = "steelblue"), guide = "none") +
  theme_blink

ggsave("output/figures/descriptive_group_trajectory.pdf",
       p_fb2 + p_ab, width = 12, height = 7)
ggsave("output/figures/descriptive_group_trajectory.png",
       p_fb2 + p_ab, width = 12, height = 7)

# ===================================================================
# 3. Block-level comparison (paired within-subject)
# ===================================================================
cat("\n[3/5] Block-level comparison...\n")

block_sum <- ab_valid %>%
  group_by(subject, block_index) %>%
  summarise(subj_rate = mean(blink_rate_per_min, na.rm = TRUE),
            n_trials = n(),
            .groups = "drop")

# Paired Wilcoxon: block 2 (feedback round 1) vs block 4 (feedback round 2)
# (formula interface does not support paired=TRUE -> reshape wide, pair by subject)
wdat <- block_sum %>%
  filter(block_index %in% c(2, 4)) %>%
  select(subject, block_index, subj_rate) %>%
  tidyr::pivot_wider(names_from = block_index, values_from = subj_rate)
w <- tryCatch(
  suppressWarnings(wilcox.test(wdat[["2"]], wdat[["4"]], paired = TRUE)),
  error = function(e) NULL
)
if (!is.null(w)) {
  cat(sprintf("Paired Wilcoxon block2 vs block4: V=%.0f, p=%.4f\n",
              as.numeric(w$statistic), w$p.value))
}

block_sum$block_index <- factor(block_sum$block_index)
pair_lines <- block_sum

p_block <- ggplot(block_sum, aes(x = block_index, y = subj_rate)) +
  geom_boxplot(width = 0.35, outlier.shape = NA, fill = "grey85") +
  geom_jitter(width = 0.1, alpha = 0.5, color = "steelblue", size = 1.5) +
  geom_line(data = pair_lines,
            aes(x = block_index, y = subj_rate, group = subject),
            color = "grey60", alpha = 0.3, inherit.aes = FALSE) +
  labs(x = "Block index", y = "Mean blink rate (/min, per subject)",
       title = "Block-level blink rate (paired by subject)") +
  theme_blink
ggsave("output/figures/descriptive_block_comparison.pdf", p_block, width = 7, height = 5)
ggsave("output/figures/descriptive_block_comparison.png", p_block, width = 7, height = 5)

# Summary table (use subj_rate to avoid dplyr in-place column shadowing)
block_sum_out <- block_sum %>%
  group_by(block_index) %>%
  summarise(n_subjects = n(),
            mean_rate = mean(subj_rate),
            sd_rate = sd(subj_rate),
            min_rate = min(subj_rate),
            max_rate = max(subj_rate),
            .groups = "drop")
block_sum_out$wilcoxon_block2_vs_block4_V <- if (!is.null(w)) as.numeric(w$statistic) else NA
block_sum_out$wilcoxon_block2_vs_block4_p <- if (!is.null(w)) w$p.value else NA
write.csv(block_sum_out, "output/tables/descriptive_block_summary.csv", row.names = FALSE)
cat("  -> output/tables/descriptive_block_summary.csv\n")

# ===================================================================
# 4. Count distribution & overdispersion preview
# ===================================================================
cat("\n[4/5] Count distribution...\n")

p_dist <- ggplot(ab_valid, aes(x = blink_count, fill = block_type)) +
  geom_histogram(binwidth = 1, alpha = 0.6, position = "identity", color = "grey30") +
  facet_wrap(~ block_type, ncol = 1, scales = "free_y") +
  scale_fill_manual(values = c("no_feedback" = "grey50", "feedback" = "steelblue"), guide = "none") +
  labs(x = "Blink count per trial", y = "Number of trials",
       title = "Trial-level blink count distribution") +
  theme_blink

# Zero-inflation & overdispersion by subject (fb round 2, the model sample)
zi <- fb2 %>%
  group_by(subject) %>%
  summarise(n = n(),
            mean_count = mean(blink_count),
            sd_count = sd(blink_count),
            zero_pct = mean(blink_count == 0) * 100,
            max_count = max(blink_count),
            .groups = "drop")

p_zi <- ggplot(zi, aes(x = reorder(subject, -mean_count), y = zero_pct)) +
  geom_col(fill = "steelblue", alpha = 0.8) +
  labs(x = "Subject", y = "% zero-blink trials",
       title = "Zero-inflation per subject (fb round 2)") +
  theme_blink +
  theme(axis.text.x = element_text(angle = 45, hjust = 1))

ggsave("output/figures/descriptive_count_distribution.pdf", p_dist, width = 7, height = 6)
ggsave("output/figures/descriptive_count_distribution.png", p_dist, width = 7, height = 6)
ggsave("output/figures/descriptive_zero_inflation.pdf", p_zi, width = 8, height = 4)
ggsave("output/figures/descriptive_zero_inflation.png", p_zi, width = 8, height = 4)

cat("  Mean blink count / trial (fb2):", sprintf("%.2f", mean(fb2$blink_count)),
    "| SD:", sprintf("%.2f", sd(fb2$blink_count)), "\n")

# ===================================================================
# 5. QC summary
# ===================================================================
cat("\n[5/5] QC summary...\n")

# Validity per subject (all-blocks analysis_include)
valid_subj <- ab %>%
  group_by(subject) %>%
  summarise(n_total = n(), n_valid = sum(analysis_include), .groups = "drop") %>%
  mutate(valid_pct = n_valid / n_total * 100)

p_qc <- ggplot(valid_subj, aes(x = reorder(subject, valid_pct), y = valid_pct)) +
  geom_col(aes(fill = valid_pct >= 95), alpha = 0.9) +
  scale_fill_manual(values = c("TRUE" = "steelblue", "FALSE" = "firebrick"), guide = "none") +
  coord_flip() +
  labs(x = "Subject", y = "% valid trials (all blocks)",
       title = "QC: analysis_include rate by subject") +
  theme_blink

ggsave("output/figures/descriptive_qc_validity.pdf", p_qc, width = 7, height = 5)
ggsave("output/figures/descriptive_qc_validity.png", p_qc, width = 7, height = 5)

cat("  Unmatched (outside-trial) blink events:\n")
print(qc[, c("subject", "n_unmatched_blink_events")])

cat("\nDone.\n")
