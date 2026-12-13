#
# 16_mitp_export.R — Model-Implied Transition Probability (MITP) from posterior θ draws
#
# Phase 4 of the advanced pupil–model joint analysis.
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# DEFINITION (per design):
#   L_pre[t]  = evidence accumulator at the start of trial t (before its feedback)
#   L_post[t] = L_pre[t] + reward·inc_r1 + (1−reward)·inc_r0     (deterministic, per M3.1.stan)
#   cross_{s,t,d} = 1{ (L_pre−θ_d)(L_post−θ_d) <= 0 }            (boundary product==0 => cross=1)
#   MITP_{s,t}     = mean over posterior θ draws d of cross_{s,t,d}
#   MITP_up/down   = P(L_pre<θ<L_post) / P(L_pre>θ>L_post)       (strict, direction split)
#   MITP_signed    = MITP_up − MITP_down
#
# IMPORTANT — θ is used as a full posterior distribution (NOT the posterior mean),
# and L_pre/L_post are recomputed DETERMINISTICALLY from rewards + p0 (no draws needed).
#
# CONVERGENCE GATE:
#   This uses the existing 2000-chain fit (alignment/fits/full_analysis). Per its
#   diagnose.txt, rank-normalized split R-hat > 1.01 for theta[1,3..14] and for many
#   w_time/lr_time parameters. ALL MITP results are therefore EXPLORATORY —
#   MODEL CONVERGENCE NOT YET SATISFACTORY. Do not report as confirmatory.
#
# Inputs:
#   alignment/fits/full_analysis/full_analysis_M3.1_fit.rds   (posterior draws)
#   alignment/fits/full_analysis/full_analysis_M3.1_summary.csv (θ identifiability)
#   alignment/aligned/aligned_eye_latents.csv                 (behavior + latents + global_trial_id)
#
# Outputs:
#   output/advanced/data/mitp_trial_level.csv          (subject × trial: MITP up/down/signed + L_pre/L_post)
#   output/advanced/data/mitp_qc_subject.csv           (per-subject QC summary)
#   output/advanced/data/mitp_validation.csv           (MITP vs existing crossing_trial_prob)
#   output/advanced/tables/theta_identifiability.csv   (θ mean/sd/rhat/ess per subject)
#   output/advanced/figures/fig_mitp_distribution_by_subject.pdf/png
#   output/advanced/figures/fig_mitp_trial_heatmap.pdf/png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressMessages({
  library(cmdstanr)
  library(dplyr)
  library(tidyr)
  library(ggplot2)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
DIR_ADV <- file.path(ROOT, "output", "advanced")
for (d in c("data", "tables", "figures", "models", "qc")) {
  dir.create(file.path(DIR_ADV, d), showWarnings = FALSE, recursive = TRUE)
}

FIT_FILE    <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/fits/full_analysis/full_analysis_M3.1_fit.rds"
SUMMARY_FILE <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/fits/full_analysis/full_analysis_M3.1_summary.csv"
ALIGNED_FILE <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/aligned/aligned_eye_latents.csv"
for (f in c(FIT_FILE, SUMMARY_FILE, ALIGNED_FILE)) if (!file.exists(f)) stop("Missing input: ", f)

EXPLORATORY <- "EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY"
cat("==== MITP export (Phase 4) ====\n")
cat("Convergence gate: ", EXPLORATORY, "\n", sep = "")

# ---- 1. Aligned behavior + latents (base table) ----
aligned <- read.csv(ALIGNED_FILE, stringsAsFactors = FALSE, encoding = "UTF-8")
names(aligned)[1] <- "subject"  # strip possible BOM in first column name
# Only feedback round 2 (M3.1 scope)
aligned <- subset(aligned, feedback_round == 2)
cat(sprintf("Aligned feedback-round-2 rows: %d (subjects=%d)\n",
            nrow(aligned), length(unique(aligned$subject))))
if (anyDuplicated(aligned[c("subject", "trial_in_block")]))
  stop("Duplicate subject/trial keys in aligned file")

# Deterministic L reconstruction needs reward + p0 per subject
if (!"reward_y" %in% names(aligned)) stop("No reward_y column")
if (!"p0" %in% names(aligned)) stop("No p0 column")
if (!"subject_index" %in% names(aligned)) stop("No subject_index column")

# ---- 2. Posterior θ draws (full distribution, NOT posterior mean) ----
cat("Loading fit draws (may take ~1 min)...\n")
t0 <- proc.time()
fit <- readRDS(FIT_FILE)
cat(sprintf("Fit loaded in %.1f s\n", (proc.time() - t0)[["elapsed"]]))

# Request ALL theta columns from the fit (nSubjects=14; includes S10 which has
# no eye data). Indices are parsed from the column names, so no hardcoding.
th <- fit$draws(variables = "theta", format = "matrix")
theta_vars <- colnames(th)
subj_idx_in_fit <- as.integer(sub("theta\\[(\\d+)\\]", "\\1", theta_vars))
n_draws <- nrow(th)
cat(sprintf("θ draws: %d draws, subject indices in fit: %s\n",
            n_draws, paste(subj_idx_in_fit, collapse = ",")))

theta_by_subj <- lapply(theta_vars, function(v) as.numeric(th[, v]))
names(theta_by_subj) <- as.character(subj_idx_in_fit)

# ---- 3. Deterministic L_pre / L_post per subject × trial ----
build_L <- function(reward, p0) {
  inc_r1 <- log(0.5) - log(p0)
  inc_r0 <- log(0.5) - log(1 - p0)
  n <- length(reward)
  L_pre <- numeric(n); L_post <- numeric(n)
  L <- 0
  for (t in seq_len(n)) {
    L_pre[t] <- L
    L <- L + reward[t] * inc_r1 + (1 - reward[t]) * inc_r0
    L_post[t] <- L
  }
  list(L_pre = L_pre, L_post = L_post)
}

aligned$L_pre <- NA_real_
aligned$L_post <- NA_real_
aligned$MITP <- NA_real_
aligned$MITP_up <- NA_real_
aligned$MITP_down <- NA_real_
aligned$MITP_signed <- NA_real_

for (s_idx in unique(aligned$subject_index)) {
  idx <- which(aligned$subject_index == s_idx)
  if (!length(idx)) next
  rw <- aligned$reward_y[idx]
  p0 <- unique(aligned$p0[idx])
  if (length(p0) != 1) stop("Inconsistent p0 for subject index ", s_idx)
  L <- build_L(rw, p0)
  aligned$L_pre[idx] <- L$L_pre
  aligned$L_post[idx] <- L$L_post

  k_theta <- as.character(s_idx)
  if (!k_theta %in% names(theta_by_subj)) stop("No θ draws for subject_index ", s_idx)
  theta_vec <- theta_by_subj[[k_theta]]
  A <- outer(L$L_pre, theta_vec, "-")
  B <- outer(L$L_post, theta_vec, "-")
  aligned$MITP[idx]       <- rowMeans(A * B <= 0)                 # boundary product==0 => cross
  aligned$MITP_up[idx]    <- rowMeans(A < 0 & B > 0)
  aligned$MITP_down[idx]  <- rowMeans(A > 0 & B < 0)
  aligned$MITP_signed[idx] <- aligned$MITP_up[idx] - aligned$MITP_down[idx]
}
rm(th, A, B); gc()   # keep theta_by_subj for validation section

# ---- 4. Cross-check against model-derived L_time_mean ----
# L_time[t] is the accumulator at the point where w_time[t] is evaluated = L_pre[t].
L_chk <- aligned %>%
  filter(is.finite(L_time_mean)) %>%
  summarise(max_abs_diff_L = max(abs(L_pre - L_time_mean), na.rm = TRUE),
            cor_L = suppressWarnings(cor(L_pre, L_time_mean)))
cat(sprintf("\nL validation vs L_time_mean: max|Δ|=%.6f, cor=%.6f\n",
            L_chk$max_abs_diff_L, L_chk$cor_L))
if (L_chk$max_abs_diff_L > 1e-6) warning("L reconstruction disagrees with L_time_mean > 1e-6")

# ---- 4b. θ identifiability summary (needed by validation below) ----
summ <- read.csv(SUMMARY_FILE, stringsAsFactors = FALSE)
theta_summary <- summ[grepl("^theta\\[", summ$variable), c("variable", "mean", "sd", "rhat", "ess_bulk", "ess_tail")]
theta_summary$subject_index <- as.integer(sub("theta\\[(\\d+)\\]", "\\1", theta_summary$variable))
theta_summary <- theta_summary[order(theta_summary$subject_index), ]

# ---- 5. Validation ----
# (a) θ posterior mean reproduces theta[.] mean from the summary.csv (verifies the
#     exact θ column is extracted and aligned to the right subject).
# (b) First-passage reproduction: recompute the subject-level "strategy-switch
#     trial" = first trial where the evidence accumulator reaches θ, and compare
#     with the independently-derived crossing_trial_subject.csv (03b). MITP is a
#     per-trial crossing probability; crossing_* in the derived file are FIRST-
#     PASSAGE statistics (a different quantity), so they validate the θ+L
#     machinery rather than MITP itself.
th_mean_rep <- data.frame(subject_index = subj_idx_in_fit,
                          theta_mean_draws = vapply(theta_by_subj, mean, numeric(1)))
th_mean_rep <- merge(th_mean_rep, theta_summary[, c("subject_index", "mean")],
                     by = "subject_index")
th_mean_rep$theta_mean_diff <- th_mean_rep$theta_mean_draws - th_mean_rep$mean
cat(sprintf("\nθ posterior mean vs summary.csv: max|Δ| = %.8f\n",
            max(abs(th_mean_rep$theta_mean_diff))))
write.csv(th_mean_rep, file.path(DIR_ADV, "data", "theta_mean_validation.csv"), row.names = FALSE)
if (max(abs(th_mean_rep$theta_mean_diff)) > 1e-6) stop("θ draw extraction misaligned")

CROSS_FILE <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/derived/full_analysis_crossing_trial_subject.csv"
if (file.exists(CROSS_FILE)) {
  cross_subj <- read.csv(CROSS_FILE, stringsAsFactors = FALSE)
  first_cross <- data.frame()
  for (s_idx in unique(aligned$subject_index)) {
    idx <- which(aligned$subject_index == s_idx)
    theta_vec <- theta_by_subj[[as.character(s_idx)]]
    # first trial where L_post reaches θ (strategy-switch first-passage, rising)
    fc <- vapply(seq_len(n_draws), function(d) {
      t <- which(aligned$L_post[idx] >= theta_vec[d])
      if (length(t)) t[1] else NA_real_
    }, numeric(1))
    first_cross <- rbind(first_cross, data.frame(
      subject_index = s_idx,
      n_draws = sum(is.finite(fc)),
      fc_mean = mean(fc, na.rm = TRUE),
      fc_median = median(fc, na.rm = TRUE),
      fc_sd = sd(fc, na.rm = TRUE),
      fc_q025 = as.numeric(quantile(fc, 0.025, na.rm = TRUE)),
      fc_q050 = as.numeric(quantile(fc, 0.50, na.rm = TRUE)),
      fc_q100 = as.numeric(quantile(fc, 0.975, na.rm = TRUE)),
      fc_min = min(fc, na.rm = TRUE),
      fc_max = max(fc, na.rm = TRUE)))
  }
  fp <- merge(first_cross,
              cross_subj[, c("subject_index", "crossing_mean", "crossing_median",
                             "crossing_sd", "crossing_q025", "crossing_q050",
                             "crossing_q100", "crossing_min", "crossing_max")],
              by = "subject_index", all.x = TRUE)
  fp$diff_mean <- fp$fc_mean - fp$crossing_mean
  fp$diff_median <- fp$fc_median - fp$crossing_median
  write.csv(fp, file.path(DIR_ADV, "data", "mitp_validation.csv"), row.names = FALSE)
  cat(sprintf("First-passage vs 03b: max|Δmean| = %.3f, max|Δmedian| = %.3f (N=%d valid subjects)\n",
              max(abs(fp$diff_mean), na.rm = TRUE),
              max(abs(fp$diff_median), na.rm = TRUE),
              sum(is.finite(fp$crossing_mean))))
  print(as.data.frame(fp[, c("subject_index", "fc_mean", "crossing_mean",
                             "fc_median", "crossing_median", "diff_mean", "diff_median")]),
        digits = 4, row.names = FALSE)
  if (max(abs(fp$diff_median), na.rm = TRUE) > 1)
    cat("NOTE: first-passage differs from 03b by >1 trial (definitional variant); see below.\n")
}

# ---- 6. Identifiability QC on θ (mandatory) ----
# (theta_summary created in section 4b above)
write.csv(theta_summary, file.path(DIR_ADV, "tables", "theta_identifiability.csv"), row.names = FALSE)
cat("\nθ identifiability (R-hat>1.01 count):",
    sum(theta_summary$rhat > 1.01, na.rm = TRUE), "/", nrow(theta_summary), "subjects\n")

# ---- 7. Per-subject MITP QC ----
safe_cor <- function(x, y) {
  z <- tryCatch(suppressWarnings(cor(x, y, use = "complete.obs")),
                error = function(e) NA_real_, warning = function(w) NA_real_)
  if (length(z) != 1) NA_real_ else z
}
qc_subj <- aligned %>%
  group_by(subject, subject_index) %>%
  summarise(n_trials = n(),
            mitp_mean = mean(MITP, na.rm = TRUE),
            mitp_sd = sd(MITP, na.rm = TRUE),
            mitp_min = min(MITP, na.rm = TRUE),
            mitp_max = max(MITP, na.rm = TRUE),
            n_mitp_gt_0_5 = sum(MITP > 0.5, na.rm = TRUE),
            n_mitp_gt_0_25 = sum(MITP > 0.25, na.rm = TRUE),
            cor_mitp_w = safe_cor(MITP, w_time_mean),
            cor_mitp_upe = safe_cor(MITP, unsigned_pe_mean),
            cor_mitp_trial = safe_cor(MITP, trial_in_block),
            .groups = "drop")
write.csv(qc_subj, file.path(DIR_ADV, "data", "mitp_qc_subject.csv"), row.names = FALSE)
cat("\n===== Per-subject MITP QC =====\n")
print(as.data.frame(qc_subj), digits = 3, row.names = FALSE)

# ---- 8. Figures ----
theme_adv <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(), legend.position = "bottom")

g1 <- ggplot(qc_subj, aes(x = subject, y = mitp_mean)) +
  geom_col(fill = "steelblue") +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  labs(x = "Subject", y = "Mean MITP (posterior crossing probability)",
       title = "MITP by subject (feedback round 2)") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig_mitp_distribution_by_subject.png"), g1, width = 8, height = 4, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig_mitp_distribution_by_subject.pdf"), g1, width = 8, height = 4)

g2 <- ggplot(aligned, aes(x = trial_in_block, y = subject, fill = MITP)) +
  geom_tile() +
  scale_fill_viridis_c(option = "C", limits = c(0, 1)) +
  labs(x = "Trial in block", y = "Subject", fill = "MITP",
       title = "MITP heatmap: subject × trial (feedback round 2)") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig_mitp_trial_heatmap.png"), g2, width = 8, height = 5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig_mitp_trial_heatmap.pdf"), g2, width = 8, height = 5)

# ---- 9. Write trial-level MITP table ----
mitp_out <- aligned[, c("subject", "subject_index", "global_trial_id", "trial_in_block",
                        "feedback_round", "reward_y", "p0",
                        "L_pre", "L_post", "MITP", "MITP_up", "MITP_down", "MITP_signed",
                        "w_time_mean", "unsigned_pe_mean", "trial_valid")]
mitp_out <- mitp_out[order(mitp_out$subject_index, mitp_out$trial_in_block), ]
write.csv(mitp_out, file.path(DIR_ADV, "data", "mitp_trial_level.csv"), row.names = FALSE)
cat(sprintf("\n-> output/advanced/data/mitp_trial_level.csv (%d rows)\n", nrow(mitp_out)))

cat("\n===== MITP global summary =====\n")
cat(sprintf("Analysis subjects: %d (eye-valid; S26 has zero MITP by construction)\n",
            length(unique(aligned$subject))))
cat(sprintf("MITP mean=%.4f, sd=%.4f, range [%.4f, %.4f]\n",
            mean(aligned$MITP, na.rm = TRUE), sd(aligned$MITP, na.rm = TRUE),
            min(aligned$MITP, na.rm = TRUE), max(aligned$MITP, na.rm = TRUE)))

cat("\nNOTE:", EXPLORATORY, "\n")
cat("=== 16_mitp_export.R done ===\n")
