# 02_fit_R1.R — Fit the Ratchet RW model (R1.stan) and compare LOOIC with M3.1
#
# Usage:
#   Rscript 02_fit_R1.R --tag eye_valid7 --mode final
#   Rscript 02_fit_R1.R --tag eye_valid7 --mode smoke

project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))
suppressPackageStartupMessages({
  library(cmdstanr)
  library(R.matlab)
  library(loo)
})

args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

project_dir <- get_arg("--project-dir", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting")
tag <- get_arg("--tag", "eye_valid7")
mode <- match.arg(get_arg("--mode", "final"), c("smoke", "final"))
derived_dir <- get_arg("--derived-dir", file.path(project_dir, "derived"))
fit_dir <- get_arg("--fit-dir", file.path(project_dir, "fits", paste0(tag, "_R1")))
runtime_root <- get_arg("--runtime-root", "C:/tmp/r1_runtime")
stan_file <- get_arg("--stan-file", file.path(project_dir, "R1.stan"))
mat_file <- get_arg("--mat-file", file.path(derived_dir, paste0(tag, "_group_behavior_60.mat")))
cmdstan_path <- get_arg("--cmdstan-path", "C:/Users/HONOR/.cmdstan/cmdstan-2.38.0")
eps <- as.numeric(get_arg("--eps", "0.02"))
seed <- as.integer(get_arg("--seed", "19847261"))

if (!file.exists(stan_file)) stop("Stan file not found: ", stan_file)
if (!file.exists(mat_file)) stop("Group MAT not found: ", mat_file)
if (!dir.exists(cmdstan_path)) stop("CmdStan directory not found: ", cmdstan_path)
dir.create(fit_dir, recursive = TRUE, showWarnings = FALSE)
persistent_csv_dir <- file.path(fit_dir, "cmdstan_csv")
dir.create(persistent_csv_dir, recursive = TRUE, showWarnings = FALSE)
model_runtime_dir <- file.path(runtime_root, "model")
runtime_dir <- file.path(runtime_root, tag)
cmdstan_output_dir <- file.path(runtime_dir, "cmdstan_csv")
dir.create(model_runtime_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(cmdstan_output_dir, recursive = TRUE, showWarnings = FALSE)
staged_stan_file <- file.path(model_runtime_dir, "R1.stan")
needs_stage <- !file.exists(staged_stan_file) ||
  !identical(unname(tools::md5sum(stan_file)), unname(tools::md5sum(staged_stan_file)))
if (needs_stage && !file.copy(stan_file, staged_stan_file, overwrite = TRUE)) {
  stop("Could not stage Stan file: ", staged_stan_file)
}
cmdstanr::set_cmdstan_path(cmdstan_path)

# --- Load data ---
tmp <- R.matlab::readMat(mat_file)
rlnc <- tmp$result
mean_p <- as.numeric(tmp$meanp)
if (length(dim(rlnc)) != 3L || dim(rlnc)[2] != 60L || dim(rlnc)[3] != 2L) {
  stop("result must have dimensions [subject, 60, 2]; found ", paste(dim(rlnc), collapse = " x "))
}
n_subjects <- dim(rlnc)[1]
n_trials <- dim(rlnc)[2]
if (length(mean_p) != n_subjects) stop("meanp length does not match nSubjects")

choice_subject_trial <- matrix(rlnc[, , 1], nrow = n_subjects, ncol = n_trials)
reward_subject_trial <- matrix(rlnc[, , 2], nrow = n_subjects, ncol = n_trials)
choice <- t(choice_subject_trial)
reward <- t(reward_subject_trial)
storage.mode(choice) <- "integer"
storage.mode(reward) <- "integer"

# Show ratchet direction per subject
cat("\nRatchet direction by subject:\n")
for (s in 1:n_subjects) {
  dir <- if (mean_p[s] <= 0.5) "UPWARD (lr_pos active)" else "DOWNWARD (lr_neg active)"
  cat(sprintf("  S%d: p0=%.2f -> %s\n", s, mean_p[s], dir))
}

data_list <- list(
  nSubjects = n_subjects,
  nTrials   = n_trials,
  choice    = choice,
  reward    = reward,
  mean_p    = matrix(mean_p, nrow = 1L),
  eps       = eps
)

# --- Sampling settings ---
settings <- if (mode == "smoke") {
  list(chains = 2L, parallel_chains = 2L, threads_per_chain = 1L,
       warmup = 250L, sampling = 250L, adapt_delta = 0.90, max_treedepth = 12L)
} else {
  list(chains = 4L, parallel_chains = 4L, threads_per_chain = 2L,
       warmup = 2000L, sampling = 2000L, adapt_delta = 0.90, max_treedepth = 12L)
}

# --- Compile ---
cat("\nCompiling R1 (Ratchet RW)...\n")
model <- cmdstanr::cmdstan_model(staged_stan_file, cpp_options = list(stan_threads = TRUE))
cat(sprintf("Sampling mode: %s; subjects: %d; trials: %d; eps: %.3f\n",
            mode, n_subjects, n_trials, eps))

# --- Fit ---
fit <- model$sample(
  data = data_list,
  seed = seed,
  chains = settings$chains,
  parallel_chains = settings$parallel_chains,
  threads_per_chain = settings$threads_per_chain,
  iter_warmup = settings$warmup,
  iter_sampling = settings$sampling,
  adapt_delta = settings$adapt_delta,
  max_treedepth = settings$max_treedepth,
  refresh = if (mode == "smoke") 100L else 400L,
  output_dir = cmdstan_output_dir,
  output_basename = paste0("R1_", tag, "_", mode),
  save_cmdstan_config = TRUE
)

# --- Save ---
fit_rds <- file.path(fit_dir, paste0(tag, "_R1_fit.rds"))
fit$save_object(fit_rds)
file.copy(fit$output_files(), persistent_csv_dir, overwrite = TRUE)

# --- Diagnostics ---
core_vars <- c("lr_mu", "tau_mu", "lr", "tau", "lr_pos", "lr_neg", "lp__")
parameter_summary <- fit$summary(variables = core_vars)
utils::write.csv(parameter_summary, file.path(fit_dir, paste0(tag, "_R1_parameter_summary.csv")), row.names = FALSE)

diagnostic_summary <- fit$diagnostic_summary()
utils::write.csv(diagnostic_summary, file.path(fit_dir, paste0(tag, "_R1_diagnostic_summary.csv")), row.names = FALSE)

# --- LOO ---
log_lik_matrix <- fit$draws("log_lik", format = "matrix")
loo_result <- loo::loo(log_lik_matrix)
saveRDS(loo_result, file.path(fit_dir, paste0(tag, "_R1_loo.rds")))
capture.output(print(loo_result), file = file.path(fit_dir, paste0(tag, "_R1_loo.txt")))

# --- Metadata ---
metadata <- list(
  tag = tag, mode = mode,
  created_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S %z"),
  R_version = R.version.string,
  cmdstanr_version = as.character(utils::packageVersion("cmdstanr")),
  cmdstan_version = cmdstanr::cmdstan_version(),
  stan_file = normalizePath(stan_file, winslash = "/"),
  mat_file = normalizePath(mat_file, winslash = "/"),
  model = "R1 (Directional Ratchet RW)",
  nSubjects = n_subjects, nTrials = n_trials,
  eps = eps, seed = seed, settings = settings
)
saveRDS(metadata, file.path(fit_dir, paste0(tag, "_R1_fit_metadata.rds")))

cat("\n===== FIT COMPLETE =====\n")
cat(sprintf("Fit saved to: %s\n", fit_rds))
cat(sprintf("R-hat check: %s\n",
            ifelse(all(parameter_summary$rhat < 1.05, na.rm = TRUE),
                   "ALL < 1.05 (good)", "SOME >= 1.05 (check!)")))

cat("\n--- Group-level parameters ---\n")
print(parameter_summary[parameter_summary$variable %in% c("lr_mu", "tau_mu"), ], row.names = FALSE)

cat("\n--- Subject-level lr ---\n")
print(parameter_summary[grepl("^lr\\[", parameter_summary$variable), c("variable", "mean", "sd", "rhat")], row.names = FALSE)

cat("\n--- LOO-IC ---\n")
print(loo_result)

# --- Compare with M3.1 if available ---
m31_loo_file <- file.path(project_dir, "fits", "eye_valid7", "eye_valid7_loo.rds")
if (file.exists(m31_loo_file)) {
  m31_loo <- readRDS(m31_loo_file)
  comp <- loo::loo_compare(list(R1 = loo_result, M3.1 = m31_loo))
  cat("\n===== MODEL COMPARISON: R1 vs M3.1 =====\n")
  print(comp)
  cat(sprintf("\nLower LOOIC = better fit.\n"))
  cat(sprintf("M3.1 LOOIC = %.1f, R1 LOOIC = %.1f\n",
              m31_loo$estimates["looic", "Estimate"],
              loo_result$estimates["looic", "Estimate"]))
  delta <- loo_result$estimates["looic", "Estimate"] - m31_loo$estimates["looic", "Estimate"]
  cat(sprintf("Delta LOOIC (R1 - M3.1) = %+.1f\n", delta))
  if (delta < 0) {
    cat(">>> R1 (Ratchet) has LOWER LOOIC = BETTER fit than M3.1!\n")
  } else {
    cat(">>> M3.1 still has lower LOOIC = better fit than R1.\n")
  }
  p_diff <- round(m31_loo$estimates["p_loo", "Estimate"] - loo_result$estimates["p_loo", "Estimate"])
  cat(sprintf("R1 has %d fewer effective parameters.\n", p_diff))
}
