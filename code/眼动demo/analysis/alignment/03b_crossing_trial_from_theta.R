# 03b_crossing_trial_from_theta.R
# 从 theta 后验直接计算每位被试 L 跨越 θ 的试次号
# L 轨迹是确定性的（仅取决于 p0 和实际奖励序列），theta 是后验随机变量
# crossing_trial = first t where L[t] >= theta[s]
#
# 用法:
#   Rscript 03b_crossing_trial_from_theta.R --tag full_analysis
#
# 输出: derived/{tag}_crossing_trial_subject.csv — 被试级 crossing trial 汇总
#       derived/{tag}_crossing_trial_draws.csv  — 逐 posterior draw 的 crossing (可选)

project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))
suppressPackageStartupMessages(library(cmdstanr))

args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

project_dir <- get_arg("--project-dir", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment")
tag         <- get_arg("--tag", "full_analysis")
derived_dir <- get_arg("--derived-dir", file.path(project_dir, "derived"))
fit_dir     <- get_arg("--fit-dir", file.path(project_dir, "fits", tag))
fit_file    <- get_arg("--fit-file", file.path(fit_dir, paste0(tag, "_M3.1_fit.rds")))
behavior_file <- get_arg("--behavior-file", file.path(derived_dir, paste0(tag, "_behavior_trials_60.csv")))
subject_file  <- get_arg("--subject-file", file.path(derived_dir, paste0(tag, "_subject_index.csv")))
save_draws    <- as.logical(get_arg("--save-draws", "FALSE"))

for (f in c(fit_file, behavior_file, subject_file)) {
  if (!file.exists(f)) stop("Required file not found: ", f)
}

cat("Loading M3.1 fit...\n")
fit <- readRDS(fit_file)

cat("Extracting theta posterior draws...\n")
theta_draws <- fit$draws("theta", format = "matrix")  # [n_draws, n_subjects]
n_draws <- nrow(theta_draws)
n_subjects <- ncol(theta_draws)
cat(sprintf("  Dimension: %d draws x %d subjects\n", n_draws, n_subjects))

# 读取行为数据计算确定性 L 轨迹
behavior <- utils::read.csv(behavior_file, stringsAsFactors = FALSE)
subjects <- utils::read.csv(subject_file, stringsAsFactors = FALSE)

# 构建每个被试的 p0 和 L 轨迹
# L 轨迹完全由 p0 和实际奖励序列决定，与学习率等参数无关
p0_vec       <- numeric(n_subjects)
L_trajectory <- matrix(NA_real_, nrow = n_subjects, ncol = 61L)  # trial 0..60
names(p0_vec) <- subjects$subject

for (i in seq_len(n_subjects)) {
  s_idx <- subjects$subject_index[i]
  subj_behav <- behavior[behavior$subject_index == s_idx, ]
  if (nrow(subj_behav) != 60L) stop(sprintf("Subject index %d: expected 60 trials, got %d", s_idx, nrow(subj_behav)))

  p0 <- subj_behav$p0[1]
  p0_vec[i] <- p0

  inc_r1 <- log(0.5) - log(p0)
  inc_r0 <- log(0.5) - log(1 - p0)

  L <- 0.0
  L_trajectory[i, 1L] <- L  # trial 0 (before any feedback)
  for (t in seq_len(60L)) {
    r <- subj_behav$reward[t]
    L <- L + r * inc_r1 + (1 - r) * inc_r0
    L_trajectory[i, t + 1L] <- L  # after trial t
  }
}

# 对每个 posterior draw 和每个被试，找到 crossing trial
cat("Computing crossing trials for each posterior draw...\n")
# crossing[t,s] = first t where L_trajectory[s, t+1] >= theta_draws[draw, s]
# (L_trajectory[s,1] is before trial 1; L_trajectory[s, t+1] is after trial t)
# w >= 0.5 at trial t uses L from BEFORE trial t, i.e. L_trajectory[s, t]
# So crossing occurs at trial t when L_trajectory[s, t] >= theta[s]
# (L before trial t exceeds theta)

# Precompute: at each trial t (1..60), L_before[t] = L_trajectory[s, t]
L_before <- L_trajectory[, 1:60, drop = FALSE]  # [n_subjects, 60]

# For each draw and subject: find first t where L_before[s, t] >= theta_draws[draw, s]
crossing_matrix <- matrix(NA_integer_, nrow = n_draws, ncol = n_subjects)
colnames(crossing_matrix) <- subjects$subject

# Process in batches to save memory
batch_size <- 1000L
n_batches <- ceiling(n_draws / batch_size)

for (b in seq_len(n_batches)) {
  start_idx <- (b - 1L) * batch_size + 1L
  end_idx   <- min(b * batch_size, n_draws)
  batch_draws <- theta_draws[start_idx:end_idx, , drop = FALSE]

  for (s in seq_len(n_subjects)) {
    theta_s <- batch_draws[, s]
    L_s <- L_before[s, ]  # length 60

    # For each draw, find first t where L_s[t] >= theta_s[draw]
    # Use vectorized comparison
    exceed <- outer(theta_s, L_s, function(th, l) l >= th)  # [n_batch, 60]
    # Find first TRUE per row
    first_true <- apply(exceed, 1L, function(x) {
      hit <- which(x)
      if (length(hit)) hit[1] else NA_integer_
    })
    crossing_matrix[start_idx:end_idx, s] <- first_true
  }

  if (b %% 5 == 0 || b == n_batches) {
    cat(sprintf("  Batch %d/%d done\n", b, n_batches))
  }
}

cat("Summarizing crossing trial posterior per subject...\n")

summarize_draw <- function(x) {
  finite_x <- x[is.finite(x)]
  c(
    n_draws         = length(x),
    n_crossed       = length(finite_x),
    crossing_prob   = mean(is.finite(x)),
    crossing_mean   = if (length(finite_x)) mean(finite_x) else NA_real_,
    crossing_median = if (length(finite_x)) stats::median(finite_x) else NA_real_,
    crossing_sd     = if (length(finite_x)) sd(finite_x) else NA_real_,
    crossing_q025   = if (length(finite_x)) unname(stats::quantile(finite_x, 0.025)) else NA_real_,
    crossing_q050   = if (length(finite_x)) unname(stats::quantile(finite_x, 0.500)) else NA_real_,
    crossing_q100   = if (length(finite_x)) unname(stats::quantile(finite_x, 0.975)) else NA_real_,
    crossing_min    = if (length(finite_x)) min(finite_x) else NA_integer_,
    crossing_max    = if (length(finite_x)) max(finite_x) else NA_integer_
  )
}

crossing_summary <- as.data.frame(t(apply(crossing_matrix, 2L, summarize_draw)))
crossing_summary$subject <- colnames(crossing_matrix)
crossing_summary$subject_index <- subjects$subject_index[match(crossing_summary$subject, subjects$subject)]
crossing_summary$p0 <- p0_vec[crossing_summary$subject]

# 重排顺序
crossing_summary <- crossing_summary[, c("subject", "subject_index", "p0",
  "n_draws", "n_crossed", "crossing_prob",
  "crossing_mean", "crossing_median", "crossing_sd",
  "crossing_q025", "crossing_q050", "crossing_q100",
  "crossing_min", "crossing_max")]

out_file <- file.path(derived_dir, paste0(tag, "_crossing_trial_subject.csv"))
utils::write.csv(crossing_summary, out_file, row.names = FALSE, fileEncoding = "UTF-8")
cat(sprintf("Subject-level crossing trial summary saved to:\n  %s\n", out_file))

# 可选：保存每个 draw 的 crossing trial
if (save_draws) {
  draws_out <- file.path(derived_dir, paste0(tag, "_crossing_trial_draws.csv"))
  utils::write.csv(crossing_matrix, draws_out, row.names = FALSE, fileEncoding = "UTF-8")
  cat(sprintf("Draw-level crossing trial matrix saved to:\n  %s\n", draws_out))
}

# 打印汇总
cat("\n=== Crossing Trial Summary (L >= theta) ===\n")
print(crossing_summary[, c("subject", "p0", "crossing_prob", "crossing_median", "crossing_q025", "crossing_q100")], row.names = FALSE)
