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

project_dir <- get_arg("--project-dir", "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting")
tag <- get_arg("--tag", "eye_valid7")
derived_dir <- get_arg("--derived-dir", file.path(project_dir, "derived"))
fit_dir <- get_arg("--fit-dir", file.path(project_dir, "fits", tag))
fit_file <- get_arg("--fit-file", file.path(fit_dir, paste0(tag, "_M3.1_fit.rds")))
behavior_file <- get_arg("--behavior-file", file.path(derived_dir, paste0(tag, "_behavior_trials_60.csv")))
subject_file <- get_arg("--subject-file", file.path(derived_dir, paste0(tag, "_subject_index.csv")))

for (f in c(fit_file, behavior_file, subject_file)) if (!file.exists(f)) stop("Required file not found: ", f)
fit <- readRDS(fit_file)
behavior <- utils::read.csv(behavior_file, stringsAsFactors = FALSE)
subjects <- utils::read.csv(subject_file, stringsAsFactors = FALSE)
if (anyDuplicated(behavior[c("subject", "trial_in_block")])) stop("Behavior table has duplicate subject/trial keys")
if (any(table(behavior$subject) != 60L)) stop("Every subject must have exactly 60 behavior trials")

latent_vars <- c("p_time", "L_time", "w_time", "lr_pos_time", "lr_neg_time")
draws <- fit$draws(variables = c(latent_vars, "y_pred"), format = "matrix")
draw_names <- colnames(draws)

summarize_draw <- function(x) {
  c(
    mean = mean(x),
    median = stats::median(x),
    q025 = unname(stats::quantile(x, 0.025)),
    q975 = unname(stats::quantile(x, 0.975))
  )
}

get_draw <- function(variable, trial, subject_index) {
  target <- sprintf("%s[%d,%d]", variable, trial, subject_index)
  j <- match(target, draw_names)
  if (is.na(j)) stop("Posterior variable not found: ", target)
  draws[, j]
}

rows <- vector("list", nrow(behavior))
for (i in seq_len(nrow(behavior))) {
  b <- behavior[i, ]
  s <- as.integer(b$subject_index)
  t <- as.integer(b$trial_in_block)
  p <- get_draw("p_time", t, s)
  L <- get_draw("L_time", t, s)
  w <- get_draw("w_time", t, s)
  lr_pos <- get_draw("lr_pos_time", t, s)
  lr_neg <- get_draw("lr_neg_time", t, s)
  y_pred <- get_draw("y_pred", t, s)
  signed_pe <- as.numeric(b$reward) - p
  unsigned_pe <- abs(signed_pe)
  alpha_used <- if (as.integer(b$reward) == 1L) lr_pos else lr_neg
  belief_update <- alpha_used * signed_pe
  transition_proximity <- 4 * w * (1 - w)
  delta_w <- if (t < 60L) get_draw("w_time", t + 1L, s) - w else rep(NA_real_, length(w))

  values <- list(
    p_time = p, L_time = L, w_time = w,
    lr_pos_time = lr_pos, lr_neg_time = lr_neg,
    signed_pe = signed_pe, unsigned_pe = unsigned_pe,
    alpha_used = alpha_used, belief_update = belief_update,
    transition_proximity = transition_proximity, delta_w = delta_w,
    choice_pred = y_pred
  )
  out <- b
  for (nm in names(values)) {
    z <- values[[nm]]
    if (all(is.na(z))) {
      sm <- c(mean = NA_real_, median = NA_real_, q025 = NA_real_, q975 = NA_real_)
    } else {
      sm <- summarize_draw(z[is.finite(z)])
    }
    for (stat in names(sm)) out[[paste0(nm, "_", stat)]] <- unname(sm[[stat]])
  }
  rows[[i]] <- out
}
trial_latents <- do.call(rbind, rows)

transition_rows <- vector("list", nrow(subjects))
for (i in seq_len(nrow(subjects))) {
  s <- subjects$subject_index[i]
  wmat <- vapply(seq_len(60L), function(t) get_draw("w_time", t, s), numeric(nrow(draws)))
  crossing <- apply(wmat >= 0.5, 1L, function(x) {
    hit <- which(x)
    if (length(hit)) hit[1] else NA_integer_
  })
  finite_crossing <- crossing[is.finite(crossing)]
  transition_rows[[i]] <- data.frame(
    subject = subjects$subject[i],
    subject_index = s,
    crossing_probability = mean(is.finite(crossing)),
    crossing_trial_median = if (length(finite_crossing)) stats::median(finite_crossing) else NA_real_,
    crossing_trial_q025 = if (length(finite_crossing)) unname(stats::quantile(finite_crossing, 0.025)) else NA_real_,
    crossing_trial_q975 = if (length(finite_crossing)) unname(stats::quantile(finite_crossing, 0.975)) else NA_real_
  )
}
transition_summary <- do.call(rbind, transition_rows)

dir.create(derived_dir, recursive = TRUE, showWarnings = FALSE)
latent_out <- file.path(derived_dir, paste0(tag, "_trial_latents.csv"))
transition_out <- file.path(derived_dir, paste0(tag, "_transition_summary.csv"))
utils::write.csv(trial_latents, latent_out, row.names = FALSE, fileEncoding = "UTF-8")
utils::write.csv(transition_summary, transition_out, row.names = FALSE, fileEncoding = "UTF-8")

cat("Trial latent table saved to:\n", latent_out, "\n", sep = "")
cat("Rows: ", nrow(trial_latents), "; subjects: ", length(unique(trial_latents$subject)), "\n", sep = "")
print(transition_summary, row.names = FALSE)
