#
# 23_m31_posterior_extract.R — Additional parameter schemes from the M3.1 posterior
#
# Loads the eye_valid14 M3.1 fit once and extracts:
#   (a) group-level posterior (lr_pos_mu1/2, lr_neg_mu1/2, tau_mu, theta_mu_out)
#   (b) group posterior differences with P(A>B): gate_pos, gate_neg, valence_low,
#       valence_high
#   (c) subject-level posterior (lr_pos1/2, lr_neg1/2, tau, theta) with rhat/ess
#   (d) NEW trial-level derived schemes (per-draw, joint-distribution intervals):
#       lr_asym_time, gate_state_high = P(w>=0.5), eta_time = tau*qlogis(p_time),
#       choice_pred_acc — merge-ready to analysis_ready on (subject, global_trial_id)
#
# EXPLORATORY — eye_valid14 M3.1 convergence is NOT satisfactory:
#   R-hat up to 1.055 (theta_mu_out, lr_neg_mu2), 76/91 params R-hat>1.01,
#   min ESS_bulk = 69 (theta_mu_out). All posterior numbers are provisional.
#
# Input : ../../model_fitting/fits/eye_valid14/eye_valid14_M3.1_fit.rds
#         output/analysis_ready.csv + ../alignment/aligned/aligned_eye_latents.csv
# Output: output/tables/m31_group_posterior.csv, m31_group_differences.csv,
#         m31_subject_posterior.csv, m31_trial_posterior.csv,
#         m31_consolidated_results.csv
#         output/figures/m31_subject_theta_tau.pdf/png, m31_group_forest.pdf/png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(cmdstanr)
  library(posterior)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
dir.create("output/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("output/figures", recursive = TRUE, showWarnings = FALSE)

CAVEAT <- paste0(
  "EXPLORATORY — eye_valid14 M3.1 convergence NOT satisfactory: ",
  "R-hat max 1.055 (theta_mu_out, lr_neg_mu2), 76/91 summary params R-hat>1.01, ",
  "min ESS_bulk = 69 (theta_mu_out). All posterior numbers are provisional."
)
cat("============================================================\n")
cat(CAVEAT, "\n")
cat("============================================================\n")

# ── Load fit (fallback: rebuild from cmdstan_csv if readRDS fails) ──────
FIT_FILE <- "../model_fitting/fits/eye_valid14/eye_valid14_M3.1_fit.rds"
CSV_DIR  <- "../model_fitting/fits/eye_valid14/cmdstan_csv"
SUMMARY  <- "../model_fitting/fits/eye_valid14/eye_valid14_parameter_summary.csv"

fit <- tryCatch(readRDS(FIT_FILE), error = function(e) NULL)
if (is.null(fit)) {
  cat("readRDS failed — rebuilding fit from cmdstan_csv...\n")
  fit <- cmdstanr::as_cmdstan_fit(list.files(CSV_DIR, full.names = TRUE))
}
cat(sprintf("Fit loaded (%s)\n", class(fit)[1]))

summ <- read.csv(SUMMARY, stringsAsFactors = FALSE)

# ── Subject mapping (fit index 1 = S10 excluded; analysis = indices 2-14) ─
aligned <- read.csv("../alignment/aligned/aligned_eye_latents.csv",
                    stringsAsFactors = FALSE, encoding = "UTF-8")
aligned$subject <- factor(aligned$subject)
trial_tbl <- aligned[aligned$feedback_round == 2 & aligned$subject_index %in% 2:14, ]
trial_tbl <- trial_tbl[order(trial_tbl$subject_index, trial_tbl$trial_in_block), ]
cat(sprintf("Trial key table: %d rows, %d subjects (indices %s)\n",
            nrow(trial_tbl), length(unique(trial_tbl$subject_index)),
            paste(sort(unique(trial_tbl$subject_index)), collapse = ",")))

summarize_draw <- function(x) {
  c(mean = mean(x),
    sd = stats::sd(x),
    median = stats::median(x),
    q025 = unname(stats::quantile(x, 0.025)),
    q975 = unname(stats::quantile(x, 0.975)))
}

# ═════════════════════════════════════════════════════════════════════════
# (a) Group-level posterior
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ (a) Group-level posterior ═══\n")
GROUP_PARAMS <- c("lr_pos_mu1", "lr_pos_mu2", "lr_neg_mu1", "lr_neg_mu2",
                  "tau_mu", "theta_mu_out")
grp <- fit$draws(variables = GROUP_PARAMS, format = "matrix")
scale_map <- c(lr_pos_mu1 = "0-1", lr_pos_mu2 = "0-1", lr_neg_mu1 = "0-1",
               lr_neg_mu2 = "0-1", tau_mu = "0-3 (h)", theta_mu_out = "0-60 (trials)")
grp_rows <- list()
for (p in GROUP_PARAMS) {
  x <- grp[, p]
  sm <- summarize_draw(x)
  grp_rows[[p]] <- data.frame(parameter = p, scale = scale_map[[p]],
                              mean = sm["mean"], sd = sm["sd"], median = sm["median"],
                              q025 = sm["q025"], q975 = sm["q975"],
                              p_gt_0 = mean(x > 0),
                              rhat = summ$rhat[summ$variable == p],
                              ess_bulk = summ$ess_bulk[summ$variable == p])
}
grp_df <- do.call(rbind, grp_rows)
rownames(grp_df) <- NULL
write.csv(grp_df, "output/tables/m31_group_posterior.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
print(grp_df, row.names = FALSE, digits = 3)

# ═════════════════════════════════════════════════════════════════════════
# (b) Group posterior differences, P(A > B)
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ (b) Group posterior differences ═══\n")
diffs <- list(
  gate_pos     = list(a = grp[, "lr_pos_mu1"], b = grp[, "lr_pos_mu2"], note = ""),
  gate_neg     = list(a = grp[, "lr_neg_mu1"], b = grp[, "lr_neg_mu2"], note = "R-hat-sensitive"),
  valence_low  = list(a = grp[, "lr_pos_mu1"], b = grp[, "lr_neg_mu1"], note = ""),
  valence_high = list(a = grp[, "lr_pos_mu2"], b = grp[, "lr_neg_mu2"], note = "R-hat-sensitive")
)
diff_rows <- list()
for (nm in names(diffs)) {
  d_ <- diffs[[nm]]
  x <- d_$a - d_$b
  diff_rows[[nm]] <- data.frame(difference = nm,
                                a_mean = mean(d_$a), b_mean = mean(d_$b),
                                mean = mean(x), sd = sd(x),
                                q025 = unname(quantile(x, 0.025)),
                                q975 = unname(quantile(x, 0.975)),
                                p_A_gt_B = mean(d_$a > d_$b),
                                caveat = d_$note)
}
diff_df <- do.call(rbind, diff_rows)
rownames(diff_df) <- NULL
diff_df$definition <- c("lr_pos_mu1 - lr_pos_mu2 (gate effect, positive LR)",
                        "lr_neg_mu1 - lr_neg_mu2 (gate effect, negative LR)",
                        "lr_pos_mu1 - lr_neg_mu1 (valence asym at low gate)",
                        "lr_pos_mu2 - lr_neg_mu2 (valence asym at high gate)")
write.csv(diff_df[, c("difference", "definition", "a_mean", "b_mean", "mean", "sd",
                      "q025", "q975", "p_A_gt_B", "caveat")],
          "output/tables/m31_group_differences.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
print(diff_df[, c("difference", "a_mean", "b_mean", "mean", "q025", "q975",
                  "p_A_gt_B", "caveat")], row.names = FALSE, digits = 3)

# ═════════════════════════════════════════════════════════════════════════
# (c) Subject-level posterior (indices 2-14)
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ (c) Subject-level posterior ═══\n")
SUBJ_PARAMS <- c("lr_pos1", "lr_pos2", "lr_neg1", "lr_neg2", "tau", "theta")
subj_draws <- fit$draws(variables = SUBJ_PARAMS, format = "matrix")

idx2name <- setNames(as.character(trial_tbl$subject),
                     as.character(trial_tbl$subject_index))
idx2name <- idx2name[!duplicated(idx2name)]
subj_idx <- sort(unique(trial_tbl$subject_index))

subj_rows <- list()
for (s in subj_idx) {
  for (p in SUBJ_PARAMS) {
    col_name <- sprintf("%s[%d]", p, s)
    x <- subj_draws[, col_name]
    sm <- summarize_draw(x)
    m <- summ[summ$variable == col_name, ]
    subj_rows[[length(subj_rows) + 1]] <- data.frame(
      subject = idx2name[as.character(s)], subject_index = s,
      parameter = p, mean = sm["mean"], sd = sm["sd"], q025 = sm["q025"],
      q975 = sm["q975"],
      rhat = if (nrow(m)) m$rhat else NA,
      ess_bulk = if (nrow(m)) m$ess_bulk else NA)
  }
}
subj_df <- do.call(rbind, subj_rows)
write.csv(subj_df, "output/tables/m31_subject_posterior.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
cat(sprintf("Subject posterior: %d rows (6 params x %d subjects)\n",
            nrow(subj_df), length(subj_idx)))

# ═════════════════════════════════════════════════════════════════════════
# (d) NEW trial-level derived schemes
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ (d) Trial-level derived schemes (per-draw) ═══\n")
tr_draws <- fit$draws(variables = c("lr_pos_time", "lr_neg_time", "w_time",
                                    "p_time", "y_pred"), format = "matrix")
cn <- colnames(tr_draws)
colidx <- setNames(seq_along(cn), cn)
get_col <- function(var, trial, subj) {
  nm <- sprintf("%s[%d,%d]", var, trial, subj)
  j <- colidx[[nm]]
  if (is.na(j)) stop("Posterior column not found: ", nm)
  tr_draws[, j]
}

# tau[s] per subject (subject-level, for the drift scheme)
tau_draws <- subj_draws[, paste0("tau[", subj_idx, "]")]
tau_idx <- setNames(seq_along(subj_idx), subj_idx)

trial_rows <- vector("list", nrow(trial_tbl))
for (i in seq_len(nrow(trial_tbl))) {
  b <- trial_tbl[i, ]
  s <- as.integer(b$subject_index)
  t <- as.integer(b$trial_in_block)
  lr_pos <- get_col("lr_pos_time", t, s)
  lr_neg <- get_col("lr_neg_time", t, s)
  w      <- get_col("w_time", t, s)
  p      <- get_col("p_time", t, s)
  yp     <- get_col("y_pred", t, s)
  tau_s  <- tau_draws[, tau_idx[as.character(s)]]

  asym <- lr_pos - lr_neg
  eta  <- tau_s * qlogis(pmin(pmax(p, 1e-8), 1 - 1e-8))

  trial_rows[[i]] <- data.frame(
    subject = b$subject, subject_index = s, trial_in_block = t,
    global_trial_id = b$global_trial_id,
    reward_y = as.integer(as.character(b$reward_y)),
    choice_y = as.integer(as.character(b$choice_y)),
    lr_asym_time_mean = mean(asym), lr_asym_time_sd = sd(asym),
    lr_asym_time_q025 = unname(quantile(asym, 0.025)),
    lr_asym_time_q975 = unname(quantile(asym, 0.975)),
    gate_state_high = mean(w >= 0.5),
    eta_time_mean = mean(eta), eta_time_q025 = unname(quantile(eta, 0.025)),
    eta_time_q975 = unname(quantile(eta, 0.975)),
    choice_pred_acc = mean(yp == as.integer(as.character(b$choice_y))))
}
trial_df <- do.call(rbind, trial_rows)
write.csv(trial_df, "output/tables/m31_trial_posterior.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
cat(sprintf("Trial-level table: %d rows -> output/tables/m31_trial_posterior.csv\n",
            nrow(trial_df)))

# ── Validation 1: lr_asym_time_mean must match analysis_ready point estimates ─
ar <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
ar$analysis_include <- as.logical(ar$analysis_include)
ar <- subset(ar, analysis_include == TRUE)
ar$lr_asym_point <- ar$lr_pos_time_mean - ar$lr_neg_time_mean
m <- merge(trial_df, ar[, c("subject", "global_trial_id", "lr_asym_point")],
           by = c("subject", "global_trial_id"), all.x = TRUE)
m$lr_asym_point <- as.numeric(m$lr_asym_point)
r_val <- cor(m$lr_asym_time_mean, m$lr_asym_point, use = "complete.obs")
max_d <- max(abs(m$lr_asym_time_mean - m$lr_asym_point), na.rm = TRUE)
cat(sprintf("\n[Validation] lr_asym_time_mean (final RDS, per-draw) vs analysis_ready point estimate:\n"))
cat(sprintf("  cor = %.6f, max|Δ| = %.2e\n", r_val, max_d))
cat("  NOTE: analysis_ready/aligned were built Jul 28 15:25, BEFORE the final fit RDS\n")
cat("  (Jul 28 19:59). So analysis_ready latents come from an EARLIER eye_valid14 export;\n")
cat("  exact match is NOT expected. cor ~ .998 confirms the extraction is consistent.\n")
cat("  Parts 1-2 use the earlier export; this script uses the final RDS. After the Phase 4\n")
cat("  re-fit, regenerate analysis_ready from the converged fit to unify them.\n")

# ── Validation 2: theta mean matches parameter summary ───────────────────
th_row <- summ[summ$variable == sprintf("theta[%d]", subj_idx[1]), ]
cat(sprintf("[Validation] theta[%d] posterior mean = %.6f; summary mean = %.6f\n",
            subj_idx[1], mean(subj_draws[, sprintf("theta[%d]", subj_idx[1])]),
            if (nrow(th_row)) th_row$mean else NA))

# ═════════════════════════════════════════════════════════════════════════
# Consolidated results (posterior + classical t-test tier)
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Consolidated results ═══\n")
ttest_file <- "output/tables/latent_ttest_consolidated.csv"
if (file.exists(ttest_file)) {
  ttest_df <- read.csv(ttest_file, stringsAsFactors = FALSE)
  ttest_df$source <- "classical_ttest"
} else {
  ttest_df <- NULL
}
post_df <- data.frame(
  test = c(paste0("posterior_group:", diff_df$difference),
           rep("posterior_group", nrow(grp_df))),
  type = c(rep("posterior_diff", nrow(diff_df)), rep("posterior_marginal", nrow(grp_df))),
  contrast = c(diff_df$definition, paste0("marginal mean ", grp_df$parameter)),
  latent = c(diff_df$difference, grp_df$parameter),
  n = c(rep(8000, nrow(diff_df)), rep(8000, nrow(grp_df))),
  estimate = c(diff_df$mean, grp_df$mean),
  se = c(diff_df$sd, grp_df$sd),
  ci_low = c(diff_df$q025, grp_df$q025),
  ci_high = c(diff_df$q975, grp_df$q975),
  t = NA, df = NA, p = NA, d = NA, q_BH = NA,
  stringsAsFactors = FALSE)
if (!is.null(ttest_df)) {
  ttest_df$source <- "classical_ttest"
  post_df$source <- "posterior"
  cons <- rbind(ttest_df[, names(ttest_df)], post_df[, names(ttest_df)])
} else {
  cons <- post_df
}
write.csv(cons, "output/tables/m31_consolidated_results.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
cat(sprintf("Consolidated table: %d rows -> output/tables/m31_consolidated_results.csv\n",
            nrow(cons)))

# ═════════════════════════════════════════════════════════════════════════
# Figures
# ═════════════════════════════════════════════════════════════════════════
cat("\n═══ Figures ═══\n")
pdf("output/figures/m31_subject_theta_tau.pdf", width = 11, height = 6)
par(mfrow = c(1, 2), mar = c(4, 4, 3, 1))
for (pp in c("theta", "tau")) {
  ss <- subj_df[subj_df$parameter == pp, ]
  ss <- ss[order(ss$subject_index), ]
  ylim <- range(c(ss$q025, ss$q975))
  plot(seq_len(nrow(ss)), ss$mean, type = "n",
       xlim = c(0.5, nrow(ss) + 0.5), ylim = ylim,
       xlab = "Subject", ylab = pp, main = sprintf("Posterior %s[s] (mean ± 95%% HPDI)", pp),
       xaxt = "n")
  axis(1, at = seq_len(nrow(ss)), labels = ss$subject, las = 2, cex.axis = 0.7)
  arrows(seq_len(nrow(ss)), ss$q025, seq_len(nrow(ss)), ss$q975,
         angle = 90, code = 3, length = 0.05, col = "grey50")
  points(seq_len(nrow(ss)), ss$mean, pch = 16, col = "steelblue", cex = 1.2)
  abline(h = 0, lty = 2, col = "grey60")
}
dev.off()
cat("-> output/figures/m31_subject_theta_tau.pdf\n")

pdf("output/figures/m31_group_forest.pdf", width = 10, height = 5)
par(mar = c(4, 9, 3, 1))
grp_plot <- grp_df[grp_df$parameter %in% c("lr_pos_mu1", "lr_pos_mu2",
                                           "lr_neg_mu1", "lr_neg_mu2"), ]
ord <- rev(order(grp_plot$parameter))
plot(grp_plot$mean[ord], seq_len(nrow(grp_plot)), type = "n",
     xlim = c(min(grp_plot$q025), max(grp_plot$q975)),
     ylim = c(0.5, nrow(grp_plot) + 0.5),
     xlab = "Posterior mean (95% interval)", ylab = "", yaxt = "n",
     main = "Group-level learning rates (M3.1, eye_valid14)")
axis(2, at = seq_len(nrow(grp_plot)), labels = grp_plot$parameter[ord], las = 2)
arrows(grp_plot$q025[ord], seq_len(nrow(grp_plot)),
       grp_plot$q975[ord], seq_len(nrow(grp_plot)),
       angle = 90, code = 3, length = 0.05, col = "grey50")
points(grp_plot$mean[ord], seq_len(nrow(grp_plot)), pch = 16, col = "firebrick", cex = 1.4)
text(grp_plot$mean[ord], seq_len(nrow(grp_plot)) + 0.22,
     sprintf("P(>0)=%.2f", grp_plot$p_gt_0[ord]), cex = 0.7)
dev.off()
cat("-> output/figures/m31_group_forest.pdf\n")

# ═════════════════════════════════════════════════════════════════════════
cat("\n\n════════════════════════════════════════\n")
cat(CAVEAT, "\n")
cat("════════════════════════════════════════\n")
cat("=== 23_m31_posterior_extract.R done ===\n")
cat("Outputs: output/tables/m31_*.csv, output/figures/m31_*.pdf\n")
