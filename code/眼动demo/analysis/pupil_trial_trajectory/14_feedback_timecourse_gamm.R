#
# 14_feedback_timecourse_gamm.R — Core GAMM on feedback-locked pupil timecourse
#
# Phase 2 of the advanced pupil–model joint analysis.
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# Primary model (method=fREML, discrete=TRUE, NO AR(1); AR(1) is a sensitivity):
#   pupil_prefb_corrected ~ reward + trial_z + rt_z +
#     s(time) + s(time, by=unsigned_pe_z) + s(time, by=w_z) + s(time, by=pe_x_w) +
#     s(subject, bs="re") + s(time, subject, bs="fs", k=6)
#
# NOTE (identifiability): mgcv's gam.side absorbs parametric main effects
# (unsigned_pe_z, w_z, pe_x_w) into the continuous by-smooths s(time, by=*),
# rendering the parametric terms unidentifiable (NaN). This is the standard
# varying-coefficient parameterization: the by-smooth carries BOTH the main
# effect (its time-average) and the time-varying part. We therefore omit the
# redundant parametric terms and report each effect's overall size as the
# time-average of the extracted beta(t) curve (see time-averaged table).
#
# Outputs:
#   output/advanced/data/gamm_beta_timecourse.csv   (interpretable beta(t) curves)
#   output/advanced/data/gamm_model_summary.csv
#   output/advanced/tables/gamm_edf_smooth_tests.csv
#   output/advanced/tables/gamm_concurvity.csv
#   output/advanced/figures/fig1_gamm_beta_timecourse.png/pdf
#   output/advanced/figures/fig2_state_modulation.png/pdf
#   output/advanced/figures/fig3_pe_effect_by_state.png/pdf
#   output/advanced/figures/fig6_gamm_diagnostics.png/pdf
#   output/advanced/models/gamm_fit.rds
#
# Input: output/advanced/data/feedback_timecourse_100hz.csv (from 13_feedback_timecourse_prepare.py)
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

# ---- Setup ----
ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
DIR_ADV <- file.path(ROOT, "output", "advanced")
for (d in c("data", "tables", "figures", "models", "qc")) {
  dir.create(file.path(DIR_ADV, d), showWarnings = FALSE, recursive = TRUE)
}

INPUT <- file.path(DIR_ADV, "data", "feedback_timecourse_100hz.csv")
if (!file.exists(INPUT)) stop("Run 13_feedback_timecourse_prepare.py first.")

dat <- read.csv(INPUT, stringsAsFactors = FALSE, encoding = "UTF-8")
dat$trial_valid <- as.logical(dat$trial_valid)
dat$bin_valid <- as.logical(dat$bin_valid)
dat$subject <- factor(dat$subject)

# Analysis filter: trial_valid AND valid pupil in the bin (per-timepoint complete case)
dat <- subset(dat, trial_valid == TRUE & bin_valid == TRUE)
cat(sprintf("Analysis rows: %d (subjects=%d, trials=%d)\n",
            nrow(dat), nlevels(dat$subject),
            length(unique(paste(dat$subject, dat$global_trial_id)))))

# Complete cases on model variables
mcols <- c("pupil_prefb_corrected", "unsigned_pe_z", "w_z", "pe_x_w",
           "reward", "trial_z", "rt_z", "time_from_feedback_ms", "subject")
dat <- dat[complete.cases(dat[, mcols]), ]
cat(sprintf("Complete-case rows: %d\n", nrow(dat)))
# NOTE: S26 drops out here — its M3.1 fit is degenerate (L_time == 0 all trials,
# p0=0.5 => evidence updates are zero => w_time constant => w_z undefined).
# The GAMM therefore uses 12 subjects. Analysis subjects actually used:
cat("Analysis subjects used:", paste(sort(unique(dat$subject)), collapse = " "), "\n")

# ---- Fit core GAMM ----
cat("\n===== Fitting core GAMM (bam, fREML, discrete, no AR(1)) =====\n")
t0 <- proc.time()
fit <- bam(
  pupil_prefb_corrected ~
    reward + trial_z + rt_z +
    s(time_from_feedback_ms, k = 16) +
    s(time_from_feedback_ms, by = unsigned_pe_z, k = 16) +
    s(time_from_feedback_ms, by = w_z, k = 16) +
    s(time_from_feedback_ms, by = pe_x_w, k = 16) +
    s(subject, bs = "re") +
    s(time_from_feedback_ms, subject, bs = "fs", k = 6),
  data = dat, method = "fREML", discrete = TRUE
)
cat(sprintf("Fit time: %.1f s\n", (proc.time() - t0)[["elapsed"]]))

saveRDS(fit, file.path(DIR_ADV, "models", "gamm_fit.rds"))
cat("Model object -> output/advanced/models/gamm_fit.rds\n")

# ---- Summary ----
sink(file.path(DIR_ADV, "data", "gamm_model_summary.txt"))
cat("===== Core GAMM summary =====\n")
print(summary(fit))
cat("\n===== k-index check =====\n")
print(k.check(fit))
sink()

# Parametric table
sm <- summary(fit)
param_df <- data.frame(term = rownames(sm$p.table),
                       estimate = sm$p.table[, "Estimate"],
                       se = sm$p.table[, "Std. Error"],
                       t = sm$p.table[, "t value"],
                       p = sm$p.table[, "Pr(>|t|)"],
                       row.names = NULL)

# Smooth tests + EDF
smooth_df <- data.frame(
  term = rownames(sm$s.table),
  edf = sm$s.table[, "Ref.df"],
  ref_df = sm$s.table[, "Ref.df"],
  F = sm$s.table[, "F"],
  p = sm$s.table[, "p-value"],
  row.names = NULL
)
names(smooth_df)[2] <- "edf"
write.csv(param_df, file.path(DIR_ADV, "tables", "gamm_parametric.csv"), row.names = FALSE)
write.csv(smooth_df, file.path(DIR_ADV, "tables", "gamm_edf_smooth_tests.csv"), row.names = FALSE)

cat("\n===== Parametric terms =====\n"); print(param_df, digits = 4)
cat("\n===== Smooth terms =====\n"); print(smooth_df, digits = 4)

# ---- Concurvity ----
cat("\nComputing concurvity (full)...\n")
cv_full <- tryCatch(concurvity(fit, full = TRUE), error = function(e) NULL)
if (!is.null(cv_full)) {
  write.csv(as.data.frame(cv_full), file.path(DIR_ADV, "tables", "gamm_concurvity.csv"))
  cat("-> output/advanced/tables/gamm_concurvity.csv\n")
} else {
  cat("concurvity() failed; skipping.\n")
}

# ---- Interpretable beta(t) curves via lpmatrix ----
time_grid <- sort(unique(dat$time_from_feedback_ms))
subj0 <- levels(dat$subject)[1]

mk_newd <- function(pe, w, ix) data.frame(
  time_from_feedback_ms = time_grid,
  unsigned_pe_z = pe, w_z = w, pe_x_w = ix,
  reward = 0, trial_z = 0, rt_z = 0,
  subject = factor(rep(subj0, length(time_grid)), levels = levels(dat$subject))
)

b <- coef(fit)
V <- vcov(fit, unconditional = FALSE)

beta_curve <- function(newd, smooth_label) {
  Xp <- predict(fit, newdata = newd, type = "lpmatrix")
  sm_i <- which(vapply(fit$smooth, function(s) s$label == smooth_label, logical(1)))
  cols <- fit$smooth[[sm_i]]$first.para:fit$smooth[[sm_i]]$last.para
  est <- as.numeric(Xp[, cols, drop = FALSE] %*% b[cols])
  Xc <- Xp[, cols, drop = FALSE]
  se <- sqrt(rowSums((Xc %*% V[cols, cols]) * Xc))
  data.frame(time_from_feedback_ms = time_grid, beta = est, se = se)
}

curve_pe  <- beta_curve(mk_newd(1, 0, 0), "s(time_from_feedback_ms):unsigned_pe_z")
curve_w   <- beta_curve(mk_newd(0, 1, 0), "s(time_from_feedback_ms):w_z")
curve_ix  <- beta_curve(mk_newd(0, 0, 1), "s(time_from_feedback_ms):pe_x_w")
curve_pe$effect <- "PE (unsigned_pe_z)"
curve_w$effect  <- "State (w_z)"
curve_ix$effect <- "PE × State (pe_x_w)"
beta_curves <- rbind(curve_pe, curve_w, curve_ix)
write.csv(beta_curves, file.path(DIR_ADV, "data", "gamm_beta_timecourse.csv"), row.names = FALSE)
cat("-> output/advanced/data/gamm_beta_timecourse.csv\n")

# Time-averaged effects (descriptive: overall effect size per 1 SD predictor)
beta_avg <- beta_curves %>%
  group_by(effect) %>%
  summarise(beta_mean = mean(beta, na.rm = TRUE),
            beta_se_avg = sqrt(mean(se^2, na.rm = TRUE)),
            t_descriptive = mean(beta, na.rm = TRUE) / sqrt(mean(se^2, na.rm = TRUE)),
            .groups = "drop")
write.csv(beta_avg, file.path(DIR_ADV, "tables", "gamm_time_averaged_beta.csv"),
          row.names = FALSE)
cat("\nTime-averaged effects (descriptive):\n"); print(beta_avg, digits = 4)

# ---- Prediction contrasts: PE effect (high - low) at w = ±1 SD ----
pe_effect_at_w <- function(w0) {
  A <- mk_newd(1, w0, w0)
  B <- mk_newd(0, w0, 0)
  XA <- predict(fit, A, type = "lpmatrix")
  XB <- predict(fit, B, type = "lpmatrix")
  C <- XA - XB
  est <- as.numeric(C %*% b)
  se <- sqrt(rowSums((C %*% V) * C))
  data.frame(time_from_feedback_ms = time_grid, w_cond = w0, pe_effect = est, se = se)
}
pe_low <- pe_effect_at_w(-1)
pe_high <- pe_effect_at_w(1)
pe_by_state <- rbind(pe_low, pe_high)
pe_by_state$w_cond <- factor(pe_by_state$w_cond, levels = c(-1, 1),
                             labels = c("w = -1 SD (exploit)", "w = +1 SD (explore)"))

# State modulation = difference between the two PE effects (= 2 * beta_interaction)
mod <- data.frame(
  time_from_feedback_ms = time_grid,
  modulation = pe_high$pe_effect - pe_low$pe_effect,
  se = sqrt(pe_high$se^2 + pe_low$se^2)
)

# ---- Figures ----
theme_adv <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        legend.position = "bottom")

# fig1: beta(t) curves with 95% bands
g1 <- ggplot(beta_curves, aes(time_from_feedback_ms, beta)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_ribbon(aes(ymin = beta - 1.96 * se, ymax = beta + 1.96 * se), alpha = 0.25) +
  geom_line(linewidth = 0.8) +
  facet_wrap(~ effect, scales = "free_y", ncol = 1) +
  labs(x = "Time from feedback (ms)", y = "β(t) per 1 SD predictor",
       title = "GAMM: time-varying effects (fREML, no AR(1))") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig1_gamm_beta_timecourse.png"), g1, width = 7, height = 8, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig1_gamm_beta_timecourse.pdf"), g1, width = 7, height = 8)

# fig2: PE effect (high-low PE) at w = ±1 SD
g2 <- ggplot(pe_by_state, aes(time_from_feedback_ms, pe_effect, color = w_cond, fill = w_cond)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_ribbon(aes(ymin = pe_effect - 1.96 * se, ymax = pe_effect + 1.96 * se), alpha = 0.2, color = NA) +
  geom_line(linewidth = 0.9) +
  scale_color_manual(values = c("#1b9e77", "#d95f02")) +
  scale_fill_manual(values = c("#1b9e77", "#d95f02")) +
  labs(x = "Time from feedback (ms)", y = "PE-induced pupil response (high − low PE, a.u.)",
       color = "State", fill = "State",
       title = "State modulation of PE-induced pupil response") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig2_state_modulation.png"), g2, width = 7, height = 5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig2_state_modulation.pdf"), g2, width = 7, height = 5)

# fig3: modulation curve = difference between states
g3 <- ggplot(mod, aes(time_from_feedback_ms, modulation)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_ribbon(aes(ymin = modulation - 1.96 * se, ymax = modulation + 1.96 * se), alpha = 0.25) +
  geom_line(linewidth = 0.8) +
  labs(x = "Time from feedback (ms)", y = "State modulation (w=+1 minus w=−1, a.u.)",
       title = "PE×State interaction: difference in PE effect between states") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig3_pe_effect_by_state.png"), g3, width = 7, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig3_pe_effect_by_state.pdf"), g3, width = 7, height = 4.5)

# fig6: diagnostics — residual ACF + k-index
resid <- residuals(fit, type = "response")
acf_all <- acf(resid, lag.max = 60, plot = FALSE)
acf_df <- data.frame(lag = as.numeric(acf_all$lag[, 1, 1]) * 10,
                     acf = as.numeric(acf_all$acf[, 1, 1]))

kcheck <- tryCatch(as.data.frame(k.check(fit)), error = function(e) NULL)
g6a <- ggplot(acf_df, aes(lag, acf)) +
  geom_hline(yintercept = 0, linetype = "dashed") +
  geom_hline(yintercept = c(1.96, -1.96) / sqrt(length(resid)), linetype = "dotted", color = "grey50") +
  geom_line() +
  labs(x = "Lag (ms)", y = "ACF", title = "Residual ACF (data order)") +
  theme_adv
if (!is.null(kcheck)) {
  kcheck$smooth <- rownames(kcheck)
  if (!"k.index" %in% names(kcheck)) names(kcheck) <- make.names(names(kcheck))
  g6b <- ggplot(kcheck, aes(reorder(smooth, k.index), k.index)) +
    geom_col(fill = "steelblue") +
    geom_hline(yintercept = 1, linetype = "dashed") +
    coord_flip() +
    labs(x = "", y = "k-index", title = "k-index (smooth basis sufficiency)") +
    theme_adv
  g6 <- g6a + g6b + plot_layout(ncol = 2, widths = c(1.2, 1))
} else {
  g6 <- g6a
}
ggsave(file.path(DIR_ADV, "figures", "fig6_gamm_diagnostics.png"), g6, width = 11, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig6_gamm_diagnostics.pdf"), g6, width = 11, height = 4.5)

cat("\n===== Residual autocorrelation (first 5 lags of data-order ACF) =====\n")
print(head(acf_df, 5))
cat(sprintf("Deviance explained: %.2f%%   (adj R² = %.4f)\n",
            100 * sm$dev.expl, sm$r.sq))

cat("\n=== 14_feedback_timecourse_gamm.R done ===\n")
