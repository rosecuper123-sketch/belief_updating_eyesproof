#
# 12_lr_asymmetry_fb_valence.R — LR asymmetry tracking + Feedback valence × crossing
#
# Two complementary analyses testing M3.1's core theoretical claim:
# positive and negative learning rates decay at different rates across the strategy switch.
#
# Analysis 1 (Plan C): LR Asymmetry Tracking
#   - lr_asymmetry = lr_pos_time - lr_neg_time (trial-level pos-neg LR difference)
#   - Does this asymmetry change at crossing? Does pupil track it?
#   - Model: pupil ~ lr_asymmetry_cwc * post_crossing + covariates + (1|subject)
#
# Analysis 2 (Feedback Valence × Crossing):
#   - Split trials by actual reward outcome (reward=1 vs reward=0)
#   - The model uses DIFFERENT LRs for pos vs neg feedback:
#     ap = (1-w)*lr_pos1 + w*lr_pos2  (for reward=1)
#     an = (1-w)*lr_neg1 + w*lr_neg2  (for reward=0)
#   - If lr_pos and lr_neg decay asymmetrically, the pupil gap between
#     positive and negative feedback should change at crossing
#   - Model: pupil ~ reward * post_crossing + covariates + (1|subject)
#
# Input:  output/analysis_ready.csv + aligned_eye_latents.csv (for reward_y)
# Output: output/figures/lr_asymmetry_*.pdf, output/tables/lr_asymmetry_*.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(lmerTest)
library(performance)

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}

set.seed(20260728)

# ── Load & merge data ───────────────────────────────────────────────────────
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "trial_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)

# Merge reward_y from aligned file
aligned <- read.csv("../alignment/aligned/aligned_eye_latents.csv",
                    stringsAsFactors = FALSE, encoding = "UTF-8")
aligned$subject <- factor(aligned$subject)

cat(sprintf("analysis_ready: %d rows, %d subjects\n", nrow(df), length(unique(df$subject))))
cat(sprintf("aligned: %d rows, %d subjects\n", nrow(aligned), length(unique(aligned$subject))))

# Merge reward_y and choice_y
df <- merge(df, aligned[, c("subject", "global_trial_id", "reward_y", "choice_y")],
            by = c("subject", "global_trial_id"), all.x = TRUE)
cat(sprintf("After merge: %d rows, reward_y missing=%d\n",
            nrow(df), sum(is.na(df$reward_y))))

df$reward_y <- factor(df$reward_y, levels = c(0, 1), labels = c("Loss", "Win"))
df_main <- subset(df, analysis_include == TRUE)

# ── Create alignment + asymmetry variables ──────────────────────────────────
df_main$trial_rel_crossing <- df_main$trial_in_block - df_main$crossing_trial_median
df_main$post_crossing <- df_main$trial_rel_crossing >= 0
df_main$crossing_valid <- df_main$crossing_trial_prob >= 0.5

# LR asymmetry: pos - neg difference
# Use raw (non-CWC) values for interpretability; CWC for LMM
df_main$lr_asymmetry <- df_main$lr_pos_time_mean - df_main$lr_neg_time_mean
df_main$lr_asymmetry_cwc <- df_main$lr_pos_time_cwc - df_main$lr_neg_time_cwc

cat("\n=== LR Asymmetry summary ===\n")
cat(sprintf("Mean lr_asymmetry: %.4f (SD=%.4f)\n",
            mean(df_main$lr_asymmetry, na.rm = TRUE),
            sd(df_main$lr_asymmetry, na.rm = TRUE)))
cat(sprintf("Pre-crossing mean: %.4f\n",
            mean(df_main$lr_asymmetry[df_main$crossing_valid & !df_main$post_crossing], na.rm = TRUE)))
cat(sprintf("Post-crossing mean: %.4f\n",
            mean(df_main$lr_asymmetry[df_main$crossing_valid & df_main$post_crossing], na.rm = TRUE)))

# ══════════════════════════════════════════════════════════════════════════════
# ANALYSIS 1: LR Asymmetry Tracking
# ══════════════════════════════════════════════════════════════════════════════
cat("\n========================================\n")
cat("ANALYSIS 1: LR ASYMMETRY TRACKING\n")
cat("========================================\n")

df_cross <- subset(df_main, crossing_valid == TRUE & !is.na(trial_rel_crossing))
subjects_valid <- unique(df_cross$subject)
cat(sprintf("Crossing-valid subjects: %d\n", length(subjects_valid)))

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ── 1a. LR asymmetry trajectory around crossing ─────────────────────────────
cat("\n--- 1a. LR asymmetry trajectory ---\n")

# Per-subject lr_asymmetry around crossing
df_cross$rel_bin <- round(df_cross$trial_rel_crossing / 2) * 2
agg_asym <- aggregate(df_cross$lr_asymmetry,
                      by = list(df_cross$rel_bin, df_cross$post_crossing),
                      FUN = function(x) c(mean = mean(x, na.rm = TRUE),
                                          se = sd(x, na.rm = TRUE) / sqrt(sum(!is.na(x))),
                                          n = sum(!is.na(x))))
names(agg_asym) <- c("rel_bin", "post", "stats")
agg_asym <- agg_asym[order(agg_asym$rel_bin), ]

cat("LR asymmetry by trial bin around crossing:\n")
for (i in 1:nrow(agg_asym)) {
  if (agg_asym$stats[i, "n"] >= 3) {
    cat(sprintf("  rel=%+3d: asym=%.4f (SE=%.4f, n=%d)\n",
                agg_asym$rel_bin[i], agg_asym$stats[i, "mean"],
                agg_asym$stats[i, "se"], agg_asym$stats[i, "n"]))
  }
}

# Does lr_asymmetry itself show a discontinuity at crossing?
# Piecewise model for lr_asymmetry ~ trial_rel
df_cross$post_crossing_num <- as.numeric(df_cross$post_crossing)
m_asym_jump <- lmer(lr_asymmetry ~ 1 + trial_rel_crossing + post_crossing_num +
                     trial_rel_crossing:post_crossing_num + (1 | subject),
                   data = df_cross, REML = FALSE, control = lmer_opt)
cat(sprintf("\nAsymmetry jump at crossing: beta_post=%.5f, t=%.2f, p=%.4f\n",
            fixef(m_asym_jump)["post_crossing_num"],
            summary(m_asym_jump)$coefficients["post_crossing_num", "t value"],
            summary(m_asym_jump)$coefficients["post_crossing_num", "Pr(>|t|)"]))

# ── 1b. Pupil ~ lr_asymmetry * post_crossing ────────────────────────────────
cat("\n--- 1b. Pupil ~ lr_asymmetry * post_crossing ---\n")

FB_DVS <- list(
  fb_early = list(var = "fb_early_prefb_corrected", label = "FB Early (prefb-corr)"),
  fb_mid   = list(var = "fb_mid_prefb_corrected",   label = "FB Mid (prefb-corr)"),
  fb_late  = list(var = "fb_late_prefb_corrected",  label = "FB Late (prefb-corr)")
)

asymmetry_lmm_results <- list()

for (dv_name in names(FB_DVS)) {
  dv <- FB_DVS[[dv_name]]$var
  cat(sprintf("\n%s:\n", FB_DVS[[dv_name]]$label))

  # Complete cases
  vars_needed <- c(dv, "lr_asymmetry_cwc", "post_crossing_num",
                   "trial_rel_crossing", "rt_cwc", "blink_count_trial",
                   "unsigned_pe_cwc")
  df_m <- df_cross[complete.cases(df_cross[, vars_needed]), ]
  cat(sprintf("  N = %d\n", nrow(df_m)))

  # M1: lr_asymmetry main effect only
  m1 <- lmer(as.formula(paste(dv,
      "~ 1 + trial_rel_crossing + lr_asymmetry_cwc + post_crossing_num + rt_cwc + blink_count_trial + unsigned_pe_cwc + (1 | subject)")),
      data = df_m, REML = FALSE, control = lmer_opt)

  # M2: lr_asymmetry × post_crossing interaction
  m2 <- lmer(as.formula(paste(dv,
      "~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num + rt_cwc + blink_count_trial + unsigned_pe_cwc + (1 | subject)")),
      data = df_m, REML = FALSE, control = lmer_opt)

  cat("  M1 (main effects):\n")
  sm1 <- summary(m1)$coefficients
  for (rn in rownames(sm1)) {
    cat(sprintf("    %s: beta=%.3f, t=%.2f, p=%.4f\n", rn, sm1[rn,1], sm1[rn,4], sm1[rn,5]))
  }
  cat(sprintf("    R2m=%.4f, AIC=%.1f\n", r2(m1)$R2_marginal, AIC(m1)))

  cat("  M2 (lr_asymmetry × post_crossing):\n")
  sm2 <- summary(m2)$coefficients
  for (rn in rownames(sm2)) {
    cat(sprintf("    %s: beta=%.3f, t=%.2f, p=%.4f\n", rn, sm2[rn,1], sm2[rn,4], sm2[rn,5]))
  }
  cat(sprintf("    R2m=%.4f, AIC=%.1f\n", r2(m2)$R2_marginal, AIC(m2)))

  # LRT
  lrt_p <- anova(m1, m2)$`Pr(>Chisq)`[2]
  cat(sprintf("  LRT M1 vs M2: p=%.4f\n", lrt_p))

  asymmetry_lmm_results[[dv_name]] <- list(m1 = m1, m2 = m2, lrt_p = lrt_p)
}

# ── 1c. Decision & baseline windows too ─────────────────────────────────────
cat("\n--- 1c. Baseline & Decision windows ---\n")

OTHER_DVS <- list(
  baseline = list(var = "baseline_pupil_mean", label = "Baseline pupil"),
  decision = list(var = "decision_pupil_corrected", label = "Decision pupil")
)

for (dv_name in names(OTHER_DVS)) {
  dv <- OTHER_DVS[[dv_name]]$var
  cat(sprintf("\n%s:\n", OTHER_DVS[[dv_name]]$label))

  vars_needed <- c(dv, "lr_asymmetry_cwc", "post_crossing_num",
                   "trial_rel_crossing", "rt_cwc", "blink_count_trial")
  if (dv_name == "baseline") {
    vars_needed <- setdiff(vars_needed, c("rt_cwc", "blink_count_trial"))
  }
  df_m <- df_cross[complete.cases(df_cross[, vars_needed]), ]

  formula_str <- paste(dv,
      "~ 1 + trial_rel_crossing + lr_asymmetry_cwc * post_crossing_num",
      if (dv_name == "decision") "+ rt_cwc + blink_count_trial" else "",
      "+ (1 | subject)")
  m <- lmer(as.formula(formula_str), data = df_m, REML = FALSE, control = lmer_opt)

  sm <- summary(m)$coefficients
  for (rn in rownames(sm)) {
    cat(sprintf("  %s: beta=%.3f, t=%.2f, p=%.4f\n", rn, sm[rn,1], sm[rn,4], sm[rn,5]))
  }
  cat(sprintf("  R2m=%.4f, AIC=%.1f, N=%d\n", r2(m)$R2_marginal, AIC(m), nrow(df_m)))
}

# ══════════════════════════════════════════════════════════════════════════════
# ANALYSIS 2: Feedback Valence × Crossing Interaction
# ══════════════════════════════════════════════════════════════════════════════
cat("\n\n========================================\n")
cat("ANALYSIS 2: FEEDBACK VALENCE × CROSSING\n")
cat("========================================\n")

# Check reward distribution
cat("\nReward distribution:\n")
cat(sprintf("  Win (reward=1): %d trials\n", sum(df_cross$reward_y == "Win", na.rm = TRUE)))
cat(sprintf("  Loss (reward=0): %d trials\n", sum(df_cross$reward_y == "Loss", na.rm = TRUE)))
cat(sprintf("  Pre-cross Win: %d, Loss: %d\n",
            sum(df_cross$reward_y == "Win" & !df_cross$post_crossing, na.rm = TRUE),
            sum(df_cross$reward_y == "Loss" & !df_cross$post_crossing, na.rm = TRUE)))
cat(sprintf("  Post-cross Win: %d, Loss: %d\n",
            sum(df_cross$reward_y == "Win" & df_cross$post_crossing, na.rm = TRUE),
            sum(df_cross$reward_y == "Loss" & df_cross$post_crossing, na.rm = TRUE)))

# ── 2a. Descriptive: pupil by reward × post_crossing ────────────────────────
cat("\n--- 2a. Descriptive: pupil by reward × crossing phase ---\n")

for (dv_name in names(FB_DVS)) {
  dv <- FB_DVS[[dv_name]]$var
  cat(sprintf("\n%s:\n", FB_DVS[[dv_name]]$label))

  for (phase in c(FALSE, TRUE)) {
    for (rw in c("Loss", "Win")) {
      idx <- df_cross$post_crossing == phase & df_cross$reward_y == rw & !is.na(df_cross$reward_y)
      vals <- df_cross[[dv]][idx]
      vals <- vals[is.finite(vals)]
      label <- if (phase) "Post-cross" else "Pre-cross"
      cat(sprintf("  %s %s: mean=%.1f, SD=%.1f, n=%d\n",
                  label, rw, mean(vals), sd(vals), length(vals)))
    }
  }
}

# ── 2b. LMM: pupil ~ reward * post_crossing ─────────────────────────────────
cat("\n--- 2b. LMM: pupil ~ reward * post_crossing ---\n")

valence_lmm_results <- list()

for (dv_name in names(FB_DVS)) {
  dv <- FB_DVS[[dv_name]]$var
  cat(sprintf("\n%s:\n", FB_DVS[[dv_name]]$label))

  vars_needed <- c(dv, "reward_y", "post_crossing_num", "trial_rel_crossing",
                   "rt_cwc", "blink_count_trial", "unsigned_pe_cwc", "subject")
  df_v <- df_cross[complete.cases(df_cross[, vars_needed]), ]
  cat(sprintf("  N = %d\n", nrow(df_v)))

  # M1: reward + post_crossing main effects (control for PE)
  m1 <- lmer(as.formula(paste(dv,
      "~ 1 + trial_rel_crossing + reward_y + post_crossing_num + rt_cwc + blink_count_trial + unsigned_pe_cwc + (1 | subject)")),
      data = df_v, REML = FALSE, control = lmer_opt)

  # M2: reward × post_crossing interaction
  m2 <- lmer(as.formula(paste(dv,
      "~ 1 + trial_rel_crossing + reward_y * post_crossing_num + rt_cwc + blink_count_trial + unsigned_pe_cwc + (1 | subject)")),
      data = df_v, REML = FALSE, control = lmer_opt)

  cat("  M1 (main effects):\n")
  sm1 <- summary(m1)$coefficients
  for (rn in rownames(sm1)) {
    cat(sprintf("    %s: beta=%.2f, t=%.2f, p=%.4f\n", rn, sm1[rn,1], sm1[rn,4], sm1[rn,5]))
  }
  cat(sprintf("    R2m=%.4f, AIC=%.1f\n", r2(m1)$R2_marginal, AIC(m1)))

  cat("  M2 (reward × post_crossing):\n")
  sm2 <- summary(m2)$coefficients
  for (rn in rownames(sm2)) {
    cat(sprintf("    %s: beta=%.2f, t=%.2f, p=%.4f\n", rn, sm2[rn,1], sm2[rn,4], sm2[rn,5]))
  }
  cat(sprintf("    R2m=%.4f, AIC=%.1f\n", r2(m2)$R2_marginal, AIC(m2)))

  # LRT
  lrt_p <- anova(m1, m2)$`Pr(>Chisq)`[2]
  cat(sprintf("  LRT M1 vs M2: p=%.4f\n", lrt_p))

  # Simple slopes: reward effect pre vs post
  cat("  Simple slopes (Win - Loss pupil difference):\n")
  for (phase in c(FALSE, TRUE)) {
    sub_v <- df_v[df_v$post_crossing == phase, ]
    # Simple LM for the reward effect within this phase
    m_sub <- lm(as.formula(paste(dv, "~ reward_y")), data = sub_v)
    sm_sub <- summary(m_sub)$coefficients
    label <- if (phase) "Post-cross" else "Pre-cross"
    win_eff <- sm_sub["reward_yWin", ]
    cat(sprintf("    %s: Win-Loss=%.2f, t=%.2f, p=%.4f, n=%d\n",
                label, win_eff[1], win_eff[3], win_eff[4], nrow(sub_v)))
  }

  valence_lmm_results[[dv_name]] <- list(m1 = m1, m2 = m2, lrt_p = lrt_p)
}

# ── 2c. Simple valence effect (without crossing) ────────────────────────────
cat("\n--- 2c. Main effect of reward valence (all trials, ignoring crossing) ---\n")

for (dv_name in names(FB_DVS)) {
  dv <- FB_DVS[[dv_name]]$var
  vars_needed <- c(dv, "reward_y", "trial_cwc", "rt_cwc", "blink_count_trial",
                   "unsigned_pe_cwc", "subject")
  df_v <- df_main[complete.cases(df_main[, vars_needed]), ]

  m_valence <- lmer(as.formula(paste(dv,
      "~ 1 + trial_cwc + reward_y + rt_cwc + blink_count_trial + unsigned_pe_cwc + (1 | subject)")),
      data = df_v, REML = FALSE, control = lmer_opt)
  sm <- summary(m_valence)$coefficients
  cat(sprintf("%s: Win-Loss beta=%.2f, t=%.2f, p=%.4f (N=%d)\n",
              FB_DVS[[dv_name]]$label,
              sm["reward_yWin", 1], sm["reward_yWin", 4], sm["reward_yWin", 5], nrow(df_v)))
}

# ══════════════════════════════════════════════════════════════════════════════
# VISUALIZATIONS
# ══════════════════════════════════════════════════════════════════════════════

# ── Figure 1: LR asymmetry trajectory around crossing ───────────────────────
pdf("output/figures/lr_asymmetry_trajectory.pdf", width = 12, height = 5)
par(mfrow = c(1, 2), mar = c(4, 4, 3, 1))

# Left: Group mean LR asymmetry
agg_asym <- aggregate(df_cross$lr_asymmetry,
                      by = list(df_cross$rel_bin),
                      FUN = function(x) c(mean = mean(x, na.rm = TRUE),
                                          se = sd(x, na.rm = TRUE) / sqrt(sum(!is.na(x))),
                                          n = sum(!is.na(x))))
agg_asym <- agg_asym[order(agg_asym$Group.1), ]
good <- agg_asym$x[, "n"] >= 5

plot(agg_asym$Group.1[good], agg_asym$x[good, "mean"], type = "n",
     xlab = "Trial relative to crossing", ylab = "LR Asymmetry (pos - neg)",
     main = "LR Asymmetry around crossing (group mean ± SE)")
abline(v = 0, lty = 2, col = "red", lwd = 2)
arrows(agg_asym$Group.1[good], agg_asym$x[good, "mean"] - agg_asym$x[good, "se"],
       agg_asym$Group.1[good], agg_asym$x[good, "mean"] + agg_asym$x[good, "se"],
       angle = 90, code = 3, length = 0.03, col = "grey60")
lines(agg_asym$Group.1[good], agg_asym$x[good, "mean"], col = "steelblue", lwd = 2.5)
points(agg_asym$Group.1[good], agg_asym$x[good, "mean"], pch = 16, col = "steelblue")

# Right: Per-subject smooths
plot(0, type = "n",
     xlim = range(df_cross$trial_rel_crossing, na.rm = TRUE),
     ylim = range(df_cross$lr_asymmetry, na.rm = TRUE),
     xlab = "Trial relative to crossing", ylab = "LR Asymmetry (pos - neg)",
     main = "Per-subject LR Asymmetry")
abline(v = 0, lty = 2, col = "red", lwd = 2)
for (s in subjects_valid) {
  sub <- df_cross[df_cross$subject == s, ]
  sub <- sub[order(sub$trial_rel_crossing), ]
  sub_cc <- sub[complete.cases(sub[, c("lr_asymmetry", "trial_rel_crossing")]), ]
  if (nrow(sub_cc) >= 10) {
    lines(sub_cc$trial_rel_crossing, sub_cc$lr_asymmetry,
          col = rgb(0, 0, 0, 0.4), lwd = 1, type = "l")
  }
}
dev.off()
cat("-> output/figures/lr_asymmetry_trajectory.pdf\n")

# ── Figure 2: Pupil ~ lr_asymmetry scatter with post_crossing split ─────────
pdf("output/figures/lr_asymmetry_pupil_scatter.pdf", width = 14, height = 5)
par(mfrow = c(1, 3), mar = c(4, 4, 3, 1))

for (dv_name in names(FB_DVS)) {
  dv <- FB_DVS[[dv_name]]$var
  dv_label <- FB_DVS[[dv_name]]$label

  df_plot <- df_cross[complete.cases(df_cross[, c(dv, "lr_asymmetry_cwc", "post_crossing")]), ]

  plot(df_plot$lr_asymmetry_cwc, df_plot[[dv]],
       type = "n",
       xlab = "LR Asymmetry (CWC)", ylab = dv_label,
       main = dv_label)

  # Pre-crossing
  pre <- df_plot[!df_plot$post_crossing, ]
  points(pre$lr_asymmetry_cwc, pre[[dv]], pch = 1, col = rgb(0, 0, 1, 0.2), cex = 0.6)
  if (nrow(pre) > 10) {
    abline(lm(pre[[dv]] ~ pre$lr_asymmetry_cwc), col = "blue", lwd = 2)
  }

  # Post-crossing
  post <- df_plot[df_plot$post_crossing, ]
  points(post$lr_asymmetry_cwc, post[[dv]], pch = 1, col = rgb(1, 0, 0, 0.2), cex = 0.6)
  if (nrow(post) > 10) {
    abline(lm(post[[dv]] ~ post$lr_asymmetry_cwc), col = "red", lwd = 2)
  }

  legend("topright",
         legend = c(sprintf("Pre (r=%.3f)", cor(pre$lr_asymmetry_cwc, pre[[dv]], use = "complete")),
                    sprintf("Post (r=%.3f)", cor(post$lr_asymmetry_cwc, post[[dv]], use = "complete"))),
         col = c("blue", "red"), lty = 1, lwd = 2, cex = 0.7, bty = "n")
}
dev.off()
cat("-> output/figures/lr_asymmetry_pupil_scatter.pdf\n")

# ── Figure 3: Feedback valence × crossing ───────────────────────────────────
pdf("output/figures/fb_valence_crossing.pdf", width = 14, height = 8)
par(mfrow = c(2, 3), mar = c(4, 4, 3, 1))

for (dv_name in names(FB_DVS)) {
  dv <- FB_DVS[[dv_name]]$var

  # Aggregate
  df_v <- df_cross[complete.cases(df_cross[, c(dv, "reward_y", "post_crossing")]), ]
  agg <- aggregate(df_v[[dv]],
                   by = list(post = df_v$post_crossing, reward = df_v$reward_y),
                   FUN = function(x) c(mean = mean(x), se = sd(x) / sqrt(length(x)), n = length(x)))

  # Barplot-like display
  x_pos <- c(0.8, 1.2, 1.8, 2.2)  # Pre-Loss, Pre-Win, Post-Loss, Post-Win
  means <- c(agg$x[agg$post == FALSE & agg$reward == "Loss", "mean"],
             agg$x[agg$post == FALSE & agg$reward == "Win", "mean"],
             agg$x[agg$post == TRUE & agg$reward == "Loss", "mean"],
             agg$x[agg$post == TRUE & agg$reward == "Win", "mean"])
  ses <- c(agg$x[agg$post == FALSE & agg$reward == "Loss", "se"],
           agg$x[agg$post == FALSE & agg$reward == "Win", "se"],
           agg$x[agg$post == TRUE & agg$reward == "Loss", "se"],
           agg$x[agg$post == TRUE & agg$reward == "Win", "se"])

  ylim <- c(min(means - 2*ses), max(means + 2*ses))
  plot(0, type = "n", xlim = c(0.5, 2.5), ylim = ylim,
       main = FB_DVS[[dv_name]]$label,
       xlab = "", ylab = "Pupil (prefb-corrected, a.u.)", xaxt = "n")
  axis(1, at = c(1, 2), labels = c("Pre-crossing", "Post-crossing"))

  # Connect lines (pre-post for each valence)
  for (rw in c("Loss", "Win")) {
    rw_means <- c(agg$x[agg$post == FALSE & agg$reward == rw, "mean"],
                  agg$x[agg$post == TRUE & agg$reward == rw, "mean"])
    rw_ses <- c(agg$x[agg$post == FALSE & agg$reward == rw, "se"],
                agg$x[agg$post == TRUE & agg$reward == rw, "se"])
    col <- if (rw == "Win") "darkgreen" else "darkred"
    lines(c(0.85, 1.85), rw_means, col = col, lwd = 2)
    arrows(c(0.85, 1.85), rw_means - rw_ses,
           c(0.85, 1.85), rw_means + rw_ses,
           angle = 90, code = 3, length = 0.05, col = col, lwd = 1.5)
    points(c(0.85, 1.85), rw_means, pch = 16, col = col, cex = 1.5)
  }

  legend("topright", legend = c("Win (reward=1)", "Loss (reward=0)"),
         col = c("darkgreen", "darkred"), pch = 16, lty = 1, cex = 0.7, bty = "n")

  # Add interaction p-value
  vr <- valence_lmm_results[[dv_name]]
  text(1.5, ylim[2], sprintf("reward×post p=%.3f", vr$lrt_p),
       cex = 0.8, font = ifelse(vr$lrt_p < 0.10, 2, 1))
}

# Bottom row: asymmetry scatter pre vs post, and pupil by reward
# Panel 4: lr_asymmetry pre vs post boxplot-like
df_v2 <- df_cross[complete.cases(df_cross[, c("lr_asymmetry", "post_crossing")]), ]
pre_asym <- df_v2$lr_asymmetry[!df_v2$post_crossing]
post_asym <- df_v2$lr_asymmetry[df_v2$post_crossing]

boxplot(list(Pre = pre_asym, Post = post_asym),
        main = "LR Asymmetry pre vs post crossing",
        ylab = "LR Asymmetry (pos - neg)", col = c("steelblue", "coral"))
tt <- t.test(pre_asym, post_asym)
legend("topright", legend = sprintf("t=%.2f, p=%.4f", tt$statistic, tt$p.value), bty = "n", cex = 0.8)

# Panel 5: Decision window by reward
dv <- "decision_pupil_corrected"
df_v3 <- df_cross[complete.cases(df_cross[, c(dv, "reward_y", "post_crossing")]), ]
agg3 <- aggregate(df_v3[[dv]],
                  by = list(post = df_v3$post_crossing, reward = df_v3$reward_y),
                  FUN = function(x) c(mean = mean(x), se = sd(x) / sqrt(length(x))))
means3 <- c(agg3$x[agg3$post == FALSE & agg3$reward == "Loss", "mean"],
            agg3$x[agg3$post == FALSE & agg3$reward == "Win", "mean"],
            agg3$x[agg3$post == TRUE & agg3$reward == "Loss", "mean"],
            agg3$x[agg3$post == TRUE & agg3$reward == "Win", "mean"])
ses3 <- c(agg3$x[agg3$post == FALSE & agg3$reward == "Loss", "se"],
          agg3$x[agg3$post == FALSE & agg3$reward == "Win", "se"],
          agg3$x[agg3$post == TRUE & agg3$reward == "Loss", "se"],
          agg3$x[agg3$post == TRUE & agg3$reward == "Win", "se"])

ylim3 <- c(min(means3 - 2*ses3), max(means3 + 2*ses3))
plot(0, type = "n", xlim = c(0.5, 2.5), ylim = ylim3,
     main = "Decision pupil by reward × crossing",
     xlab = "", ylab = "Decision pupil (corrected, a.u.)", xaxt = "n")
axis(1, at = c(1, 2), labels = c("Pre-crossing", "Post-crossing"))
for (rw in c("Loss", "Win")) {
  rw_means <- c(agg3$x[agg3$post == FALSE & agg3$reward == rw, "mean"],
                agg3$x[agg3$post == TRUE & agg3$reward == rw, "mean"])
  rw_ses <- c(agg3$x[agg3$post == FALSE & agg3$reward == rw, "se"],
              agg3$x[agg3$post == TRUE & agg3$reward == rw, "se"])
  col <- if (rw == "Win") "darkgreen" else "darkred"
  lines(c(0.85, 1.85), rw_means, col = col, lwd = 2)
  arrows(c(0.85, 1.85), rw_means - rw_ses, c(0.85, 1.85), rw_means + rw_ses,
         angle = 90, code = 3, length = 0.05, col = col, lwd = 1.5)
  points(c(0.85, 1.85), rw_means, pch = 16, col = col, cex = 1.5)
}
legend("topright", legend = c("Win", "Loss"), col = c("darkgreen", "darkred"),
       pch = 16, lty = 1, cex = 0.7, bty = "n")

# Panel 6: Baseline by reward
dv <- "baseline_pupil_mean"
df_v4 <- df_cross[complete.cases(df_cross[, c(dv, "reward_y", "post_crossing")]), ]
agg4 <- aggregate(df_v4[[dv]],
                  by = list(post = df_v4$post_crossing, reward = df_v4$reward_y),
                  FUN = function(x) c(mean = mean(x), se = sd(x) / sqrt(length(x))))
means4 <- c(agg4$x[agg4$post == FALSE & agg4$reward == "Loss", "mean"],
            agg4$x[agg4$post == FALSE & agg4$reward == "Win", "mean"],
            agg4$x[agg4$post == TRUE & agg4$reward == "Loss", "mean"],
            agg4$x[agg4$post == TRUE & agg4$reward == "Win", "mean"])
ses4 <- c(agg4$x[agg4$post == FALSE & agg4$reward == "Loss", "se"],
          agg4$x[agg4$post == FALSE & agg4$reward == "Win", "se"],
          agg4$x[agg4$post == TRUE & agg4$reward == "Loss", "se"],
          agg4$x[agg4$post == TRUE & agg4$reward == "Win", "se"])

ylim4 <- c(min(means4 - 2*ses4), max(means4 + 2*ses4))
plot(0, type = "n", xlim = c(0.5, 2.5), ylim = ylim4,
     main = "Baseline pupil by reward × crossing",
     xlab = "", ylab = "Baseline pupil (a.u.)", xaxt = "n")
axis(1, at = c(1, 2), labels = c("Pre-crossing", "Post-crossing"))
for (rw in c("Loss", "Win")) {
  rw_means <- c(agg4$x[agg4$post == FALSE & agg4$reward == rw, "mean"],
                agg4$x[agg4$post == TRUE & agg4$reward == rw, "mean"])
  rw_ses <- c(agg4$x[agg4$post == FALSE & agg4$reward == rw, "se"],
              agg4$x[agg4$post == TRUE & agg4$reward == rw, "se"])
  col <- if (rw == "Win") "darkgreen" else "darkred"
  lines(c(0.85, 1.85), rw_means, col = col, lwd = 2)
  arrows(c(0.85, 1.85), rw_means - rw_ses, c(0.85, 1.85), rw_means + rw_ses,
         angle = 90, code = 3, length = 0.05, col = col, lwd = 1.5)
  points(c(0.85, 1.85), rw_means, pch = 16, col = col, cex = 1.5)
}
legend("topright", legend = c("Win", "Loss"), col = c("darkgreen", "darkred"),
       pch = 16, lty = 1, cex = 0.7, bty = "n")

dev.off()
cat("-> output/figures/fb_valence_crossing.pdf\n")

# ── Figure 4: Per-subject reward sensitivity pre vs post ────────────────────
pdf("output/figures/fb_valence_individual.pdf", width = 12, height = 8)
par(mfrow = c(2, 2), mar = c(4, 4, 3, 1))

for (dv_name in c("fb_early", "fb_mid", "fb_late")) {
  dv <- FB_DVS[[dv_name]]$var
  dv_label <- FB_DVS[[dv_name]]$label

  # Per-subject Win-Loss difference pre and post
  subj_diffs <- data.frame(
    subject = subjects_valid,
    pre_diff = NA, post_diff = NA,
    stringsAsFactors = FALSE
  )

  for (i in seq_along(subjects_valid)) {
    s <- subjects_valid[i]
    sub <- df_cross[df_cross$subject == s & complete.cases(df_cross[, c(dv, "reward_y")]), ]

    pre_sub <- sub[!sub$post_crossing, ]
    post_sub <- sub[sub$post_crossing, ]

    if (sum(pre_sub$reward_y == "Win") >= 2 && sum(pre_sub$reward_y == "Loss") >= 2) {
      subj_diffs$pre_diff[i] <- mean(pre_sub[[dv]][pre_sub$reward_y == "Win"]) -
                                 mean(pre_sub[[dv]][pre_sub$reward_y == "Loss"])
    }
    if (sum(post_sub$reward_y == "Win") >= 2 && sum(post_sub$reward_y == "Loss") >= 2) {
      subj_diffs$post_diff[i] <- mean(post_sub[[dv]][post_sub$reward_y == "Win"]) -
                                  mean(post_sub[[dv]][post_sub$reward_y == "Loss"])
    }
  }

  subj_diffs <- subj_diffs[complete.cases(subj_diffs), ]

  plot(0, type = "n", xlim = c(1, nrow(subj_diffs)), ylim = range(c(subj_diffs$pre_diff, subj_diffs$post_diff), na.rm = TRUE),
       main = dv_label, xlab = "Subject", ylab = "Win - Loss pupil diff", xaxt = "n")
  axis(1, at = 1:nrow(subj_diffs), labels = subj_diffs$subject, cex.axis = 0.7)

  for (i in 1:nrow(subj_diffs)) {
    lines(c(i - 0.15, i + 0.15), c(subj_diffs$pre_diff[i], subj_diffs$post_diff[i]),
          col = "grey50")
    points(i - 0.15, subj_diffs$pre_diff[i], pch = 16, col = "steelblue", cex = 1.2)
    points(i + 0.15, subj_diffs$post_diff[i], pch = 16, col = "coral", cex = 1.2)
  }
  abline(h = 0, lty = 2, col = "grey60")

  # Paired t-test
  if (nrow(subj_diffs) >= 5) {
    tt <- t.test(subj_diffs$pre_diff, subj_diffs$post_diff, paired = TRUE)
    legend("topright",
           legend = c(sprintf("Pre mean=%.1f", mean(subj_diffs$pre_diff)),
                      sprintf("Post mean=%.1f", mean(subj_diffs$post_diff)),
                      sprintf("paired t=%.2f, p=%.3f", tt$statistic, tt$p.value)),
           col = c("steelblue", "coral", NA), pch = c(16, 16, NA),
           pt.cex = c(1.2, 1.2, NA), cex = 0.7, bty = "n")
  }
}

# Panel 4: correlation of Win-Loss sensitivity change with crossing_trial_median
plot(0, type = "n", xlim = c(1, 3), ylim = c(-1, 1),
     main = "Correlation: Δ(Win-Loss) ~ crossing_trial_median",
     xlab = "FB Window", ylab = "r(Δ sensitivity, crossing_median)", xaxt = "n")
axis(1, at = 1:3, labels = c("Early", "Mid", "Late"))
abline(h = 0, lty = 2, col = "grey60")

for (di in 1:3) {
  dv_name <- c("fb_early", "fb_mid", "fb_late")[di]
  dv <- FB_DVS[[dv_name]]$var

  subj_diffs <- data.frame(subject = subjects_valid, pre_diff = NA, post_diff = NA)
  for (i in seq_along(subjects_valid)) {
    s <- subjects_valid[i]
    sub <- df_cross[df_cross$subject == s & complete.cases(df_cross[, c(dv, "reward_y")]), ]
    pre_sub <- sub[!sub$post_crossing, ]
    post_sub <- sub[sub$post_crossing, ]
    if (sum(pre_sub$reward_y == "Win") >= 2 && sum(pre_sub$reward_y == "Loss") >= 2) {
      subj_diffs$pre_diff[i] <- mean(pre_sub[[dv]][pre_sub$reward_y == "Win"]) -
                                 mean(pre_sub[[dv]][pre_sub$reward_y == "Loss"])
    }
    if (sum(post_sub$reward_y == "Win") >= 2 && sum(post_sub$reward_y == "Loss") >= 2) {
      subj_diffs$post_diff[i] <- mean(post_sub[[dv]][post_sub$reward_y == "Win"]) -
                                  mean(post_sub[[dv]][post_sub$reward_y == "Loss"])
    }
  }
  subj_diffs$delta <- subj_diffs$post_diff - subj_diffs$pre_diff
  subj_diffs <- merge(subj_diffs,
                      unique(df_cross[, c("subject", "crossing_trial_median")]),
                      by = "subject")

  r_val <- cor(subj_diffs$delta, subj_diffs$crossing_trial_median, use = "complete.obs")
  points(di, r_val, pch = 16, col = "steelblue", cex = 2)
  text(di, r_val + sign(r_val)*0.15, sprintf("r=%.3f", r_val), cex = 0.7)
}

dev.off()
cat("-> output/figures/fb_valence_individual.pdf\n")

# ══════════════════════════════════════════════════════════════════════════════
# EXPORT TABLES
# ══════════════════════════════════════════════════════════════════════════════

# LR asymmetry LMM results
asymmetry_export <- data.frame(
  window = character(), term = character(),
  Estimate = numeric(), SE = numeric(), t = numeric(), p = numeric(),
  model = character(), stringsAsFactors = FALSE
)

for (dv_name in names(FB_DVS)) {
  res <- asymmetry_lmm_results[[dv_name]]
  for (model_name in c("m1", "m2")) {
    m <- res[[model_name]]
    coefs <- as.data.frame(summary(m)$coefficients)
    coefs$term <- rownames(coefs)
    coefs$window <- FB_DVS[[dv_name]]$label
    coefs$model <- model_name
    names(coefs)[1:5] <- c("Estimate", "SE", "df", "t", "p")
    asymmetry_export <- rbind(asymmetry_export,
                              coefs[, c("window", "term", "Estimate", "SE", "t", "p", "model")])
  }
}
write.csv(asymmetry_export, "output/tables/lr_asymmetry_lmm.csv", row.names = FALSE)

# Feedback valence LMM results
valence_export <- data.frame(
  window = character(), term = character(),
  Estimate = numeric(), SE = numeric(), t = numeric(), p = numeric(),
  model = character(), stringsAsFactors = FALSE
)

for (dv_name in names(FB_DVS)) {
  res <- valence_lmm_results[[dv_name]]
  for (model_name in c("m1", "m2")) {
    m <- res[[model_name]]
    coefs <- as.data.frame(summary(m)$coefficients)
    coefs$term <- rownames(coefs)
    coefs$window <- FB_DVS[[dv_name]]$label
    coefs$model <- model_name
    names(coefs)[1:5] <- c("Estimate", "SE", "df", "t", "p")
    valence_export <- rbind(valence_export,
                            coefs[, c("window", "term", "Estimate", "SE", "t", "p", "model")])
  }
}
write.csv(valence_export, "output/tables/fb_valence_crossing_lmm.csv", row.names = FALSE)

cat("-> output/tables/lr_asymmetry_lmm.csv\n")
cat("-> output/tables/fb_valence_crossing_lmm.csv\n")

# ══════════════════════════════════════════════════════════════════════════════
# SUMMARY
# ══════════════════════════════════════════════════════════════════════════════
cat("\n\n========================================\n")
cat("LR ASYMMETRY + FEEDBACK VALENCE ANALYSIS COMPLETE\n")
cat("========================================\n")

cat("\nKey results — LR Asymmetry Tracking:\n")
for (dv_name in names(FB_DVS)) {
  res <- asymmetry_lmm_results[[dv_name]]
  sm <- summary(res$m2)$coefficients
  ia_term <- "lr_asymmetry_cwc:post_crossing_num"
  if (ia_term %in% rownames(sm)) {
    cat(sprintf("  %s: asymmetry×post β=%.3f, t=%.2f, p=%.4f, LRT p=%.4f\n",
                FB_DVS[[dv_name]]$label, sm[ia_term, 1], sm[ia_term, 4],
                sm[ia_term, 5], res$lrt_p))
  }
}

cat("\nKey results — Feedback Valence × Crossing:\n")
for (dv_name in names(FB_DVS)) {
  res <- valence_lmm_results[[dv_name]]
  sm <- summary(res$m2)$coefficients
  ia_term <- "reward_yWin:post_crossing_num"
  if (ia_term %in% rownames(sm)) {
    cat(sprintf("  %s: reward×post β=%.2f, t=%.2f, p=%.4f, LRT p=%.4f\n",
                FB_DVS[[dv_name]]$label, sm[ia_term, 1], sm[ia_term, 4],
                sm[ia_term, 5], res$lrt_p))
  }
}

cat("\nOutput:\n")
cat("  output/figures/lr_asymmetry_trajectory.pdf\n")
cat("  output/figures/lr_asymmetry_pupil_scatter.pdf\n")
cat("  output/figures/fb_valence_crossing.pdf\n")
cat("  output/figures/fb_valence_individual.pdf\n")
cat("  output/tables/lr_asymmetry_lmm.csv\n")
cat("  output/tables/fb_valence_crossing_lmm.csv\n")
