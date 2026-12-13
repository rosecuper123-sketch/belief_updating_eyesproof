#
# 18_pupil_score_loso.R — Leave-One-Subject-Out trial-level physiological score
#
# Phase 6 of the advanced pupil–model joint analysis (H4 machinery).
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# Idea: the state-modulation signature β_ix(t) (PE×State interaction timecourse)
# is a stable, state-sensitive pupil temporal pattern. We convert it into a
# per-trial score by projecting each trial's feedback-locked pupil waveform onto
# a LOSO template, then (Phase 7) test whether the score predicts downstream
# behaviour.
#
# LOSO without circularity: β_ix(t) is additive across subjects, so the template
# for target s is the mean of β_ix(t) over the OTHER 11 subjects. We fit each
# subject's timepoint regressions exactly ONCE (same model as 15) and form the
# leave-one-out mean arithmetically — no per-fold refitting, identical result.
#
#   Template_s(t) = mean_{k≠s} β_ix_k(t)          (per-trial × timepoint, 100 Hz)
#   PupilScore_t   = mean over valid timepoints of (pupil_c(t) · Template_s(t))
#                    pupil_c = within-trial centered pupil (shape match, removes
#                    trial-level pupil amplitude).
#   Secondary scores: PE template (β_PE) and state template (β_w).
#
# CONVERGENCE GATE: results are EXPLORATORY — MODEL CONVERGENCE NOT YET
# SATISFACTORY (see 16_mitp_export.R).
#
# Inputs:
#   output/advanced/data/feedback_timecourse_100hz.csv   (Phase 1)
#   output/advanced/data/timepoint_beta_summary.csv      (Phase 3, β_ix/β_PE/β_w per subject×time)
# Outputs:
#   data/pupil_scores_loso.csv           subject × trial score (ix primary, pe/w secondary)
#   data/pupil_score_qc.csv              per-subject QC
#   data/pupil_score_template.csv        per-target LOSO template mean curves
#   figures/fig9_pupil_score_loso.png/pdf
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressMessages({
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
TC_FILE   <- file.path(DIR_ADV, "data", "feedback_timecourse_100hz.csv")
BETA_FILE <- file.path(DIR_ADV, "data", "timepoint_beta_summary.csv")
for (f in c(TC_FILE, BETA_FILE)) if (!file.exists(f)) stop("Missing input: ", f)

EXPLORATORY <- "EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY"
cat("==== LOSO pupil score (Phase 6, H4) ====\n")
cat("Convergence gate: ", EXPLORATORY, "\n", sep = "")

# ---- 1. Load ----
tc <- read.csv(TC_FILE, stringsAsFactors = FALSE, encoding = "UTF-8")
names(tc)[1] <- "subject"
tc$trial_valid <- as.logical(tc$trial_valid)
tc$bin_valid <- as.logical(tc$bin_valid)
tc <- subset(tc, trial_valid == TRUE & bin_valid == TRUE)
tc <- tc[complete.cases(tc[, c("pupil_prefb_corrected", "time_from_feedback_ms")]), ]
tc$subject <- factor(tc$subject)
cat(sprintf("Timecourse rows: %d, subjects=%d\n", nrow(tc), nlevels(tc$subject)))

beta <- read.csv(BETA_FILE, stringsAsFactors = FALSE)
beta$subject <- factor(beta$subject)
subjects <- levels(beta$subject)
N <- length(subjects)
cat("Analysis subjects:", paste(subjects, collapse = " "), "\n")

time_grid <- sort(unique(tc$time_from_feedback_ms))

# β matrices: subject × timepoint per effect
wide_effect <- function(eff) {
  beta[beta$effect == eff, c("subject", "time_from_feedback_ms", "beta", "estimable")] |>
    filter(estimable == TRUE) |>
    select(subject, time_from_feedback_ms, beta) |>
    tidyr::pivot_wider(names_from = time_from_feedback_ms, values_from = beta) |>
    arrange(subject)
}
# Reindex onto the common time grid (subjects may miss timepoints)
as_mat <- function(eff) {
  w <- wide_effect(eff)
  m <- matrix(NA_real_, nrow = N, ncol = length(time_grid))
  colnames(m) <- time_grid
  for (i in seq_len(N)) {
    subj <- as.character(w[["subject"]][i])
    r <- beta[as.character(beta$subject) == subj & beta$effect == eff, ]
    r <- r[r$estimable == TRUE, ]
    j <- match(r$time_from_feedback_ms, time_grid)
    m[i, j] <- r$beta
  }
  m
}
B_ix <- as_mat("beta_ix")
B_pe <- as_mat("beta_PE")
B_w  <- as_mat("beta_w")
cat(sprintf("β matrices: %d subjects × %d timepoints (estimable cells: ix=%.1f%%, pe=%.1f%%, w=%.1f%%)\n",
            N, length(time_grid),
            100 * mean(!is.na(B_ix)), 100 * mean(!is.na(B_pe)), 100 * mean(!is.na(B_w))))

# ---- 2. LOSO templates ----
# Template for target s = colMeans of β over the other N-1 subjects.
templates <- list()  # per effect: N × timepoints matrix (row s = template for leaving out s)
for (eff in c("B_ix", "B_pe", "B_w")) {
  M <- get(eff)
  Tmat <- matrix(NA_real_, nrow = N, ncol = length(time_grid))
  for (s in seq_len(N)) {
    Mtr <- M[-s, , drop = FALSE]
    n_fin <- colSums(!is.na(Mtr))
    Tmat[s, ] <- ifelse(n_fin >= 3, colMeans(Mtr, na.rm = TRUE), NA_real_)
  }
  templates[[eff]] <- Tmat
}
cat("LOSO templates built (12 folds × 3 effects).\n")

# ---- 3. Trial-level scores ----
# For each subject-trial, project the pupil waveform onto the LOSO template.
# Score = mean over valid×template-finite timepoints of (pupil_c(t)·Template(t)).
project <- function(pup_c, tt, Trow) {
  ok <- which(!is.na(pup_c) & is.finite(Trow[match(tt, time_grid)]))
  if (length(ok) < 10) return(NA_real_)
  mean(pup_c[ok] * Trow[match(tt[ok], time_grid)])
}
scores <- data.frame()
for (s in seq_len(N)) {
  subj <- subjects[s]
  sdat <- subset(tc, subject == subj)
  Tix <- templates$B_ix[s, ]; Tpe <- templates$B_pe[s, ]; Tw <- templates$B_w[s, ]
  tri <- split(seq_len(nrow(sdat)), sdat$global_trial_id)
  for (tid in names(tri)) {
    rows <- tri[[tid]]
    tt <- sdat$time_from_feedback_ms[rows]
    pup_c <- sdat$pupil_prefb_corrected[rows] - mean(sdat$pupil_prefb_corrected[rows], na.rm = TRUE)
    scores <- rbind(scores, data.frame(
      subject = subj, global_trial_id = as.integer(tid),
      trial_in_block = unique(sdat$trial_in_block[rows]),
      n_valid_tp = sum(!is.na(pup_c) & is.finite(Tix[match(tt, time_grid)])),
      pupil_score_ix = project(pup_c, tt, Tix),
      pupil_score_pe = project(pup_c, tt, Tpe),
      pupil_score_w = project(pup_c, tt, Tw),
      rt_ms = unique(sdat$rt_ms[rows]), choice = unique(sdat$choice[rows]),
      reward = unique(sdat$reward[rows]),
      trial_valid = TRUE))
  }
}
cat(sprintf("Scores computed: %d trials (subjects=%d)\n",
            nrow(scores), length(unique(scores$subject))))

# ---- 4. QC ----
safe_cor_local <- function(x, y) {
  z <- tryCatch(suppressWarnings(cor(x, y, use = "complete.obs")),
                error = function(e) NA_real_, warning = function(w) NA_real_)
  if (length(z) != 1) NA_real_ else z
}
qc <- scores %>%
  group_by(subject) %>%
  summarise(n = n(),
            score_ix_mean = mean(pupil_score_ix, na.rm = TRUE),
            score_ix_sd = sd(pupil_score_ix, na.rm = TRUE),
            n_valid_tp_med = median(n_valid_tp),
            cor_score_ix_rt = safe_cor_local(pupil_score_ix, rt_ms),
            cor_score_ix_reward = safe_cor_local(pupil_score_ix, reward),
            .groups = "drop")
write.csv(qc, file.path(DIR_ADV, "data", "pupil_score_qc.csv"), row.names = FALSE)
cat("\n===== Per-subject score QC =====\n"); print(as.data.frame(qc), digits = 3, row.names = FALSE)

# template mean curves for the record (target-averaged)
tpl_df <- data.frame()
for (eff in c("B_ix", "B_pe", "B_w")) {
  Tmat <- templates[[eff]]
  tpl_df <- rbind(tpl_df, data.frame(
    effect = eff, time_from_feedback_ms = time_grid,
    template_mean = colMeans(Tmat, na.rm = TRUE),
    template_sd = apply(Tmat, 2, sd, na.rm = TRUE)))
}
write.csv(tpl_df, file.path(DIR_ADV, "data", "pupil_score_template.csv"), row.names = FALSE)

scores <- merge(scores, qc[, c("subject", "score_ix_mean")], by = "subject")
scores$pupil_score_ix_centered <- scores$pupil_score_ix - scores$score_ix_mean
write.csv(scores, file.path(DIR_ADV, "data", "pupil_scores_loso.csv"), row.names = FALSE)
cat(sprintf("-> output/advanced/data/pupil_scores_loso.csv (%d rows)\n", nrow(scores)))

# ---- 5. Figure ----
theme_adv <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(), legend.position = "bottom")
g9a <- ggplot(tpl_df[tpl_df$effect == "B_ix", ],
              aes(time_from_feedback_ms, template_mean)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_ribbon(aes(ymin = template_mean - template_sd, ymax = template_mean + template_sd), alpha = 0.25) +
  geom_line(linewidth = 0.8, color = "#762a83") +
  labs(x = "Time from feedback (ms)", y = "LOSO template β_ix (mean ± SD across targets)",
       title = "State-modulation template (PE×State interaction)") +
  theme_adv
g9b <- ggplot(scores, aes(pupil_score_ix)) +
  geom_histogram(bins = 40, fill = "steelblue", color = "white") +
  labs(x = "Pupil score (LOSO, ix template)", y = "Trial count",
       title = "Distribution of trial-level pupil scores") +
  theme_adv
g9 <- patchwork::wrap_plots(g9a, g9b, ncol = 2, widths = c(1.6, 1))
ggsave(file.path(DIR_ADV, "figures", "fig9_pupil_score_loso.png"), g9, width = 11, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig9_pupil_score_loso.pdf"), g9, width = 11, height = 4.5)

cat("\nNOTE:", EXPLORATORY, "\n")
cat("=== 18_pupil_score_loso.R done ===\n")
