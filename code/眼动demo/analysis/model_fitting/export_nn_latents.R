# export_nn_latents.R — extract per-trial M3.1 latents from a fitted model, block-average, save CSV.
#
# Reads a cmdstanr fit (.rds), extracts lr_pos_time / lr_neg_time / p_time as posterior
# means (per trial, per subject), block-averages into 8 x 30-trial blocks, and writes a
# long CSV: subject_index, block, lr_pos, lr_neg, p.
#
# Usage:
#   Rscript export_nn_latents.R --fit-rds <path> --out <csv> [--n-trials 240 --block 30]

project_lib <- Sys.getenv("M31_R_LIB", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib")
if (dir.exists(project_lib)) .libPaths(c(project_lib, .libPaths()))
suppressPackageStartupMessages(library(cmdstanr))

args <- commandArgs(trailingOnly = TRUE)
get_arg <- function(flag, default = NULL) {
  i <- match(flag, args)
  if (is.na(i)) return(default)
  if (i == length(args)) stop("Missing value after ", flag)
  args[[i + 1L]]
}

fit_rds <- get_arg("--fit-rds", NULL)
out_csv <- get_arg("--out", NULL)
n_trials <- as.integer(get_arg("--n-trials", "240"))
block_size <- as.integer(get_arg("--block", "30"))

if (is.null(fit_rds) || !file.exists(fit_rds)) stop("fit .rds not found (--fit-rds)")
if (is.null(out_csv)) stop("need --out csv path")

fit <- readRDS(fit_rds)
n_subjects <- ncol(fit$draws("lr_pos1", format = "matrix"))
n_blocks <- n_trials %/% block_size

# posterior means, reshaped to [trial, subject] (Stan flat order is row-major trial-major)
lr_pos <- matrix(fit$summary("lr_pos_time")$mean, nrow = n_trials, ncol = n_subjects)
lr_neg <- matrix(fit$summary("lr_neg_time")$mean, nrow = n_trials, ncol = n_subjects)
p_time <- matrix(fit$summary("p_time")$mean, nrow = n_trials, ncol = n_subjects)

rows <- list()
for (b in 1:n_blocks) {
  idx <- ((b - 1) * block_size + 1):(b * block_size)
  lp <- colMeans(lr_pos[idx, , drop = FALSE])
  ln <- colMeans(lr_neg[idx, , drop = FALSE])
  pp <- colMeans(p_time[idx, , drop = FALSE])
  for (s in 1:n_subjects) {
    rows[[length(rows) + 1L]] <- data.frame(
      subject_index = s - 1L, block = b - 1L,
      lr_pos = lp[s], lr_neg = ln[s], p = pp[s]
    )
  }
}
out <- do.call(rbind, rows)
write.csv(out, out_csv, row.names = FALSE)
cat("wrote", nrow(out), "rows ->", out_csv, "\n")
