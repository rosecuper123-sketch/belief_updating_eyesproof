# fit_m31_nn.R — fit M3.1 to NN-generated subject CSV (nTrials = 240).
#
# Variant of 02_fit_m31.R that reads a long-table CSV (subject_index, trial_in_block,
# choice, reward, p0) produced by belief_update_rnn/formal_batch/analysis/extract_m3_subjects.py,
# builds the Stan data list with nTrials = 240, and runs the same cmdstanr M3.1 hierarchical fit.
#
# Usage:
#   Rscript fit_m31_nn.R --csv <path> --tag <tag> --mode smoke|final
#

project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))
suppressPackageStartupMessages({
  library(cmdstanr)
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
tag <- get_arg("--tag", "nn_fit")
mode <- match.arg(get_arg("--mode", "final"), c("smoke", "final"))
csv_file <- get_arg("--csv", NULL)
fit_dir <- get_arg("--fit-dir", file.path(project_dir, "fits", tag))
runtime_root <- get_arg("--runtime-root", "C:/tmp/m31_runtime")
stan_file <- get_arg("--stan-file", file.path(project_dir, "M3.1.stan"))
cmdstan_path <- get_arg("--cmdstan-path", "C:/Users/HONOR/.cmdstan/cmdstan-2.38.0")
k <- as.numeric(get_arg("--k", "10"))
seed <- as.integer(get_arg("--seed", "13283435"))

if (is.null(csv_file) || !file.exists(csv_file)) stop("CSV file not found (use --csv): ", csv_file)
if (!file.exists(stan_file)) stop("Stan file not found: ", stan_file)
if (!dir.exists(cmdstan_path)) stop("CmdStan directory not found: ", cmdstan_path)

dir.create(fit_dir, recursive = TRUE, showWarnings = FALSE)
persistent_csv_dir <- file.path(fit_dir, "cmdstan_csv")
dir.create(persistent_csv_dir, recursive = TRUE, showWarnings = FALSE)
model_runtime_dir <- file.path(runtime_root, "model")
runtime_dir <- file.path(runtime_root, tag)
cmdstan_output_dir <- file.path(runtime_dir, "cmdstan_csv")
dir.create(model_runtime_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(cmdstan_output_dir, recursive = TRUE, showWarnings = FALSE)
staged_stan_file <- file.path(model_runtime_dir, "M3.1.stan")
needs_stage <- !file.exists(staged_stan_file) ||
  !identical(unname(tools::md5sum(stan_file)), unname(tools::md5sum(staged_stan_file)))
if (needs_stage && !file.copy(stan_file, staged_stan_file, overwrite = TRUE)) {
  stop("Could not stage Stan file: ", staged_stan_file)
}
cmdstanr::set_cmdstan_path(cmdstan_path)

# --- read NN long-table CSV (subject-major) and pivot to [trial, subject] ---
df <- read.csv(csv_file, stringsAsFactors = FALSE)
required <- c("subject_index", "trial_in_block", "choice", "reward", "p0")
if (!all(required %in% names(df))) stop("CSV must have columns: ", paste(required, collapse = ", "))
df <- df[order(df$subject_index, df$trial_in_block), ]
n_subjects <- length(unique(df$subject_index))
n_trials <- length(unique(df$trial_in_block))
if (nrow(df) != n_subjects * n_trials) stop("CSV rows != nSubjects * nTrials")
choice <- matrix(as.integer(df$choice), nrow = n_trials, ncol = n_subjects)
reward <- matrix(as.integer(df$reward), nrow = n_trials, ncol = n_subjects)
p0_by_subject <- sapply(sort(unique(df$subject_index)), function(s) df$p0[df$subject_index == s][1])
mean_p <- matrix(as.numeric(p0_by_subject), nrow = 1L)

data_list <- list(
  nSubjects = n_subjects,
  nTrials = n_trials,
  choice = choice,
  reward = reward,
  mean_p = mean_p,
  k = k
)

settings <- if (mode == "smoke") {
  list(chains = 2L, parallel_chains = 2L, threads_per_chain = 1L, warmup = 250L, sampling = 250L, adapt_delta = 0.90, max_treedepth = 12L)
} else {
  list(chains = 4L, parallel_chains = 4L, threads_per_chain = 2L, warmup = 2000L, sampling = 2000L, adapt_delta = 0.95, max_treedepth = 14L)
}

cat("Compiling M3.1 (threading)...\n")
model <- cmdstanr::cmdstan_model(staged_stan_file, cpp_options = list(stan_threads = TRUE))
cat("Sampling mode:", mode, "; subjects:", n_subjects, "; trials:", n_trials, "\n", sep = " ")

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
  output_basename = paste0("M3.1_", tag, "_", mode),
  save_cmdstan_config = TRUE
)

fit_rds <- file.path(fit_dir, paste0(tag, "_M3.1_fit.rds"))
fit$save_object(fit_rds)
file.copy(fit$output_files(), persistent_csv_dir, overwrite = TRUE)

core_vars <- c(
  "lr_pos_mu1", "lr_pos_mu2", "lr_neg_mu1", "lr_neg_mu2",
  "tau_mu", "theta_mu_out", "lr_pos1", "lr_pos2", "lr_neg1",
  "lr_neg2", "tau", "theta", "lp__"
)
parameter_summary <- fit$summary(variables = core_vars)
utils::write.csv(parameter_summary, file.path(fit_dir, paste0(tag, "_parameter_summary.csv")), row.names = FALSE)

diagnostic_summary <- fit$diagnostic_summary()
utils::write.csv(diagnostic_summary, file.path(fit_dir, paste0(tag, "_diagnostic_summary.csv")), row.names = FALSE)

cat("Fit saved to:\n", fit_rds, "\n", sep = "")
cat("--- group-level parameters ---\n")
print(parameter_summary[parameter_summary$variable %in% c("lr_pos_mu1", "lr_pos_mu2", "lr_neg_mu1", "lr_neg_mu2", "tau_mu", "theta_mu_out"), ], row.names = FALSE)
cat("--- diagnostics ---\n")
print(diagnostic_summary, row.names = FALSE)
