project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))
suppressPackageStartupMessages(library(cmdstanr))
suppressPackageStartupMessages(library(R.matlab))

args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

project_dir <- get_arg("--project-dir", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment")
model_dir <- get_arg("--model-dir", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting")
tag <- get_arg("--tag", "alignment")
mode <- get_arg("--mode", "final")
out_dir <- get_arg("--output-dir", file.path(project_dir, "derived"))
fit_dir <- get_arg("--fit-dir", file.path(project_dir, "fits", tag))
k_val <- as.numeric(get_arg("--k", "10"))
seed <- as.integer(get_arg("--seed", "13283435"))
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(fit_dir, recursive = TRUE, showWarnings = FALSE)

stan_file <- get_arg("--stan-file", file.path(model_dir, "M3.1.stan"))
group_file <- get_arg("--group-file", file.path(out_dir, paste0(tag, "_group_behavior_60.mat")))
if (!file.exists(stan_file)) stop("Stan file not found: ", stan_file)
if (!file.exists(group_file)) stop("Group data file not found: ", group_file)

group_data <- readMat(group_file)
rlnc <- group_data$result
n_subjects <- dim(rlnc)[1]
n_trials <- dim(rlnc)[2]
if (dim(rlnc)[3] != 2L) stop("result must have 3rd dim = 2")
mean_p <- as.numeric(group_data$meanp)
if (length(mean_p) != n_subjects) stop("meanp length != nSubjects")

choice_subject_trial <- matrix(as.integer(rlnc[, , 1]), nrow = n_subjects, ncol = n_trials)
reward_subject_trial <- matrix(as.integer(rlnc[, , 2]), nrow = n_subjects, ncol = n_trials)
choice <- t(choice_subject_trial)
reward <- t(reward_subject_trial)
storage.mode(choice) <- "integer"
storage.mode(reward) <- "integer"

stan_data <- list(
  nSubjects = n_subjects,
  nTrials = n_trials,
  choice = choice,
  reward = reward,
  mean_p = matrix(mean_p, nrow = 1L),
  k = k_val
)

# Compile with threading support (use cached exe if available)
runtime_root <- "C:/tmp/m31_runtime"
model_runtime_dir <- file.path(runtime_root, "model")
dir.create(model_runtime_dir, recursive = TRUE, showWarnings = FALSE)
staged_stan_file <- file.path(model_runtime_dir, "M3.1.stan")
if (!file.exists(staged_stan_file) ||
    !identical(unname(tools::md5sum(stan_file)), unname(tools::md5sum(staged_stan_file)))) {
  file.copy(stan_file, staged_stan_file, overwrite = TRUE)
}
model <- cmdstan_model(staged_stan_file, compile = TRUE, cpp_options = list(stan_threads = TRUE))

if (mode == "smoke") {
  sampling_params <- list(
    chains = 2, parallel_chains = 2, iter_warmup = 250, iter_sampling = 250,
    adapt_delta = 0.90, max_treedepth = 12, seed = seed,
    show_messages = FALSE
  )
} else {
  sampling_params <- list(
    chains = 4, parallel_chains = 4, threads_per_chain = 2,
    iter_warmup = 4000, iter_sampling = 4000,
    adapt_delta = 0.98, max_treedepth = 15, metric = "dense_e",
    seed = seed, refresh = 400, show_messages = FALSE
  )
}

  # Chain-specific init to improve exploration of hierarchical posteriors
  init_fun <- function(chain_id) {
    set.seed(seed + chain_id * 1000)
    list(
      lr_pos_mu_raw1 = rnorm(1, 0, 0.5),
      lr_pos_mu_raw2 = rnorm(1, 0, 0.5),
      lr_neg_mu_raw1 = rnorm(1, 0, 0.5),
      lr_neg_mu_raw2 = rnorm(1, 0, 0.5),
      tau_mu_raw     = rnorm(1, 0, 0.5),
      theta_mu       = rnorm(1, -1.5, 0.5),
      lr_pos_sd_raw1 = runif(1, 0.1, 1.0),
      lr_pos_sd_raw2 = runif(1, 0.1, 1.0),
      lr_neg_sd_raw1 = runif(1, 0.1, 1.0),
      lr_neg_sd_raw2 = runif(1, 0.1, 1.0),
      tau_sd_raw     = runif(1, 0.1, 1.0),
      theta_sd       = runif(1, 0.1, 1.0)
    )
  }

  fit <- do.call(model$sample, c(list(data = stan_data, init = init_fun), sampling_params))

fit_file <- file.path(fit_dir, paste0(tag, "_M3.1_fit.rds"))
fit$save_object(fit_file)

summary <- fit$summary()
summary_file <- file.path(fit_dir, paste0(tag, "_M3.1_summary.csv"))
utils::write.csv(summary, summary_file, row.names = FALSE, fileEncoding = "UTF-8")

diag <- fit$cmdstan_diagnose()
diag_file <- file.path(fit_dir, paste0(tag, "_M3.1_diagnose.txt"))
if (is.character(diag)) {
  writeLines(diag, diag_file)
} else {
  capture.output(print(diag), file = diag_file)
}

if (requireNamespace("loo", quietly = TRUE)) {
  log_lik <- fit$draws("log_lik", format = "matrix")
  if (!is.null(log_lik)) {
    loo_result <- loo::loo(log_lik)
    loo_file <- file.path(fit_dir, paste0(tag, "_M3.1_loo.rds"))
    saveRDS(loo_result, loo_file)
  }
}

cat("Fit saved to:\n", fit_file, "\n", sep = "")
cat("Diagnosis:\n")
if (is.character(diag)) {
  cat(diag, sep = "\n")
} else {
  print(diag)
}
