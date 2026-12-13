#
# run_advanced_pupil_analysis.R — Orchestrator for the advanced pupil–model
# joint analysis (Phases 1–8).
#
# Theory chain: Feedback → PE/Surprise → evidence about learning state →
# M3.1 latent gate → state-dependent processing → pupil → behaviour.
#   H1  unsigned PE shows temporal structure in feedback-locked pupil
#   H2  w_time (M3.1 state gate) modulates PE→pupil (continuous PE×w)
#   H3  Model-Implied Transition Probability explains pupil beyond uPE
#   H4  trial-level physiological score predicts downstream behaviour
#
# Each phase writes to output/advanced/{data,tables,figures,models,qc}.
# Existing 01–12 analysis scripts and output/ are NOT touched.
#
# CONVERGENCE GATE: all results are flagged EXPLORATORY — the 2000-chain M3.1
# fit (alignment/fits/full_analysis) does not yet have satisfactory R-hat for
# theta[1,3..14] and most w/lr latents. Do not cite any number from this
# pipeline as final until the model has been re-fit with more iterations.
#
# Usage:
#   Rscript run_advanced_pupil_analysis.R [--skip <n1,n2,...>] [--only <n>]
#   e.g.  Rscript run_advanced_pupil_analysis.R --skip 13
#
# Steps:
#   13  feedback_timecourse_prepare.py  (Python: build 100 Hz / 50 Hz timecourses)
#   14  feedback_timecourse_gamm.R      (H1/H2: GAMM time-varying smooths)
#   15  cluster_permutation.R           (H2 confirmatory: temporal cluster permutation)
#   16  mitp_export.R                   (H3: model-implied transition probability from posterior)
#   17  mitp_pupil_analysis.R           (H3: MITP → pupil, cluster permutation + GAMM comparison)
#   18  pupil_score_loso.R              (H4 machinery: LOSO state-modulation pupil score)
#   19  pupil_score_behavior.R          (H4: score → next-trial RT / choice switch)
#   20  advanced_analysis_sensitivity.R (SENS A–E: baseline, AR(1), gaze, exclusions, MITP)
#

args <- commandArgs(trailingOnly = TRUE)
skip <- character(0); only <- character(0)
if (length(args)) {
  i <- 1
  while (i <= length(args)) {
    if (args[i] == "--skip" && i < length(args)) skip <- strsplit(args[i + 1], ",")[[1]]; i <- i + 1
    if (args[i] == "--only" && i < length(args)) only <- strsplit(args[i + 1], ",")[[1]]; i <- i + 1
    i <- i + 1
  }
}

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
}
PY    <- "C:/Users/HONOR/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe"
RS    <- "C:/Program Files/R/R-4.5.3/bin/Rscript.exe"

steps <- list(
  "13" = list(file = "13_feedback_timecourse_prepare.py",  runner = PY, args = NULL),
  "14" = list(file = "14_feedback_timecourse_gamm.R",      runner = RS, args = NULL),
  "15" = list(file = "15_cluster_permutation.R",           runner = RS, args = NULL),
  "16" = list(file = "16_mitp_export.R",                   runner = RS, args = NULL),
  "17" = list(file = "17_mitp_pupil_analysis.R",           runner = RS, args = NULL),
  "18" = list(file = "18_pupil_score_loso.R",              runner = RS, args = NULL),
  "19" = list(file = "19_pupil_score_behavior.R",          runner = RS, args = NULL),
  "20" = list(file = "20_advanced_analysis_sensitivity.R", runner = RS, args = NULL)
)

cat("==== run_advanced_pupil_analysis.R ====\n")
cat(sprintf("ROOT: %s\nPython: %s\nR: %s\n", ROOT, PY, RS))

for (n in names(steps)) {
  if (n %in% skip) { cat(sprintf("Step %s SKIPPED (--skip)\n", n)); next }
  if (length(only) && !(n %in% only)) { cat(sprintf("Step %s SKIPPED (--only)\n", n)); next }
  s <- steps[[n]]
  f <- file.path(ROOT, s$file)
  if (!file.exists(f)) { cat(sprintf("Step %s MISSING FILE %s — skipping\n", n, f)); next }
  cat(sprintf("\n--- Step %s: %s ---\n", n, basename(f)))
  t0 <- proc.time()
  cmd <- shQuote(c(s$runner, if (!is.null(s$args)) s$args else character(0), f))
  st <- system(cmd, wait = TRUE)
  dt <- (proc.time() - t0)[["elapsed"]]
  if (st != 0) {
    cat(sprintf("!! Step %s FAILED (exit %d) after %.1f s — aborting run.\n", n, st, dt))
    quit(status = 1)
  }
  cat(sprintf("Step %s OK (%.1f s).\n", n, dt))
}

cat("\n==== Advanced pupil–model joint analysis: ALL PHASES COMPLETE ====\n")
cat("Outputs: output/advanced/{data,tables,figures,models,qc}\n")
cat("NOTE: EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY\n")
