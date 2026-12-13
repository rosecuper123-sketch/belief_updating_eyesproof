#
# make_inverted_u_figure.R — Blink-frequency trajectory across trials (cleaned)
#
# Generates a publication-style figure of the blink-rate trajectory across
# trials in feedback round 2, using the ARTIFACT-CLEANED blink events.
# After cleaning, the trajectory is a monotonic LINEAR rise (not inverted-U).
#
# Input : output/analysis_ready_fbround2.csv   (blink_count = cleaned)
# Output: output/figures/blink_trend_cleaned_trajectory.pdf / .png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(ggplot2)
  library(dplyr)
})

ROOT <- getwd()
if (!grepl("blink_trial_analysis", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/blink_trial_analysis"
  setwd(ROOT)
}

df <- read.csv("output/analysis_ready_fbround2.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
d <- subset(df, analysis_include == TRUE)

# Cleaned trial-level blink rate (per minute) from cleaned blink_count
d$blink_rate_per_min <- d$blink_count / (d$duration_sec / 60)

# Group mean +/- SE per trial (cleaned blink_rate_per_min)
grp <- d %>%
  group_by(trial_in_block) %>%
  summarise(m = mean(blink_rate_per_min, na.rm = TRUE),
            se = sd(blink_rate_per_min, na.rm = TRUE) / sqrt(n()),
            .groups = "drop")

theme_blink <- theme_bw(base_size = 12) +
  theme(panel.grid.minor = element_blank(),
        legend.position = "none")

p <- ggplot(d, aes(x = trial_in_block, y = blink_rate_per_min)) +
  # raw trial-level points (faint)
  geom_point(alpha = 0.10, size = 0.7, color = "grey55") +
  # loess smooth + 95% CI band
  geom_smooth(method = "loess", span = 0.6, se = TRUE,
              color = "steelblue", fill = "steelblue", alpha = 0.18,
              linewidth = 1.4) +
  # linear reference fit (cleaned trend is monotonic linear)
  geom_smooth(method = "lm", se = FALSE, color = "firebrick",
              linetype = "dashed", linewidth = 1.0) +
  # group mean +/- SE
  geom_point(data = grp, aes(x = trial_in_block, y = m),
             color = "grey15", size = 1.9) +
  geom_errorbar(data = grp, aes(x = trial_in_block, y = m, ymin = m - se, ymax = m + se),
                width = 0, color = "grey15", alpha = 0.5) +
  labs(x = "Trial in block (feedback round 2)",
       y = "Blink rate (blinks / min)",
       title = "Blink frequency rises linearly across trials (after artifact cleaning)",
       subtitle = "Blue: loess smooth (span = 0.6) + 95% CI; dashed red: linear fit; points = group M ± SE") +
  coord_cartesian(ylim = c(0, 50)) +
  theme_blink

ggsave("output/figures/blink_trend_cleaned_trajectory.pdf", p, width = 8, height = 5)
ggsave("output/figures/blink_trend_cleaned_trajectory.png", p, width = 8, height = 5, dpi = 200)

cat("-> output/figures/blink_trend_cleaned_trajectory.pdf/png\n")
