#
# 20_advanced_analysis_sensitivity.R — Sensitivity analyses for the advanced
# pupil–model joint analysis
#
# Phase 8 of the advanced pupil–model joint analysis.
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# SENS A  Baseline specification: core GAMM refit under 3 baseline choices
#          A1 pupil_prefb_corrected      (-200..0 ms, primary)
#          A2 pupil_prefb_corrected_500  (-500..0 ms)
#          A3 raw pupil + baseline_pupil_mean as covariate (no subtraction)
#          -> PE / w / PE×w smooth p-values + time-averaged beta_ix
# SENS B  AR(1) residual structure: core GAMM with rho estimated from the
#          primary fit's lag-1 residual ACF, AR.start = first bin of each trial
# SENS C  Gaze confound: timepoint cluster permutation WITHOUT gaze covariates
#          (primary model includes gaze_x_mean + gaze_y_mean)
# SENS D  Subject exclusion: timepoint cluster permutation excluding S27 and S31
# SENS E  MITP posterior propagation: draw-based MITP (Phase 4) vs the same
#          quantity built from the θ posterior MEAN (point estimate); report
#          correlation and rerun the Surprise-vs-Transition GAMM comparison
#
# All results are EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY.
#
# Outputs:
#   data/sensitivity_summary.csv  tables/sensitivity_summary.csv
#   data/sens_cluster_gaze_removed.csv  data/sens_cluster_exclude_s27s31.csv
#   figures/fig11_sensitivity_baseline_ar1.png/pdf
#   figures/fig12_sensitivity_clusters.png/pdf
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressMessages({
  library(mgcv)
  library(ggplot2)
  library(dplyr)
  library(tidyr)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
DIR_ADV <- file.path(ROOT, "output", "advanced")
for (d in c("data", "tables", "figures")) {
  dir.create(file.path(DIR_ADV, d), showWarnings = FALSE, recursive = TRUE)
}
TC_FILE  <- file.path(DIR_ADV, "data", "feedback_timecourse_100hz.csv")
MITP_FILE <- file.path(DIR_ADV, "data", "mitp_trial_level.csv")
THETA_ID <- file.path(DIR_ADV, "tables", "theta_identifiability.csv")
for (f in c(TC_FILE, MITP_FILE, THETA_ID)) if (!file.exists(f)) stop("Missing input: ", f)

EXPLORATORY <- "EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY"
cat("==== Sensitivity analyses (Phase 8) ====\n")
cat("Convergence gate: ", EXPLORATORY, "\n", sep = "")

# ---- Data ----
tc <- read.csv(TC_FILE, stringsAsFactors = FALSE, encoding = "UTF-8")
names(tc)[1] <- "subject"
tc$trial_valid <- as.logical(tc$trial_valid)
tc$bin_valid <- as.logical(tc$bin_valid)
tc <- subset(tc, trial_valid == TRUE & bin_valid == TRUE)
mcols <- c("pupil_prefb_corrected", "pupil_prefb_corrected_500", "pupil",
           "baseline_pupil_mean", "unsigned_pe_z", "w_z", "pe_x_w",
           "reward", "trial_z", "rt_z", "gaze_x_mean", "gaze_y_mean",
           "time_from_feedback_ms", "subject", "global_trial_id")
tc <- tc[complete.cases(tc[, mcols]), ]
tc$subject <- factor(tc$subject)
tc <- tc[order(tc$subject, tc$global_trial_id, tc$time_from_feedback_ms), ]
cat(sprintf("Data: %d rows, %d subjects (%s)\n",
            nrow(tc), nlevels(tc$subject), paste(levels(tc$subject), collapse = " ")))

# Core smooths shared by all GAMM variants
core_smooths <- "s(time_from_feedback_ms, k=16) +
  s(time_from_feedback_ms, by=unsigned_pe_z, k=16) +
  s(time_from_feedback_ms, by=w_z, k=16) +
  s(time_from_feedback_ms, by=pe_x_w, k=16) +
  s(subject, bs='re') + s(time_from_feedback_ms, subject, bs='fs', k=6)"

fit_core_gamm <- function(outcome, extra_terms = "") {
  f <- as.formula(paste(outcome, "~ reward + trial_z + rt_z +",
                        extra_terms, core_smooths))
  tryCatch(bam(f, data = tc, method = "fREML", discrete = TRUE),
           error = function(e) { cat("  GAMM error:", conditionMessage(e), "\n"); NULL })
}

smooth_pp <- function(fit) {
  if (is.null(fit)) return(NULL)
  sm <- summary(fit)$s.table
  rows <- grepl("unsigned_pe_z|w_z|pe_x_w", rownames(sm))
  data.frame(term = rownames(sm)[rows], edf = sm[rows, "Ref.df"],
             F = sm[rows, "F"], p = sm[rows, "p-value"], row.names = NULL)
}
time_avg_beta_ix <- function(fit) {
  if (is.null(fit)) return(c(mean_beta = NA_real_, mean_se = NA_real_))
  time_grid2 <- sort(unique(tc$time_from_feedback_ms))
  subj0 <- levels(tc$subject)[1]
  newd <- data.frame(time_from_feedback_ms = time_grid2,
                     unsigned_pe_z = 0, w_z = 0, pe_x_w = 1,
                     reward = 0, trial_z = 0, rt_z = 0,
                     baseline_pupil_mean = 0, gaze_x_mean = 0, gaze_y_mean = 0,
                     subject = factor(rep(subj0, length(time_grid2)), levels = levels(tc$subject)))
  b <- coef(fit); V <- vcov(fit, unconditional = FALSE)
  Xp <- predict(fit, newdata = newd, type = "lpmatrix")
  sm_i <- which(vapply(fit$smooth, function(s) s$label == "s(time_from_feedback_ms):pe_x_w", logical(1)))
  cols <- fit$smooth[[sm_i]]$first.para:fit$smooth[[sm_i]]$last.para
  est <- as.numeric(Xp[, cols, drop = FALSE] %*% b[cols])
  se <- sqrt(rowSums((Xp[, cols, drop = FALSE] %*% V[cols, cols]) * Xp[, cols, drop = FALSE]))
  c(mean_beta = mean(est), mean_se = sqrt(mean(se^2)))
}

summary_rows <- list()

# ================= SENS A: baseline specs =================
cat("\n===== SENS A: baseline specification =====\n")
fit_a1 <- fit_core_gamm("pupil_prefb_corrected")          # primary (-200..0)
fit_a2 <- fit_core_gamm("pupil_prefb_corrected_500")      # -500..0
fit_a3 <- fit_core_gamm("pupil", extra_terms = "baseline_pupil_mean + ")  # covariate
gamm_out <- do.call(rbind, list(
  { sp <- smooth_pp(fit_a1); if (!is.null(sp)) cbind(spec = "A1 baseline_-200_0", sp) },
  { sp <- smooth_pp(fit_a2); if (!is.null(sp)) cbind(spec = "A2 baseline_-500_0", sp) },
  { sp <- smooth_pp(fit_a3); if (!is.null(sp)) cbind(spec = "A3 baseline_as_covariate", sp) }))
for (s in c("A1 baseline_-200_0", "A2 baseline_-500_0", "A3 baseline_as_covariate")) {
  f <- switch(substr(s, 1, 2), A1 = fit_a1, A2 = fit_a2, A3 = fit_a3)
  ba <- time_avg_beta_ix(f)
  summary_rows[[length(summary_rows) + 1]] <- data.frame(
    sensitivity = s, measure = "time_avg_beta_ix", value = ba["mean_beta"], se = ba["mean_se"])
}
cat("Smooth tests by baseline spec:\n"); print(gamm_out, digits = 4, row.names = FALSE)
write.csv(gamm_out, file.path(DIR_ADV, "data", "sens_gamm_baseline_specs.csv"), row.names = FALSE)

# ================= SENS B: AR(1) =================
cat("\n===== SENS B: AR(1) residual structure =====\n")
resid_prim <- residuals(fit_a1, type = "response")
rho_est <- tryCatch(acf(resid_prim, lag.max = 1, plot = FALSE)$acf[2, 1, 1], error = function(e) NA_real_)
cat(sprintf("Estimated lag-1 residual rho = %.4f\n", rho_est))
if (is.finite(rho_est) && rho_est > 0) {
  # AR.start TRUE at the first bin of each subject×trial
  # (data already sorted by subject, global_trial_id, time)
  tc$ar_start <- !duplicated(tc[, c("subject", "global_trial_id")])
  fit_ar1 <- tryCatch(bam(as.formula(paste("pupil_prefb_corrected ~ reward + trial_z + rt_z +",
                                           core_smooths)),
                          data = tc, method = "fREML", discrete = TRUE,
                          rho = rho_est, AR.start = tc$ar_start),
                      error = function(e) { cat("  AR(1) fit error:", conditionMessage(e), "\n"); NULL })
  if (!is.null(fit_ar1)) {
    ar_rows <- smooth_pp(fit_ar1)
    ar_rows$spec <- paste0("AR1 rho=", round(rho_est, 3))
    print(ar_rows, digits = 4, row.names = FALSE)
    ba <- time_avg_beta_ix(fit_ar1)
    summary_rows[[length(summary_rows) + 1]] <- data.frame(
      sensitivity = paste0("AR1 rho=", round(rho_est, 3)), measure = "time_avg_beta_ix",
      value = ba["mean_beta"], se = ba["mean_se"])
    write.csv(ar_rows, file.path(DIR_ADV, "data", "sens_gamm_ar1.csv"), row.names = FALSE)
  }
} else {
  cat("rho not finite/positive; AR(1) spec skipped.\n")
}

# ================= SENS C & D: cluster permutation variants =================
# Reusable timepoint-cluster-permutation (Scheme A, same logic as 15).
run_cluster <- function(dat, include_gaze = TRUE, exclude_subjects = character(0),
                        label = "") {
  d0 <- dat
  if (length(exclude_subjects)) d0 <- subset(d0, !as.character(subject) %in% exclude_subjects)
  d0$subject <- factor(d0$subject)
  subjects <- levels(d0$subject); N <- length(subjects)
  time_grid <- sort(unique(d0$time_from_feedback_ms))
  gaze_terms <- if (include_gaze) "+ gaze_x_mean + gaze_y_mean" else ""
  form_lm <- as.formula(paste("pupil_prefb_corrected ~ unsigned_pe_z + w_z + pe_x_w +",
                              "reward + trial_z + rt_z", gaze_terms))
  form_mm <- as.formula(paste("~ unsigned_pe_z + w_z + pe_x_w + reward + trial_z + rt_z", gaze_terms))
  EFF <- c("unsigned_pe_z" = "beta_PE", "w_z" = "beta_w", "pe_x_w" = "beta_ix")
  beta_list <- lapply(EFF, function(e) matrix(NA_real_, nrow = N, ncol = length(time_grid)))
  names(beta_list) <- EFF
  for (si in seq_along(subjects)) {
    sdat <- droplevels(subset(d0, subject == subjects[si]))
    for (ti in seq_along(time_grid)) {
      td <- subset(sdat, time_from_feedback_ms == time_grid[ti])
      if (nrow(td) < 20) next
      mm <- tryCatch(model.matrix(form_mm, data = td), error = function(e) NULL)
      if (is.null(mm) || qr(mm)$rank < ncol(mm)) next
      fit <- tryCatch(lm(form_lm, data = td), error = function(e) NULL)
      if (is.null(fit)) next
      cf <- coef(fit); se <- summary(fit)$coefficients[, 2]
      if (any(is.na(cf)) || any(!is.finite(se)) || any(se == 0)) next
      for (e in names(EFF)) beta_list[[EFF[[e]]]][si, ti] <- cf[[e]]
    }
  }
  se_t <- sapply(EFF, function(e) {
    B <- beta_list[[e]]
    apply(B, 2, function(x) {
      x <- x[is.finite(x)]
      if (length(x) < 3) return(NA_real_)
      s <- sd(x)
      if (!is.finite(s) || s == 0) NA_real_ else s / sqrt(length(x))
    })
  }, USE.NAMES = TRUE)
  detect <- function(tvals, tcrit) {
    tvals[is.na(tvals)] <- 0
    sg <- ifelse(tvals > 0, 1L, ifelse(tvals < 0, -1L, 0L))
    over <- (abs(tvals) >= tcrit) & (sg != 0L)
    r <- rle(ifelse(over, sg, 0L))
    ends <- cumsum(r$lengths); starts <- ends - r$lengths + 1L
    masses <- numeric(0); st <- integer(0); en <- integer(0); sgk <- integer(0)
    for (k in seq_along(r$lengths)) {
      if (r$values[k] == 0L) next
      idx <- starts[k]:ends[k]
      masses <- c(masses, sum(abs(tvals[idx]))); st <- c(st, starts[k]); en <- c(en, ends[k]); sgk <- c(sgk, r$values[k])
    }
    if (!length(masses)) return(NULL)
    data.frame(start_ms = time_grid[st], end_ms = time_grid[en], sign = sgk, mass = masses)
  }
  tcrit <- qt(1 - 0.0125, df = N - 1)   # two-sided p<.025 (per-side 0.0125)
  finite_mask <- array(FALSE, dim = c(N, length(time_grid), 3))
  B_mat <- array(0, dim = c(N, length(time_grid), 3))
  for (ei in 1:3) { B_mat[, , ei] <- beta_list[[ei]]; finite_mask[, , ei] <- is.finite(B_mat[, , ei]) }
  B_mat[is.na(B_mat)] <- 0
  signs <- as.matrix(expand.grid(rep(list(c(-1L, 1L)), N)))
  t_for <- function(flips) {
    out <- matrix(NA_real_, nrow = length(time_grid), ncol = 3)
    for (ei in 1:3) {
      num <- colSums(B_mat[, , ei] * flips); cnt <- colSums(finite_mask[, , ei])
      out[, ei] <- (num / pmax(cnt, 1)) / se_t[, ei]
    }
    out
  }
  t_obs <- t_for(rep(1L, N))
  null_max <- numeric(nrow(signs))
  for (pi in seq_len(nrow(signs))) {
    t_p <- t_for(signs[pi, ]); gm <- 0
    for (ei in 1:3) { cl <- detect(t_p[, ei], tcrit); if (!is.null(cl)) gm <- max(gm, max(cl$mass)) }
    null_max[pi] <- gm
  }
  res <- data.frame()
  for (ei in 1:3) {
    cl <- detect(t_obs[, ei], tcrit)
    if (is.null(cl)) next
    cl$effect <- EFF[[ei]]
    cl$corrected_p <- vapply(cl$mass, function(m) mean(null_max >= m), numeric(1))
    cl$label <- label
    res <- rbind(res, cl)
  }
  res
}

cat("\n===== SENS C: gaze confound (cluster permutation without gaze) =====\n")
res_c <- run_cluster(tc, include_gaze = FALSE, label = "no_gaze")
print(res_c, digits = 4, row.names = FALSE)
write.csv(res_c, file.path(DIR_ADV, "data", "sens_cluster_gaze_removed.csv"), row.names = FALSE)
summary_rows[[length(summary_rows) + 1]] <- data.frame(
  sensitivity = "C no_gaze", measure = "ix_corrected_p",
  value = if (any(res_c$effect == "beta_ix")) min(res_c$corrected_p[res_c$effect == "beta_ix"]) else NA_real_, se = NA_real_)

cat("\n===== SENS D: exclude S27, S31 (cluster permutation, N=10) =====\n")
res_d <- run_cluster(tc, include_gaze = TRUE, exclude_subjects = c("S27", "S31"), label = "exclude_S27_S31")
print(res_d, digits = 4, row.names = FALSE)
write.csv(res_d, file.path(DIR_ADV, "data", "sens_cluster_exclude_s27s31.csv"), row.names = FALSE)
summary_rows[[length(summary_rows) + 1]] <- data.frame(
  sensitivity = "D exclude_S27_S31", measure = "ix_corrected_p",
  value = if (any(res_d$effect == "beta_ix")) min(res_d$corrected_p[res_d$effect == "beta_ix"]) else NA_real_, se = NA_real_)

# ================= SENS E: MITP posterior propagation =================
cat("\n===== SENS E: MITP from θ posterior mean vs draws =====\n")
mitp <- read.csv(MITP_FILE, stringsAsFactors = FALSE)
theta_id <- read.csv(THETA_ID, stringsAsFactors = FALSE)
theta_id$subject_index <- as.integer(sub("theta\\[(\\d+)\\]", "\\1", theta_id$variable))
mitp <- merge(mitp, theta_id[, c("subject_index", "mean")], by = "subject_index", all.x = TRUE)
mitp$mitp_mean_theta <- as.numeric((mitp$L_pre - mitp$mean) * (mitp$L_post - mitp$mean) <= 0)
cc <- mitp[is.finite(mitp$MITP) & is.finite(mitp$mitp_mean_theta), ]
cat(sprintf("MITP(draws) vs MITP(theta mean): cor=%.4f, pct concordant=%.3f\n",
            cor(cc$MITP, cc$mitp_mean_theta), mean((cc$MITP > 0.5) == cc$mitp_mean_theta)))
summary_rows[[length(summary_rows) + 1]] <- data.frame(
  sensitivity = "E mitp_theta_mean_vs_draws", measure = "cor",
  value = cor(cc$MITP, cc$mitp_mean_theta), se = NA_real_)

# ================= Summary table + figures =================
sens_summary <- do.call(rbind, summary_rows)
write.csv(sens_summary, file.path(DIR_ADV, "data", "sensitivity_summary.csv"), row.names = FALSE)
write.csv(sens_summary, file.path(DIR_ADV, "tables", "sensitivity_summary.csv"), row.names = FALSE)
cat("\n===== Sensitivity summary =====\n"); print(sens_summary, digits = 4, row.names = FALSE)

theme_adv <- theme_bw(base_size = 11) + theme(panel.grid.minor = element_blank())
g11 <- ggplot(gamm_out, aes(spec, -log10(p + 1e-12), fill = term)) +
  geom_col(position = position_dodge(), width = 0.7) +
  geom_hline(yintercept = -log10(0.05), linetype = "dashed", color = "grey50") +
  labs(x = "", y = "-log10(p)", title = "Sensitivity: baseline specification (GAMM smooth tests)",
       fill = "Smooth term") + theme_adv + theme(legend.position = "bottom")
ggsave(file.path(DIR_ADV, "figures", "fig11_sensitivity_baseline_ar1.png"), g11, width = 8, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig11_sensitivity_baseline_ar1.pdf"), g11, width = 8, height = 4.5)

g12a <- ggplot(res_c, aes(start_ms, mass, fill = effect)) +
  geom_col(width = (res_c$end_ms - res_c$start_ms), alpha = 0.8) +
  geom_hline(yintercept = 0) +
  labs(x = "Time (ms)", y = "Cluster mass", title = "No-gaze cluster permutation") +
  theme_adv
g12b <- ggplot(res_d, aes(start_ms, mass, fill = effect)) +
  geom_col(width = (res_d$end_ms - res_d$start_ms), alpha = 0.8) +
  labs(x = "Time (ms)", y = "Cluster mass", title = "Excluding S27+S31 (N=10)") +
  theme_adv
g12 <- patchwork::wrap_plots(g12a, g12b, ncol = 2)
ggsave(file.path(DIR_ADV, "figures", "fig12_sensitivity_clusters.png"), g12, width = 11, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig12_sensitivity_clusters.pdf"), g12, width = 11, height = 4.5)

cat("\nNOTE:", EXPLORATORY, "\n")
cat("=== 20_advanced_analysis_sensitivity.R done ===\n")
