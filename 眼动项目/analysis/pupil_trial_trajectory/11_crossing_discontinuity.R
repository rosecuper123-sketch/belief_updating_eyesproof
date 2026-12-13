#
# 11_crossing_discontinuity.R — Permutation test for pupil discontinuity at crossing point
#
# Plan D: Within-subject phase-locked averaging + permutation test
#
# Core question: Is there a visible pupil "jump" at the strategy switching point?
#
# Methods:
#   1. Within-subject: lock pupil to crossing_trial_median, compare crossing window
#      vs pre-crossing baseline
#   2. Permutation test: shuffle crossing labels within each subject, build null
#      distribution of deviation at fake crossing points
#   3. Grand-average aligned trajectory with bootstrapped CI
#   4. Binomial test: how many subjects show significant deviation?
#
# DVs: baseline_pupil_mean, decision_pupil_corrected,
#      fb_early_prefb_corrected, fb_mid_prefb_corrected, fb_late_prefb_corrected
#
# Input:  output/analysis_ready.csv
# Output: output/figures/crossing_discontinuity_*.pdf,
#         output/tables/crossing_discontinuity_*.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

set.seed(20260728)

# ── Load data ────────────────────────────────────────────────────────────────
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "trial_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)
df_main <- subset(df, analysis_include == TRUE)

# ── Create alignment variables ──────────────────────────────────────────────
df_main$trial_rel_crossing <- df_main$trial_in_block - df_main$crossing_trial_median
df_main$post_crossing <- df_main$trial_rel_crossing >= 0
df_main$crossing_valid <- df_main$crossing_trial_prob >= 0.5

cat("=== Subject crossing status ===\n")
for (s in levels(df_main$subject)) {
  sub <- df_main[df_main$subject == s, ]
  cat(sprintf("  %s: prob=%.3f, median=%.1f, w_mean=%.4f, p0=%.2f, crossing_valid=%s\n",
              s, sub$crossing_trial_prob[1], sub$crossing_trial_median[1],
              mean(sub$w_time_mean), sub$p0[1], sub$crossing_valid[1]))
}

# ── DVs to analyze ──────────────────────────────────────────────────────────
DV_LIST <- list(
  baseline    = list(var = "baseline_pupil_mean",         label = "Baseline pupil"),
  decision    = list(var = "decision_pupil_corrected",     label = "Decision pupil (corrected)"),
  fb_early    = list(var = "fb_early_prefb_corrected",     label = "FB Early (prefb-corrected)"),
  fb_mid      = list(var = "fb_mid_prefb_corrected",       label = "FB Mid (prefb-corrected)"),
  fb_late     = list(var = "fb_late_prefb_corrected",      label = "FB Late (prefb-corrected)")
)

# ══════════════════════════════════════════════════════════════════════════════
# 1. WITHIN-SUBJECT PHASE-LOCKED ANALYSIS
# ══════════════════════════════════════════════════════════════════════════════
cat("\n===== 1. Within-subject phase-locked analysis =====\n")

df_cross <- subset(df_main, crossing_valid == TRUE & !is.na(trial_rel_crossing))
subjects_valid <- unique(df_cross$subject)
n_subj <- length(subjects_valid)
cat(sprintf("Crossing-valid subjects: %d\n", n_subj))

# Define windows (relative to crossing)
PRE_BASELINE_START <- -10   # far enough before crossing
PRE_BASELINE_END   <- -3    # not too close to crossing
CROSSING_START     <- -2    # crossing window
CROSSING_END       <- 2

# For each subject and each DV, compute:
#   pre_baseline mean & sd, crossing_window mean,
#   deviation = crossing - baseline
#   z-score = deviation / baseline_sd
#   t-test comparing crossing trials vs baseline trials

results_subject <- list()

for (dv_name in names(DV_LIST)) {
  dv <- DV_LIST[[dv_name]]$var
  cat(sprintf("\n--- %s ---\n", DV_LIST[[dv_name]]$label))

  subj_devs <- data.frame(
    subject = subjects_valid,
    pre_mean = NA, pre_sd = NA, pre_n = NA,
    cross_mean = NA, cross_sd = NA, cross_n = NA,
    deviation = NA, z_score = NA,
    t_stat = NA, p_value = NA,
    stringsAsFactors = FALSE
  )

  for (i in seq_along(subjects_valid)) {
    s <- subjects_valid[i]
    sub <- df_cross[df_cross$subject == s, ]

    # Pre-crossing baseline trials
    pre_idx <- sub$trial_rel_crossing >= PRE_BASELINE_START &
               sub$trial_rel_crossing <= PRE_BASELINE_END
    pre_vals <- sub[[dv]][pre_idx]
    pre_vals <- pre_vals[is.finite(pre_vals)]

    # Crossing window trials
    cross_idx <- sub$trial_rel_crossing >= CROSSING_START &
                 sub$trial_rel_crossing <= CROSSING_END
    cross_vals <- sub[[dv]][cross_idx]
    cross_vals <- cross_vals[is.finite(cross_vals)]

    if (length(pre_vals) >= 3 && length(cross_vals) >= 2) {
      pre_mean <- mean(pre_vals)
      pre_sd   <- sd(pre_vals)
      cross_mean <- mean(cross_vals)

      # Pooled SD for z-score
      pooled_sd <- sqrt(((length(pre_vals)-1)*var(pre_vals) +
                         (length(cross_vals)-1)*var(cross_vals)) /
                        (length(pre_vals) + length(cross_vals) - 2))

      subj_devs$pre_mean[i]   <- pre_mean
      subj_devs$pre_sd[i]     <- pre_sd
      subj_devs$pre_n[i]      <- length(pre_vals)
      subj_devs$cross_mean[i] <- cross_mean
      subj_devs$cross_sd[i]   <- sd(cross_vals)
      subj_devs$cross_n[i]    <- length(cross_vals)
      subj_devs$deviation[i]  <- cross_mean - pre_mean
      subj_devs$z_score[i]    <- (cross_mean - pre_mean) / ifelse(pooled_sd > 0, pooled_sd, 1)

      # Welch t-test
      if (length(pre_vals) >= 2 && length(cross_vals) >= 2 && pre_sd > 0) {
        tt <- t.test(cross_vals, pre_vals, var.equal = FALSE)
        subj_devs$t_stat[i] <- tt$statistic
        subj_devs$p_value[i] <- tt$p.value
      }
    }
  }

  # Summary
  valid_n <- sum(!is.na(subj_devs$deviation))
  mean_dev <- mean(subj_devs$deviation, na.rm = TRUE)
  se_dev   <- sd(subj_devs$deviation, na.rm = TRUE) / sqrt(valid_n)

  # One-sample t-test: is mean deviation across subjects ≠ 0?
  if (valid_n >= 5) {
    tt_group <- t.test(subj_devs$deviation, mu = 0)
    cat(sprintf("  Valid subjects: %d/%d\n", valid_n, n_subj))
    cat(sprintf("  Mean deviation: %.2f (SE=%.2f), t(%.0f)=%.3f, p=%.4f\n",
                mean_dev, se_dev, valid_n - 1, tt_group$statistic, tt_group$p.value))

    # Count subjects with nominally significant deviation
    sig_n <- sum(subj_devs$p_value < 0.05, na.rm = TRUE)
    cat(sprintf("  Subjects with p<0.05: %d/%d (binomial p=%.4f)\n",
                sig_n, valid_n, binom.test(sig_n, valid_n, p = 0.05, alternative = "greater")$p.value))
  }

  # Print individual results
  cat("\n  Per-subject deviations:\n")
  for (i in 1:nrow(subj_devs)) {
    if (!is.na(subj_devs$deviation[i])) {
      sig_marker <- ifelse(!is.na(subj_devs$p_value[i]) && subj_devs$p_value[i] < 0.05, "*", " ")
      cat(sprintf("    %s: pre=%.1f (n=%d), cross=%.1f (n=%d), dev=%.1f, z=%.2f, p=%.3f %s\n",
                  subj_devs$subject[i],
                  subj_devs$pre_mean[i], subj_devs$pre_n[i],
                  subj_devs$cross_mean[i], subj_devs$cross_n[i],
                  subj_devs$deviation[i], subj_devs$z_score[i],
                  subj_devs$p_value[i], sig_marker))
    }
  }

  results_subject[[dv_name]] <- subj_devs
}

# ══════════════════════════════════════════════════════════════════════════════
# 2. PERMUTATION TEST — shuffle crossing labels within subjects
# ══════════════════════════════════════════════════════════════════════════════
cat("\n\n===== 2. Permutation test =====\n")

N_PERM <- 2000

permutation_test <- function(df_cross, dv, subjects, n_perm = N_PERM) {
  # Observed mean deviation across subjects
  obs_devs <- numeric(length(subjects))
  for (i in seq_along(subjects)) {
    s <- subjects[i]
    sub <- df_cross[df_cross$subject == s, ]
    pre_idx <- sub$trial_rel_crossing >= PRE_BASELINE_START &
               sub$trial_rel_crossing <= PRE_BASELINE_END
    cross_idx <- sub$trial_rel_crossing >= CROSSING_START &
                 sub$trial_rel_crossing <= CROSSING_END
    pre_vals <- sub[[dv]][pre_idx]
    pre_vals <- pre_vals[is.finite(pre_vals)]
    cross_vals <- sub[[dv]][cross_idx]
    cross_vals <- cross_vals[is.finite(cross_vals)]
    if (length(pre_vals) >= 3 && length(cross_vals) >= 2) {
      obs_devs[i] <- mean(cross_vals) - mean(pre_vals)
    } else {
      obs_devs[i] <- NA
    }
  }
  obs_mean <- mean(obs_devs, na.rm = TRUE)

  # Permutation: shuffle the crossing_trial_median within each subject
  # This keeps the trial structure intact but randomizes where "crossing" is
  null_means <- numeric(n_perm)

  for (p in 1:n_perm) {
    perm_devs <- numeric(length(subjects))
    for (i in seq_along(subjects)) {
      s <- subjects[i]
      sub <- df_cross[df_cross$subject == s, ]
      n_trials <- nrow(sub)

      # Randomly pick a fake crossing point within subject's trial range
      # Use the actual trial_in_block range but avoid edges
      trial_range <- range(sub$trial_in_block, na.rm = TRUE)
      fake_crossing <- sample(
        seq(trial_range[1] + abs(PRE_BASELINE_START) + 2,
            trial_range[2] - CROSSING_END - 2),
        1
      )

      fake_rel <- sub$trial_in_block - fake_crossing

      pre_idx <- fake_rel >= PRE_BASELINE_START & fake_rel <= PRE_BASELINE_END
      cross_idx <- fake_rel >= CROSSING_START & fake_rel <= CROSSING_END

      pre_vals <- sub[[dv]][pre_idx]
      pre_vals <- pre_vals[is.finite(pre_vals)]
      cross_vals <- sub[[dv]][cross_idx]
      cross_vals <- cross_vals[is.finite(cross_vals)]

      if (length(pre_vals) >= 3 && length(cross_vals) >= 2) {
        perm_devs[i] <- mean(cross_vals) - mean(pre_vals)
      } else {
        perm_devs[i] <- NA
      }
    }
    null_means[p] <- mean(perm_devs, na.rm = TRUE)
  }

  # Two-tailed p-value
  p_perm <- mean(abs(null_means) >= abs(obs_mean))

  list(
    obs_mean = obs_mean,
    null_mean = mean(null_means),
    null_sd = sd(null_means),
    p_perm = p_perm,
    null_dist = null_means
  )
}

perm_results <- list()
for (dv_name in names(DV_LIST)) {
  dv <- DV_LIST[[dv_name]]$var
  cat(sprintf("\n%s (%s):\n", DV_LIST[[dv_name]]$label, dv))

  pr <- permutation_test(df_cross, dv, subjects_valid)
  perm_results[[dv_name]] <- pr

  cat(sprintf("  Observed mean deviation: %.2f\n", pr$obs_mean))
  cat(sprintf("  Null mean: %.2f (SD=%.2f)\n", pr$null_mean, pr$null_sd))
  cat(sprintf("  Permutation p (two-tailed): %.4f\n", pr$p_perm))
  cat(sprintf("  Effect size (Cohen's d vs null): %.3f\n",
              (pr$obs_mean - pr$null_mean) / ifelse(pr$null_sd > 0, pr$null_sd, 1)))
}

# ══════════════════════════════════════════════════════════════════════════════
# 3. GRAND-AVERAGE ALIGNED TRAJECTORIES
# ══════════════════════════════════════════════════════════════════════════════
cat("\n\n===== 3. Grand-average aligned trajectories =====\n")

# Compute group mean ± SE at each trial_rel_crossing bin
# Use individual-trial binning with bootstrapped CI

pdf("output/figures/crossing_discontinuity_trajectories.pdf", width = 14, height = 10)
par(mfrow = c(3, 2), mar = c(4, 4, 3, 1))

for (dv_name in names(DV_LIST)) {
  dv <- DV_LIST[[dv_name]]$var

  # Get all valid data
  df_plot <- df_cross[is.finite(df_cross[[dv]]) & is.finite(df_cross$trial_rel_crossing), ]

  # Bin by trial_rel with 2-trial bins
  df_plot$rel_bin <- round(df_plot$trial_rel_crossing / 2) * 2
  agg <- aggregate(df_plot[[dv]], by = list(df_plot$rel_bin),
                   FUN = function(x) c(mean = mean(x, na.rm = TRUE),
                                       se = sd(x, na.rm = TRUE) / sqrt(sum(!is.na(x))),
                                       n = sum(!is.na(x))))
  agg <- agg[order(agg$Group.1), ]

  bins <- agg$Group.1
  means <- agg$x[, "mean"]
  ses   <- agg$x[, "se"]
  ns    <- agg$x[, "n"]

  # Only bins with >= 3 subjects contributing
  # Count unique subjects per bin
  n_subj_per_bin <- sapply(bins, function(b) {
    length(unique(df_plot$subject[df_plot$rel_bin == b & is.finite(df_plot[[dv]])]))
  })
  good <- ns >= 5 & n_subj_per_bin >= 3

  # Plot
  ylim <- c(min(means[good] - 2*ses[good], na.rm = TRUE),
            max(means[good] + 2*ses[good], na.rm = TRUE))
  xlim <- range(bins[good], na.rm = TRUE)

  plot(bins[good], means[good], type = "n",
       xlim = xlim, ylim = ylim,
       main = DV_LIST[[dv_name]]$label,
       xlab = "Trial relative to crossing", ylab = "Pupil (a.u.)",
       cex.main = 0.9)

  # Shade crossing point
  abline(v = 0, lty = 2, col = "red", lwd = 2)

  # Error band (grey)
  polygon(c(bins[good], rev(bins[good])),
          c(means[good] - ses[good], rev(means[good] + ses[good])),
          col = rgb(0.7, 0.7, 0.7, 0.5), border = NA)

  # Mean line
  lines(bins[good], means[good], col = "steelblue", lwd = 2.5)
  points(bins[good], means[good], pch = 16, col = "steelblue",
         cex = sqrt(pmin(ns[good], 30)) / 4)

  # Add pre-crossing baseline reference line
  pre_bin_idx <- which(bins >= PRE_BASELINE_START & bins <= PRE_BASELINE_END)
  if (length(pre_bin_idx) >= 2) {
    pre_ref <- mean(means[pre_bin_idx], na.rm = TRUE)
    abline(h = pre_ref, lty = 3, col = "grey40")
  }

  # Add text: permutation p
  pr <- perm_results[[dv_name]]
  legend("topright",
         legend = sprintf("Permutation p = %.3f\nN subjects = %d",
                          pr$p_perm, n_subj),
         bty = "n", cex = 0.7)
}

# Panel 6: Summary — all DVs normalized (z-scored per subject)
plot(0, type = "n", xlim = c(-20, 40), ylim = c(-0.8, 0.8),
     main = "All windows (within-subject z-scored)",
     xlab = "Trial relative to crossing", ylab = "Z-score",
     cex.main = 0.9)
abline(v = 0, lty = 2, col = "red", lwd = 2)
abline(h = 0, lty = 3, col = "grey60")

colors <- c("steelblue", "darkgreen", "orange", "purple", "brown")
for (di in seq_along(DV_LIST)) {
  dv_name <- names(DV_LIST)[di]
  dv <- DV_LIST[[dv_name]]$var

  # Within-subject z-score
  df_plot$z <- NA
  for (s in subjects_valid) {
    s_idx <- df_plot$subject == s
    s_vals <- df_plot[[dv]][s_idx]
    s_mean <- mean(s_vals, na.rm = TRUE)
    s_sd   <- sd(s_vals, na.rm = TRUE)
    if (s_sd > 0) {
      df_plot$z[s_idx] <- (s_vals - s_mean) / s_sd
    }
  }

  df_plot$rel_bin <- round(df_plot$trial_rel_crossing / 2) * 2
  agg_z <- aggregate(df_plot$z, by = list(df_plot$rel_bin),
                     FUN = function(x) c(mean = mean(x, na.rm = TRUE),
                                         se = sd(x, na.rm = TRUE) / sqrt(sum(!is.na(x)))))
  agg_z <- agg_z[order(agg_z$Group.1), ]

  good_z <- !is.na(agg_z$x[, "mean"]) & agg_z$x[, "se"] < 1.0
  lines(agg_z$Group.1[good_z], agg_z$x[good_z, "mean"],
        col = colors[di], lwd = 2)
  points(agg_z$Group.1[good_z], agg_z$x[good_z, "mean"],
         pch = 16, col = colors[di], cex = 0.5)
}

legend("topright", legend = sapply(DV_LIST, `[[`, "label"),
       col = colors, lty = 1, lwd = 2, cex = 0.55, bty = "n")

dev.off()
cat("-> output/figures/crossing_discontinuity_trajectories.pdf\n")

# ══════════════════════════════════════════════════════════════════════════════
# 4. DETAILED CROSSING-POINT SCATTER
# ══════════════════════════════════════════════════════════════════════════════
cat("\n===== 4. Individual crossing-point visualization =====\n")

pdf("output/figures/crossing_discontinuity_individual.pdf", width = 16, height = 12)

# For each DV, show per-subject pre vs cross comparison
par(mfrow = c(3, 2), mar = c(4, 4, 3, 1))

for (dv_name in names(DV_LIST)) {
  dv <- DV_LIST[[dv_name]]$var
  rd <- results_subject[[dv_name]]

  # Only subjects with valid data
  rd_valid <- rd[!is.na(rd$deviation), ]

  # Paired dot plot: pre_mean vs cross_mean
  plot(0, type = "n",
       xlim = c(1, nrow(rd_valid)),
       ylim = range(c(rd_valid$pre_mean - rd_valid$pre_sd,
                      rd_valid$pre_mean + rd_valid$pre_sd,
                      rd_valid$cross_mean - rd_valid$cross_sd,
                      rd_valid$cross_mean + rd_valid$cross_sd), na.rm = TRUE),
       main = paste(DV_LIST[[dv_name]]$label, "- Pre vs Cross by subject"),
       xlab = "Subject (ordered by crossing_trial_median)", ylab = "Pupil (a.u.)",
       xaxt = "n", cex.main = 0.85)

  # Order by crossing_trial_median
  sub_meta <- unique(df_cross[, c("subject", "crossing_trial_median")])
  rd_valid <- merge(rd_valid, sub_meta, by = "subject")
  rd_valid <- rd_valid[order(rd_valid$crossing_trial_median), ]

  axis(1, at = 1:nrow(rd_valid),
       labels = paste0(rd_valid$subject, "\n(", rd_valid$crossing_trial_median, ")"),
       cex.axis = 0.6, las = 2)

  # Pre baseline (blue)
  arrows(1:nrow(rd_valid) - 0.15, rd_valid$pre_mean - rd_valid$pre_sd,
         1:nrow(rd_valid) - 0.15, rd_valid$pre_mean + rd_valid$pre_sd,
         angle = 90, code = 3, length = 0.03, col = "steelblue")
  points(1:nrow(rd_valid) - 0.15, rd_valid$pre_mean, pch = 16, col = "steelblue", cex = 1.2)

  # Crossing window (red)
  arrows(1:nrow(rd_valid) + 0.15, rd_valid$cross_mean - rd_valid$cross_sd,
         1:nrow(rd_valid) + 0.15, rd_valid$cross_mean + rd_valid$cross_sd,
         angle = 90, code = 3, length = 0.03, col = "darkred")
  points(1:nrow(rd_valid) + 0.15, rd_valid$cross_mean, pch = 16, col = "darkred", cex = 1.2)

  # Mark significant subjects
  sig_idx <- which(rd_valid$p_value < 0.05)
  if (length(sig_idx) > 0) {
    points(sig_idx, rd_valid$cross_mean[sig_idx], pch = 8, col = "gold", cex = 1.5)
  }

  legend("topright", legend = c("Pre-cross baseline", "Crossing window", "p<0.05"),
         pch = c(16, 16, 8), col = c("steelblue", "darkred", "gold"),
         pt.cex = c(1.2, 1.2, 1.5), cex = 0.7, bty = "n")
}

# Summary panel: deviation across DVs
plot(0, type = "n", xlim = c(1, length(DV_LIST)), ylim = c(-200, 200),
     main = "Mean crossing deviation across DVs",
     xlab = "", ylab = "Cross - Pre deviation (a.u.)",
     xaxt = "n", cex.main = 0.9)
abline(h = 0, lty = 2, col = "grey60")

for (di in seq_along(DV_LIST)) {
  dv_name <- names(DV_LIST)[di]
  rd <- results_subject[[dv_name]]
  rd_valid <- rd[!is.na(rd$deviation), ]

  # Individual points
  set.seed(di)
  jitter_x <- jitter(rep(di, nrow(rd_valid)), amount = 0.2)
  points(jitter_x, rd_valid$deviation, pch = 1, col = rgb(0, 0, 0, 0.3), cex = 0.7)

  # Mean ± SE
  mean_dev <- mean(rd_valid$deviation)
  se_dev <- sd(rd_valid$deviation) / sqrt(nrow(rd_valid))
  arrows(di, mean_dev - se_dev, di, mean_dev + se_dev,
         angle = 90, code = 3, length = 0.05, col = "steelblue", lwd = 2)
  points(di, mean_dev, pch = 16, col = "steelblue", cex = 2)

  # Permutation p
  pr <- perm_results[[dv_name]]
  text(di, max(rd_valid$deviation, na.rm = TRUE) + 20,
       sprintf("p=%.3f", pr$p_perm), cex = 0.7, col = ifelse(pr$p_perm < 0.05, "red", "grey40"))
}

axis(1, at = 1:length(DV_LIST), labels = sapply(DV_LIST, `[[`, "label"), cex.axis = 0.55, las = 2)

dev.off()
cat("-> output/figures/crossing_discontinuity_individual.pdf\n")

# ══════════════════════════════════════════════════════════════════════════════
# 5. SENSITIVITY: Narrower/Wider crossing windows
# ══════════════════════════════════════════════════════════════════════════════
cat("\n\n===== 5. Window width sensitivity =====\n")

window_specs <- list(
  narrow  = list(pre = c(-8, -3), cross = c(-1, 1), label = "Narrow (±1)"),
  default = list(pre = c(-10, -3), cross = c(-2, 2), label = "Default (±2)"),
  wide    = list(pre = c(-12, -3), cross = c(-3, 3), label = "Wide (±3)")
)

sensitivity_results <- list()

for (dv_name in names(DV_LIST)) {
  dv <- DV_LIST[[dv_name]]$var
  cat(sprintf("\n%s:\n", DV_LIST[[dv_name]]$label))

  for (ws_name in names(window_specs)) {
    ws <- window_specs[[ws_name]]

    obs_devs <- numeric(length(subjects_valid))
    for (i in seq_along(subjects_valid)) {
      s <- subjects_valid[i]
      sub <- df_cross[df_cross$subject == s, ]
      pre_idx <- sub$trial_rel_crossing >= ws$pre[1] & sub$trial_rel_crossing <= ws$pre[2]
      cross_idx <- sub$trial_rel_crossing >= ws$cross[1] & sub$trial_rel_crossing <= ws$cross[2]
      pre_vals <- sub[[dv]][pre_idx]; pre_vals <- pre_vals[is.finite(pre_vals)]
      cross_vals <- sub[[dv]][cross_idx]; cross_vals <- cross_vals[is.finite(cross_vals)]
      if (length(pre_vals) >= 3 && length(cross_vals) >= 2) {
        obs_devs[i] <- mean(cross_vals) - mean(pre_vals)
      } else { obs_devs[i] <- NA }
    }

    valid_n <- sum(!is.na(obs_devs))
    mean_d <- mean(obs_devs, na.rm = TRUE)
    se_d   <- sd(obs_devs, na.rm = TRUE) / sqrt(valid_n)

    cat(sprintf("  %s: mean=%.2f, SE=%.2f, n=%d\n", ws$label, mean_d, se_d, valid_n))
    sensitivity_results[[paste(dv_name, ws_name, sep = "_")]] <-
      data.frame(dv = dv_name, window = ws_name, label = ws$label,
                 mean_dev = mean_d, se = se_d, n = valid_n,
                 stringsAsFactors = FALSE)
  }
}

# ══════════════════════════════════════════════════════════════════════════════
# 6. EXPORT TABLES
# ══════════════════════════════════════════════════════════════════════════════

# Subject-level deviations
for (dv_name in names(DV_LIST)) {
  rd <- results_subject[[dv_name]]
  write.csv(rd, sprintf("output/tables/crossing_discontinuity_%s.csv", dv_name),
            row.names = FALSE)
}
cat("\n-> output/tables/crossing_discontinuity_*.csv\n")

# Permutation summary
perm_summary <- data.frame(
  dv = names(DV_LIST),
  label = sapply(DV_LIST, `[[`, "label"),
  obs_mean_dev = sapply(perm_results, `[[`, "obs_mean"),
  null_mean = sapply(perm_results, `[[`, "null_mean"),
  null_sd = sapply(perm_results, `[[`, "null_sd"),
  p_perm = sapply(perm_results, `[[`, "p_perm"),
  stringsAsFactors = FALSE
)
write.csv(perm_summary, "output/tables/crossing_discontinuity_permutation.csv", row.names = FALSE)
cat("-> output/tables/crossing_discontinuity_permutation.csv\n")

# ══════════════════════════════════════════════════════════════════════════════
# 7. SUMMARY
# ══════════════════════════════════════════════════════════════════════════════
cat("\n\n========================================\n")
cat("CROSSING DISCONTINUITY ANALYSIS COMPLETE\n")
cat("========================================\n")
cat("\nKey results:\n")
for (i in 1:nrow(perm_summary)) {
  sig <- ifelse(perm_summary$p_perm[i] < 0.05, " **", "")
  sig <- ifelse(perm_summary$p_perm[i] < 0.10, paste0(sig, " (*)"), sig)
  cat(sprintf("  %s: dev=%.1f, p_perm=%.3f%s\n",
              perm_summary$label[i], perm_summary$obs_mean_dev[i],
              perm_summary$p_perm[i], sig))
}
cat("\nOutput:\n")
cat("  output/figures/crossing_discontinuity_trajectories.pdf\n")
cat("  output/figures/crossing_discontinuity_individual.pdf\n")
cat("  output/tables/crossing_discontinuity_*.csv\n")
cat("  output/tables/crossing_discontinuity_permutation.csv\n")
