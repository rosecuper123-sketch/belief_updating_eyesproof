#
# 17_mitp_pupil_analysis.R — Does Model-Implied Transition Probability (MITP)
# explain feedback-locked pupil BEYOND unsigned prediction error?  (H3)
#
# Phase 5 of the advanced pupil–model joint analysis.
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# Two complementary analyses:
#  (A) Timepoint-level inference (Scheme A, same machinery as 15_cluster_permutation.R):
#        pupil_prefb_corrected ~ MITP_z + unsigned_pe_z + w_z + pe_x_w +
#                               reward + trial_z + rt_z + gaze_x_mean + gaze_y_mean
#      per subject × time bin → β_MITP(t), β_uPE(t) → group one-sample t →
#      exact 2^12 sign-flip cluster permutation (null = global max cluster mass
#      across {MITP, uPE} × both signs → FWER over time × 2 effects).
#      PRIMARY effect: β_MITP(t). uPE is the control effect.
#  (B) GAMM model comparison (Surprise vs Transition), same complete-case set:
#        M_surprise   = reward + trial_z + rt_z + s(t) + s(t,by=upe_z) +
#                       s(t,by=w_z) + s(t,by=pe_x_w) + re/fs randoms
#        M_transition = M_surprise + s(t, by=MITP_z)
#      Report ΔAIC/ΔBIC and the MITP smooth test.
#
# MITP_z is within-subject centered + z-scaled at the TRIAL level (matching the
# CWC+z convention used by 13_feedback_timecourse_prepare.py for the other
# predictors), then expanded to time bins.
#
# CONVERGENCE GATE: uses the existing 2000-chain fit. θ/w/lr R-hat > 1.01 for
# most subjects (see 16_mitp_export.R). ALL MITP results are EXPLORATORY —
# MODEL CONVERGENCE NOT YET SATISFACTORY.
#
# Inputs:
#   output/advanced/data/feedback_timecourse_100hz.csv   (Phase 1)
#   output/advanced/data/mitp_trial_level.csv            (Phase 4)
# Outputs:
#   data/mitp_timepoint_beta_summary.csv  data/mitp_timepoint_group_t.csv
#   data/mitp_cluster_permutation_results.csv  data/mitp_null_max_mass_distribution.csv
#   data/mitp_gamm_model_comparison.csv  tables/mitp_edf_smooth_tests.csv
#   models/mitp_gamm_surprise_fit.rds  models/mitp_gamm_transition_fit.rds
#   figures/fig7_mitp_beta_timecourse.png/pdf  figures/fig8_surprise_vs_transition.png/pdf
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressMessages({
  library(mgcv)
  library(ggplot2)
  library(dplyr)
  library(tidyr)
  library(patchwork)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
DIR_ADV <- file.path(ROOT, "output", "advanced")
for (d in c("data", "tables", "figures", "models")) {
  dir.create(file.path(DIR_ADV, d), showWarnings = FALSE, recursive = TRUE)
}
TC_FILE  <- file.path(DIR_ADV, "data", "feedback_timecourse_100hz.csv")
MITP_FILE <- file.path(DIR_ADV, "data", "mitp_trial_level.csv")
for (f in c(TC_FILE, MITP_FILE)) if (!file.exists(f)) stop("Missing input: ", f)

EXPLORATORY <- "EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY"
cat("==== MITP × pupil analysis (Phase 5, H3) ====\n")
cat("Convergence gate: ", EXPLORATORY, "\n", sep = "")

# ---- 1. Load + trial-level CWC+z for MITP ----
tc <- read.csv(TC_FILE, stringsAsFactors = FALSE, encoding = "UTF-8")
names(tc)[1] <- "subject"
mitp <- read.csv(MITP_FILE, stringsAsFactors = FALSE)
for (v in c("MITP", "MITP_up", "MITP_down", "MITP_signed")) {
  m <- ave(mitp[[v]], mitp$subject, FUN = function(x) mean(x, na.rm = TRUE))
  s <- ave(mitp[[v]], mitp$subject, FUN = function(x) stats::sd(x, na.rm = TRUE))
  mitp[[paste0(v, "_z")]] <- (mitp[[v]] - m) / s
}

tc$trial_valid <- as.logical(tc$trial_valid)
tc$bin_valid <- as.logical(tc$bin_valid)
dat <- merge(tc, mitp[, c("subject", "global_trial_id",
                          "MITP", "MITP_z", "MITP_up", "MITP_up_z",
                          "MITP_down", "MITP_down_z", "MITP_signed", "MITP_signed_z")],
             by = c("subject", "global_trial_id"), all.x = TRUE)
dat <- subset(dat, trial_valid == TRUE & bin_valid == TRUE)

mcols <- c("pupil_prefb_corrected", "MITP_z", "unsigned_pe_z", "w_z", "pe_x_w",
           "reward", "trial_z", "rt_z", "gaze_x_mean", "gaze_y_mean",
           "time_from_feedback_ms", "subject")
dat <- dat[complete.cases(dat[, mcols]), ]
dat$subject <- factor(dat$subject)
cat(sprintf("Analysis rows: %d (subjects=%d)\n", nrow(dat), nlevels(dat$subject)))
cat("Analysis subjects:", paste(sort(unique(dat$subject)), collapse = " "), "\n")

# ---- 2. Per-subject × timepoint regression ----
time_grid <- sort(unique(dat$time_from_feedback_ms))
subjects <- levels(dat$subject)
N <- length(subjects)

EFFECTS <- c("MITP_z" = "beta_MITP", "unsigned_pe_z" = "beta_uPE")
beta_list <- lapply(EFFECTS, function(e) matrix(NA_real_, nrow = N, ncol = length(time_grid)))
names(beta_list) <- EFFECTS
estimable <- matrix(FALSE, nrow = N, ncol = length(time_grid))

cat("\nRunning per-subject × timepoint regressions (MITP + uPE)...\n")
for (si in seq_along(subjects)) {
  sdat <- droplevels(subset(dat, subject == subjects[si]))
  for (ti in seq_along(time_grid)) {
    td <- subset(sdat, time_from_feedback_ms == time_grid[ti])
    if (nrow(td) < 20) next
    mm <- tryCatch(model.matrix(~ MITP_z + unsigned_pe_z + w_z + pe_x_w + reward +
                                  trial_z + rt_z + gaze_x_mean + gaze_y_mean, data = td),
                   error = function(e) NULL)
    if (is.null(mm)) next
    if (qr(mm)$rank < ncol(mm)) next
    fit <- tryCatch(lm(pupil_prefb_corrected ~ MITP_z + unsigned_pe_z + w_z + pe_x_w +
                         reward + trial_z + rt_z + gaze_x_mean + gaze_y_mean,
                       data = td), error = function(e) NULL)
    if (is.null(fit)) next
    cf <- coef(fit)
    if (any(is.na(cf))) next
    se <- summary(fit)$coefficients[, 2]
    if (any(!is.finite(se)) || any(se == 0)) next
    estimable[si, ti] <- TRUE
    for (e in names(EFFECTS)) beta_list[[EFFECTS[[e]]]][si, ti] <- cf[[e]]
  }
}
cat(sprintf("Estimable cells: %.1f%%\n", 100 * mean(estimable, na.rm = TRUE)))

# ---- 3. Group t per timepoint (observed) ----
group_t <- data.frame()
for (e in names(EFFECTS)) {
  B <- beta_list[[EFFECTS[[e]]]]
  tvals <- apply(B, 2, function(x) {
    x <- x[is.finite(x)]
    if (length(x) < 3) return(NA_real_)
    m <- mean(x); s <- sd(x)
    if (!is.finite(s) || s == 0) NA_real_ else m / (s / sqrt(length(x)))
  })
  group_t <- rbind(group_t, data.frame(
    effect = EFFECTS[[e]], time_from_feedback_ms = time_grid, t = tvals,
    df = N - 1, p = 2 * pt(-abs(tvals), df = N - 1)))
}
write.csv(group_t, file.path(DIR_ADV, "data", "mitp_timepoint_group_t.csv"), row.names = FALSE)

beta_long <- do.call(rbind, lapply(names(EFFECTS), function(e) {
  df2 <- as.data.frame(beta_list[[EFFECTS[[e]]]])
  names(df2) <- time_grid
  df2$subject <- subjects
  tidyr::pivot_longer(df2, all_of(as.character(time_grid)),
                      names_to = "time_from_feedback_ms", values_to = "beta") |>
    mutate(time_from_feedback_ms = as.numeric(time_from_feedback_ms),
           effect = EFFECTS[[e]])
}))
beta_long$estimable <- rep(as.vector(estimable), times = length(EFFECTS))
write.csv(beta_long, file.path(DIR_ADV, "data", "mitp_timepoint_beta_summary.csv"), row.names = FALSE)

# ---- 4. Scheme A sign-flip cluster permutation (2 effects: MITP, uPE) ----
detect_clusters <- function(tvals, tcrit) {
  tvals[is.na(tvals)] <- 0
  sign <- ifelse(tvals > 0, 1L, ifelse(tvals < 0, -1L, 0L))
  over <- (abs(tvals) >= tcrit) & (sign != 0L)
  code <- ifelse(over, sign, 0L)
  r <- rle(code)
  ends <- cumsum(r$lengths); starts <- ends - r$lengths + 1L
  masses <- numeric(0); starts_keep <- integer(0); ends_keep <- integer(0); signs_keep <- integer(0)
  for (k in seq_along(r$lengths)) {
    if (r$values[k] == 0L) next
    idx <- starts[k]:ends[k]
    masses <- c(masses, sum(abs(tvals[idx]))); starts_keep <- c(starts_keep, starts[k])
    ends_keep <- c(ends_keep, ends[k]); signs_keep <- c(signs_keep, r$values[k])
  }
  if (length(masses) == 0) return(NULL)
  data.frame(start_idx = starts_keep, end_idx = ends_keep,
             start_ms = time_grid[starts_keep], end_ms = time_grid[ends_keep],
             sign = signs_keep, mass = masses)
}

tcrit_prim <- qt(1 - 0.0125, df = N - 1)  # two-sided p<.025 (primary; per-side 0.0125)
tcrit_sens <- qt(1 - 0.025, df = N - 1)   # sensitivity p<.05 (per-side 0.025)
cat(sprintf("\nCluster-forming t-critical: primary(2-side 0.025)=%.3f, sens=%.3f\n",
            tcrit_prim, tcrit_sens))

se_t <- sapply(EFFECTS, function(e) {
  B <- beta_list[[e]]
  apply(B, 2, function(x) {
    x <- x[is.finite(x)]
    if (length(x) < 3) return(NA_real_)
    s <- sd(x)
    if (!is.finite(s) || s == 0) NA_real_ else s / sqrt(length(x))
  })
}, USE.NAMES = TRUE)

n_eff <- length(EFFECTS)
finite_mask <- array(FALSE, dim = c(N, length(time_grid), n_eff))
B_mat <- array(0, dim = c(N, length(time_grid), n_eff))
for (ei in 1:n_eff) {
  B_mat[, , ei] <- beta_list[[ei]]
  finite_mask[, , ei] <- is.finite(B_mat[, , ei])
}
B_mat[is.na(B_mat)] <- 0

sign_patterns <- as.matrix(expand.grid(rep(list(c(-1L, 1L)), N)))
nperm <- nrow(sign_patterns)
cat(sprintf("Exact enumeration: 2^%d = %d sign-flip permutations (2 effects in null)\n",
            N, nperm))

t_for_perm <- function(flips) {
  tvals <- matrix(NA_real_, nrow = length(time_grid), ncol = n_eff)
  for (ei in 1:n_eff) {
    num <- colSums(B_mat[, , ei] * flips)
    cnt <- colSums(finite_mask[, , ei])
    tvals[, ei] <- (num / pmax(cnt, 1)) / se_t[, ei]
  }
  tvals
}

t_obs <- t_for_perm(rep(1L, N))
obs_clusters <- lapply(1:n_eff, function(ei) detect_clusters(t_obs[, ei], tcrit_prim))
obs_clusters_sens <- lapply(1:n_eff, function(ei) detect_clusters(t_obs[, ei], tcrit_sens))

null_max <- numeric(nperm)
for (pi in seq_len(nperm)) {
  t_perm <- t_for_perm(sign_patterns[pi, ])
  gmax <- 0
  for (ei in 1:n_eff) {
    cl <- detect_clusters(t_perm[, ei], tcrit_prim)
    if (!is.null(cl)) gmax <- max(gmax, max(cl$mass))
  }
  null_max[pi] <- gmax
  if (pi %% 2000 == 0) cat(sprintf("  perm %d/%d (null max so far %.1f)\n",
                                   pi, nperm, max(null_max)))
}
write.csv(data.frame(max_cluster_mass = null_max),
          file.path(DIR_ADV, "data", "mitp_null_max_mass_distribution.csv"), row.names = FALSE)
cat(sprintf("Permutations done. Null max mass: median=%.2f max=%.2f\n",
            median(null_max), max(null_max)))

res_list <- list()
for (ei in 1:n_eff) {
  cl <- obs_clusters[[ei]]
  if (is.null(cl)) next
  cl$effect <- names(EFFECTS)[ei]
  cl$corrected_p <- vapply(cl$mass, function(m) mean(null_max >= m), numeric(1))
  cl$significant <- cl$corrected_p < 0.05
  res_list[[length(res_list) + 1]] <- cl
}
results <- do.call(rbind, res_list)
if (is.null(results)) {
  cat("\nNo observed clusters at the primary threshold.\n")
  results <- data.frame(effect = character(), start_ms = numeric(), end_ms = numeric(),
                        sign = integer(), mass = numeric(), corrected_p = numeric(),
                        significant = logical())
} else {
  write.csv(results, file.path(DIR_ADV, "data", "mitp_cluster_permutation_results.csv"),
            row.names = FALSE)
  cat("\n===== MITP cluster permutation results (primary p<.025) =====\n")
  print(results %>% arrange(effect, start_ms), digits = 4)
  cat("\nSensitivity-threshold (p<.05) cluster counts:\n")
  for (ei in 1:n_eff) cat(sprintf("  %s: %d clusters\n", names(EFFECTS)[ei],
                                  if (is.null(obs_clusters_sens[[ei]])) 0 else nrow(obs_clusters_sens[[ei]])))
}

# ---- 5. GAMM model comparison (Surprise vs Transition) ----
datg <- droplevels(dat)
base_smooths <- "s(time_from_feedback_ms, k=16) +
  s(time_from_feedback_ms, by=unsigned_pe_z, k=16) +
  s(time_from_feedback_ms, by=w_z, k=16) +
  s(time_from_feedback_ms, by=pe_x_w, k=16) +
  s(subject, bs='re') + s(time_from_feedback_ms, subject, bs='fs', k=6)"
f_surprise <- as.formula(paste("pupil_prefb_corrected ~ reward + trial_z + rt_z +",
                               base_smooths))
f_transition <- as.formula(paste("pupil_prefb_corrected ~ reward + trial_z + rt_z +",
                                 base_smooths, "+ s(time_from_feedback_ms, by=MITP_z, k=16)"))

cat("\n===== GAMM model comparison (Surprise vs Transition) =====\n")
m_surprise <- bam(f_surprise, data = datg, method = "fREML", discrete = TRUE)
m_transition <- bam(f_transition, data = datg, method = "fREML", discrete = TRUE)
saveRDS(m_surprise, file.path(DIR_ADV, "models", "mitp_gamm_surprise_fit.rds"))
saveRDS(m_transition, file.path(DIR_ADV, "models", "mitp_gamm_transition_fit.rds"))

cmp <- data.frame(
  model = c("M_surprise (uPE+state)", "M_transition (+ MITP)"),
  AIC = c(AIC(m_surprise), AIC(m_transition)),
  BIC = c(BIC(m_surprise), BIC(m_transition)),
  logLik = c(as.numeric(logLik(m_surprise)), as.numeric(logLik(m_transition))),
  edf_total = c(sum(m_surprise$edf), sum(m_transition$edf)),
  dev_explained = c(100 * summary(m_surprise)$dev.expl, 100 * summary(m_transition)$dev.expl)
)
cmp$dAIC <- cmp$AIC - min(cmp$AIC)
cmp$dBIC <- cmp$BIC - min(cmp$BIC)
write.csv(cmp, file.path(DIR_ADV, "data", "mitp_gamm_model_comparison.csv"), row.names = FALSE)
cat("\n"); print(cmp, digits = 4, row.names = FALSE)

sm_tr <- summary(m_transition)
mitp_row <- sm_tr$s.table[grepl("MITP", rownames(sm_tr$s.table)), , drop = FALSE]
smooth_df <- data.frame(term = rownames(mitp_row), edf = mitp_row[, "Ref.df"],
                        F = mitp_row[, "F"], p = mitp_row[, "p-value"], row.names = NULL)
write.csv(smooth_df, file.path(DIR_ADV, "tables", "mitp_edf_smooth_tests.csv"), row.names = FALSE)
cat("\nMITP smooth test (M_transition):\n"); print(smooth_df, digits = 4)
cat(sprintf("ΔAIC(M_surprise − M_transition) = %.1f (negative = transition better)\n",
            cmp$AIC[1] - cmp$AIC[2]))

# Time-averaged β_MITP from M_transition (varying-coefficient: by-smooth carries the effect)
time_grid2 <- sort(unique(datg$time_from_feedback_ms))
subj0 <- levels(datg$subject)[1]
newd <- data.frame(time_from_feedback_ms = time_grid2,
                   unsigned_pe_z = 0, w_z = 0, pe_x_w = 0, MITP_z = 1,
                   reward = 0, trial_z = 0, rt_z = 0,
                   subject = factor(rep(subj0, length(time_grid2)), levels = levels(datg$subject)))
b <- coef(m_transition); V <- vcov(m_transition, unconditional = FALSE)
Xp <- predict(m_transition, newdata = newd, type = "lpmatrix")
sm_i <- which(vapply(m_transition$smooth, function(s) s$label == "s(time_from_feedback_ms):MITP_z", logical(1)))
cols <- m_transition$smooth[[sm_i]]$first.para:m_transition$smooth[[sm_i]]$last.para
beta_mitp <- as.numeric(Xp[, cols, drop = FALSE] %*% b[cols])
se_mitp <- sqrt(rowSums((Xp[, cols, drop = FALSE] %*% V[cols, cols]) * Xp[, cols, drop = FALSE]))
curve <- data.frame(time_from_feedback_ms = time_grid2, beta = beta_mitp, se = se_mitp)
write.csv(curve, file.path(DIR_ADV, "data", "mitp_gamm_beta_timecourse.csv"), row.names = FALSE)
cat(sprintf("Time-averaged β_MITP: %.4f (SE %.4f, per 1 SD MITP)\n",
            mean(beta_mitp), sqrt(mean(se_mitp^2))))

# ---- 6. Figures ----
theme_adv <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(), legend.position = "bottom")

# fig7: β_MITP(t) from timepoint regression + significant cluster shading
sig_mark <- if (nrow(results) > 0) results[results$significant, , drop = FALSE] else NULL
g7 <- ggplot(group_t[group_t$effect == "beta_MITP", ],
             aes(time_from_feedback_ms, t)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_hline(yintercept = c(tcrit_prim, -tcrit_prim), linetype = "dotted", color = "grey70") +
  geom_line(color = "#762a83", linewidth = 0.8) +
  labs(x = "Time from feedback (ms)", y = "Group t for beta_MITP(t)",
       title = "H3: MITP -> feedback-locked pupil (controlling uPE)") +
  theme_adv
if (!is.null(sig_mark)) {
  g7 <- g7 + annotate("rect",
                      xmin = sig_mark$start_ms, xmax = sig_mark$end_ms,
                      ymin = -Inf, ymax = Inf, alpha = 0.2, fill = "steelblue")
}
ggsave(file.path(DIR_ADV, "figures", "fig7_mitp_beta_timecourse.png"), g7, width = 7.5, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig7_mitp_beta_timecourse.pdf"), g7, width = 7.5, height = 4.5)

# fig8: Surprise vs Transition — ΔAIC/ΔBIC + time-averaged β_MITP
g8a <- ggplot(cmp, aes(x = model, y = dBIC, fill = model)) +
  geom_col(width = 0.6) +
  scale_fill_manual(values = c("#1b9e77", "#d95f02")) +
  labs(x = "", y = "dBIC (lower = better)", title = "Surprise vs Transition (GAMM)") +
  theme_adv + theme(legend.position = "none")
g8b <- ggplot(curve, aes(time_from_feedback_ms, beta)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_ribbon(aes(ymin = beta - 1.96 * se, ymax = beta + 1.96 * se), alpha = 0.25) +
  geom_line(color = "#d95f02", linewidth = 0.8) +
  labs(x = "Time from feedback (ms)", y = "β_MITP(t) per 1 SD (GAMM)",
       title = "MITP smooth from M_transition") +
  theme_adv
g8 <- g8a + g8b + plot_layout(ncol = 2, widths = c(1, 1.6))
ggsave(file.path(DIR_ADV, "figures", "fig8_surprise_vs_transition.png"), g8, width = 11, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig8_surprise_vs_transition.pdf"), g8, width = 11, height = 4.5)

cat("\nNOTE:", EXPLORATORY, "\n")
cat("=== 17_mitp_pupil_analysis.R done ===\n")
