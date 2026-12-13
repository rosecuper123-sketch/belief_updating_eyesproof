#
# 10_reward_lr_covariation.R — Covariation between valence blink difference and LR asymmetry
#
# Question: Does the Win−Loss difference in post-feedback blink frequency covary
#           with the positive−negative learning-rate asymmetry (lr_asymmetry =
#           lr_pos − lr_neg) across subjects?
#
# Subject-level analysis: for each subject compute
#   lr_asym = mean(lr_pos_time) − mean(lr_neg_time)  (learning-rate asymmetry)
#   valence_diff[window] = mean(blink rate | win) − mean(blink rate | loss)
# then correlate lr_asym with valence_diff (Pearson + Spearman), per window.
#
# Input : output/analysis_ready_fbround2.csv
# Output: output/tables/reward_lr_covariation.csv
#         output/figures/reward_lr_covariation.pdf/png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(ggplot2)
  library(dplyr)
  library(tidyr)
})

ROOT <- getwd()
if (!grepl("blink_trial_analysis", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/blink_trial_analysis"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))
dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

theme_blink <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank())

# ---- Load ----
df <- read.csv("output/analysis_ready_fbround2.csv", na.strings = c("NA", ""),
               stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df <- subset(df, analysis_include == TRUE)
df$reward_y <- factor(df$reward_y, levels = c(0, 1), labels = c("Loss", "Win"))

# 30s-unit blink rates
df$blink_rate_feedback_30s <- df$blink_rate_feedback_per_min / 2
df$blink_rate_fb_early_30s  <- df$blink_rate_fb_early_per_min / 2
df$blink_rate_fb_mid_30s    <- df$blink_rate_fb_mid_per_min / 2
df$blink_rate_fb_late_30s   <- df$blink_rate_fb_late_per_min / 2

WINDOWS <- c(feedback = "blink_rate_feedback_30s",
             fb_early = "blink_rate_fb_early_30s",
             fb_mid   = "blink_rate_fb_mid_30s",
             fb_late  = "blink_rate_fb_late_30s")

# ---- Subject-level aggregates ----
subj <- df %>%
  group_by(subject) %>%
  summarise(
    lr_asym = mean(lr_pos_time_mean, na.rm = TRUE) - mean(lr_neg_time_mean, na.rm = TRUE),
    lr_pos  = mean(lr_pos_time_mean, na.rm = TRUE),
    lr_neg  = mean(lr_neg_time_mean, na.rm = TRUE),
    diff_feedback = mean(blink_rate_feedback_30s[reward_y == "Win"], na.rm = TRUE) -
                    mean(blink_rate_feedback_30s[reward_y == "Loss"], na.rm = TRUE),
    diff_fb_early = mean(blink_rate_fb_early_30s[reward_y == "Win"], na.rm = TRUE) -
                    mean(blink_rate_fb_early_30s[reward_y == "Loss"], na.rm = TRUE),
    diff_fb_mid   = mean(blink_rate_fb_mid_30s[reward_y == "Win"], na.rm = TRUE) -
                    mean(blink_rate_fb_mid_30s[reward_y == "Loss"], na.rm = TRUE),
    diff_fb_late  = mean(blink_rate_fb_late_30s[reward_y == "Win"], na.rm = TRUE) -
                    mean(blink_rate_fb_late_30s[reward_y == "Loss"], na.rm = TRUE),
    .groups = "drop"
  )

cat(sprintf("Subjects: %d\n", nrow(subj)))
cat("\nPer-subject values:\n")
print(as.data.frame(subj), row.names = FALSE, digits = 3)

# ---- Correlations (Pearson + Spearman) ----
cat("\n===== Correlations: lr_asym vs valence blink difference =====\n")
rows <- list()
for (wn in names(WINDOWS)) {
  dv <- paste0("diff_", wn)
  x <- subj$lr_asym
  y <- subj[[dv]]
  ok <- complete.cases(x, y)
  rp <- cor.test(x, y, method = "pearson")
  rs <- cor.test(x, y, method = "spearman")
  cat(sprintf("  %-9s Pearson r=%.3f (p=%.3f) | Spearman rho=%.3f (p=%.3f) | n=%d\n",
              wn, rp$estimate, rp$p.value, rs$estimate, rs$p.value, sum(ok)))
  rows[[length(rows) + 1]] <- data.frame(
    window = wn, n = sum(ok),
    pearson_r = as.numeric(rp$estimate), pearson_p = rp$p.value,
    pearson_ci_low = rp$conf.int[1], pearson_ci_high = rp$conf.int[2],
    spearman_rho = as.numeric(rs$estimate), spearman_p = rs$p.value)
}
cor_df <- do.call(rbind, rows)
write.csv(cor_df, "output/tables/reward_lr_covariation.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/reward_lr_covariation.csv\n")

# ---- Scatter plot (feedback window + all windows faceted) ----
long <- subj %>%
  select(subject, lr_asym, diff_feedback, diff_fb_early, diff_fb_mid, diff_fb_late) %>%
  pivot_longer(cols = starts_with("diff_"), names_to = "window", values_to = "valence_diff") %>%
  mutate(window = gsub("diff_", "", window))
long$window_lab <- factor(long$window, levels = names(WINDOWS))

p <- ggplot(long, aes(x = lr_asym, y = valence_diff)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey60") +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey60") +
  geom_smooth(method = "lm", se = TRUE, color = "steelblue", fill = "steelblue",
              alpha = 0.15, linewidth = 0.8) +
  geom_point(size = 2.4, color = "grey20") +
  facet_wrap(~ window_lab, ncol = 2) +
  labs(x = "Learning-rate asymmetry (lr_pos − lr_neg)",
       y = "Win − Loss blink rate (blinks / 30s)",
       title = "Does LR asymmetry covary with the valence blink difference?",
       subtitle = "Each point = one subject; blue = linear fit ± 95% CI") +
  theme_blink
ggsave("output/figures/reward_lr_covariation.pdf", p, width = 9, height = 6)
ggsave("output/figures/reward_lr_covariation.png", p, width = 9, height = 6, dpi = 150)
cat("-> output/figures/reward_lr_covariation.pdf/png\n")

cat("\n=== 10_reward_lr_covariation.R done ===\n")
