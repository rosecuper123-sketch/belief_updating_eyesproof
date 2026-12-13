#
# 15_cluster_permutation.R — Timepoint regression + temporal cluster permutation
#
# Phase 3 of the advanced pupil–model joint analysis.
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# For each subject × each 10 ms timepoint, a within-subject linear model:
#   pupil_prefb_corrected(t) ~ unsigned_pe_z + w_z + pe_x_w + reward + trial_z
#                              + rt_z + gaze_x_mean + gaze_y_mean
# gives subject-specific beta timecourses for PE, w and PE×w.
#
# Group inference = Scheme A unified sign-flip permutation:
#   - one-sample t per timepoint per effect
#   - cluster-forming threshold: two-sided p<.025 (primary) / p<.05 (sensitivity)
#   - cluster mass = sum(|t|), positive/negative clusters separate
#   - each subject's THREE beta curves flipped together by ±1
#     (preserves temporal autocorrelation; exact enumeration 2^Nsubj = 8192)
#   - per permutation keep the GLOBAL max cluster mass across the 3 effects × 2 signs
#   - corrected cluster p = P(null global max >= observed mass)  → controls
#     FWER across time × 3 effects × 2 signs.
#
# PRIMARY effect = PE×State interaction; SECONDARY = PE main, State main.
#
# Outputs:
#   output/advanced/data/timepoint_beta_summary.csv   (subject-level betas)
#   output/advanced/data/timepoint_group_t.csv        (group t, p, cluster id, significant)
#   output/advanced/data/cluster_permutation_results.csv
#   output/advanced/data/null_max_mass_distribution.csv
#   output/advanced/figures/fig4_timepoint_t_clusters.png/pdf
#   output/advanced/figures/fig5_cluster_permutation.png/pdf
#
# Input: output/advanced/data/feedback_timecourse_100hz.csv
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressMessages({
  library(ggplot2)
  library(dplyr)
  library(tidyr)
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

# ---- Parameters (cluster-forming thresholds) ----
ALPHA_PRIMARY <- 0.025   # two-sided -> each tail p = alpha/2
ALPHA_SENS    <- 0.05
N_PERM_CAP    <- 20      # exact enumeration if Nsubj <= 20, else random 10000

# ---- Load ----
INPUT <- file.path(DIR_ADV, "data", "feedback_timecourse_100hz.csv")
dat <- read.csv(INPUT, stringsAsFactors = FALSE, encoding = "UTF-8")
dat$trial_valid <- as.logical(dat$trial_valid)
dat$bin_valid <- as.logical(dat$bin_valid)
dat <- subset(dat, trial_valid == TRUE & bin_valid == TRUE)

mcols <- c("pupil_prefb_corrected", "unsigned_pe_z", "w_z", "pe_x_w",
           "reward", "trial_z", "rt_z", "gaze_x_mean", "gaze_y_mean",
           "time_from_feedback_ms", "subject")
dat <- dat[complete.cases(dat[, mcols]), ]

# ---- Analysis-set exclusion ----
# S26: M3.1 fit is degenerate — L_time == 0 for all 60 trials (p0 = 0.5 makes
# inc_r1 = inc_r0 = 0, so the evidence accumulator never updates), hence w_time
# is constant with ZERO within-subject variance and w_z / pe_x_w are undefined
# (0/0). S26 cannot contribute to any state-dependent analysis and is excluded
# from the (single, unified) analysis set. Rationale recorded in research log.
EXCLUDE_SUBJECTS <- "S26"
for (excl in EXCLUDE_SUBJECTS) {
  if (excl %in% dat$subject) {
    dat <- dat[dat$subject != excl, ]
    cat(sprintf("EXCLUDING %s (degenerate w_time; zero within-subject variance)\n", excl))
  }
}
dat$subject <- factor(dat$subject)
subjects <- levels(dat$subject)
time_grid <- sort(unique(dat$time_from_feedback_ms))
N <- length(subjects)
cat(sprintf("Subjects=%d, timepoints=%d, rows=%d\n", N, length(time_grid), nrow(dat)))

# ---- Per-subject × timepoint regressions ----
effect_cols <- c("unsigned_pe_z" = "beta_PE", "w_z" = "beta_w", "pe_x_w" = "beta_ix")
tcrit_prim <- qt(1 - ALPHA_PRIMARY / 2, df = N - 1)
tcrit_sens <- qt(1 - ALPHA_SENS / 2, df = N - 1)
cat(sprintf("Cluster-forming t-critical: primary(2-side %.3f) = %.3f, sens = %.3f\n",
            ALPHA_PRIMARY, tcrit_prim, tcrit_sens))

beta_list <- list(beta_PE = matrix(NA_real_, nrow = N, ncol = length(time_grid)),
                  beta_w  = matrix(NA_real_, nrow = N, ncol = length(time_grid)),
                  beta_ix = matrix(NA_real_, nrow = N, ncol = length(time_grid)))
kappa_mat <- matrix(NA_real_, nrow = N, ncol = length(time_grid))
n_eff_used <- matrix(NA_real_, nrow = N, ncol = length(time_grid))
estimable <- matrix(FALSE, nrow = N, ncol = length(time_grid))

cat("\nRunning per-subject × timepoint regressions ...\n")
for (si in seq_along(subjects)) {
  sdat <- droplevels(subset(dat, subject == subjects[si]))
  for (ti in seq_along(time_grid)) {
    td <- subset(sdat, time_from_feedback_ms == time_grid[ti])
    if (nrow(td) < 20) next
    mm <- tryCatch(model.matrix(~ unsigned_pe_z + w_z + pe_x_w + reward + trial_z +
                                  rt_z + gaze_x_mean + gaze_y_mean, data = td),
                   error = function(e) NULL)
    if (is.null(mm)) next
    qr_mm <- qr(mm)
    rnk <- qr_mm$rank
    if (rnk < ncol(mm)) next                      # rank-deficient -> not estimable
    kappa_v <- tryCatch(kappa(mm), error = function(e) NA_real_)
    fit <- tryCatch(lm(pupil_prefb_corrected ~ unsigned_pe_z + w_z + pe_x_w +
                         reward + trial_z + rt_z + gaze_x_mean + gaze_y_mean,
                       data = td), error = function(e) NULL)
    if (is.null(fit)) next
    cf <- coef(fit)
    if (any(is.na(cf))) next                      # aliased coefficient
    se <- summary(fit)$coefficients[, 2]
    if (any(!is.finite(se)) || any(se == 0)) next # not identifiable
    estimable[si, ti] <- TRUE
    kappa_mat[si, ti] <- kappa_v
    n_eff_used[si, ti] <- nrow(td)
    for (e in names(effect_cols)) {
      beta_list[[effect_cols[e]]][si, ti] <- cf[[e]]
    }
  }
}
cat(sprintf("Estimable cells: %.1f%%\n",
            100 * mean(estimable, na.rm = TRUE)))

# ---- Group t per timepoint per effect (observed) ----
group_t <- data.frame()
for (e in names(effect_cols)) {
  B <- beta_list[[effect_cols[e]]]
  tvals <- apply(B, 2, function(x) {
    x <- x[is.finite(x)]
    if (length(x) < 3) return(NA_real_)
    m <- mean(x); s <- sd(x)
    if (!is.finite(s) || s == 0) NA_real_ else m / (s / sqrt(length(x)))
  })
  group_t <- rbind(group_t, data.frame(
    effect = effect_cols[e], time_from_feedback_ms = time_grid, t = tvals,
    df = N - 1, p = 2 * pt(-abs(tvals), df = N - 1)))
}
write.csv(group_t, file.path(DIR_ADV, "data", "timepoint_group_t.csv"), row.names = FALSE)

# Subject-level beta summary (long format)
beta_long <- do.call(rbind, lapply(names(effect_cols), function(e) {
  df2 <- as.data.frame(beta_list[[effect_cols[[e]]]])
  names(df2) <- time_grid
  df2$subject <- subjects
  tidyr::pivot_longer(df2, all_of(as.character(time_grid)),
                      names_to = "time_from_feedback_ms", values_to = "beta") |>
    mutate(time_from_feedback_ms = as.numeric(time_from_feedback_ms), effect = effect_cols[[e]])
}))
beta_long$estimable <- rep(as.vector(estimable), times = length(effect_cols))
write.csv(beta_long, file.path(DIR_ADV, "data", "timepoint_beta_summary.csv"), row.names = FALSE)
cat("-> output/advanced/data/timepoint_beta_summary.csv\n")

# ---- Cluster detection on a t-vector ----
detect_clusters <- function(tvals, tcrit) {
  tvals[is.na(tvals)] <- 0   # no-data timepoints -> not in any cluster
  sign <- ifelse(tvals > 0, 1L, ifelse(tvals < 0, -1L, 0L))
  over <- (abs(tvals) >= tcrit) & (sign != 0L)
  code <- ifelse(over, sign, 0L)
  r <- rle(code)
  ends <- cumsum(r$lengths)
  starts <- ends - r$lengths + 1L
  masses <- numeric(0); starts_keep <- integer(0); ends_keep <- integer(0); signs_keep <- integer(0)
  for (k in seq_along(r$lengths)) {
    if (r$values[k] == 0L) next
    idx <- starts[k]:ends[k]
    masses <- c(masses, sum(abs(tvals[idx])))
    starts_keep <- c(starts_keep, starts[k]); ends_keep <- c(ends_keep, ends[k])
    signs_keep <- c(signs_keep, r$values[k])
  }
  if (length(masses) == 0) return(NULL)
  data.frame(start_idx = starts_keep, end_idx = ends_keep,
             start_ms = time_grid[starts_keep], end_ms = time_grid[ends_keep],
             sign = signs_keep, mass = masses)
}

# ---- Sign-flip permutation (Scheme A unified) ----
# Sign flips do not change per-timepoint SE; only numerators change.
# Precompute per-timepoint SE from observed (finite) betas.
se_t <- sapply(effect_cols, function(e) {
  B <- beta_list[[e]]
  apply(B, 2, function(x) {
    x <- x[is.finite(x)]
    if (length(x) < 3) return(NA_real_)
    s <- sd(x)
    if (!is.finite(s) || s == 0) NA_real_ else s / sqrt(length(x))
  })
}, USE.NAMES = TRUE)   # 300 x 3 matrix

# Encode betas as N x 300 matrices (finite cells only; treat NA as 0 after
# sign flip; NA cells contribute neither mean nor SE — masked consistently).
finite_mask <- array(FALSE, dim = c(N, length(time_grid), 3))
B_mat <- array(0, dim = c(N, length(time_grid), 3))
for (ei in 1:3) {
  B_mat[,, ei] <- beta_list[[ei]]
  finite_mask[,, ei] <- is.finite(B_mat[,, ei])
}
B_mat[is.na(B_mat)] <- 0

# Exact enumeration of sign patterns
if (N <= N_PERM_CAP) {
  sign_patterns <- as.matrix(expand.grid(rep(list(c(-1L, 1L)), N)))
  cat(sprintf("Exact enumeration: 2^%d = %d sign-flip permutations\n", N, nrow(sign_patterns)))
} else {
  nperm <- 10000
  sign_patterns <- matrix(sample(c(-1L, 1L), nperm * N, replace = TRUE), nrow = nperm, ncol = N)
  cat(sprintf("Random sign-flip: %d permutations\n", nperm))
}
nperm <- nrow(sign_patterns)

t_for_perm <- function(flips) {
  # flips: length-N integer vector of ±1; returns 300x3 matrix of t-values.
  # Timepoints with <3 finite subjects already get NA via se_t (sd undefined).
  tvals <- matrix(NA_real_, nrow = length(time_grid), ncol = 3)
  for (ei in 1:3) {
    num <- colSums(B_mat[, , ei] * flips)   # sum over subjects
    cnt <- colSums(finite_mask[, , ei])
    mean_v <- num / pmax(cnt, 1)
    tvals[, ei] <- mean_v / se_t[, ei]
  }
  tvals
}

cat("Running sign-flip permutations ...\n")
null_max <- numeric(nperm)
obs_clusters_all <- list()   # list per effect of data.frame clusters (observed)

# observed clusters
t_obs <- t_for_perm(rep(1L, N))
for (ei in 1:3) {
  obs_clusters_all[[ei]] <- detect_clusters(t_obs[, ei], tcrit_prim)
}
# sensitivity threshold clusters (separately recorded)
obs_clusters_sens <- lapply(1:3, function(ei) detect_clusters(t_obs[, ei], tcrit_sens))

for (pi in seq_len(nperm)) {
  flips <- sign_patterns[pi, ]
  t_perm <- t_for_perm(flips)
  gmax <- 0
  for (ei in 1:3) {
    cl <- detect_clusters(t_perm[, ei], tcrit_prim)
    if (!is.null(cl)) gmax <- max(gmax, max(cl$mass))
  }
  null_max[pi] <- gmax
  if (pi %% 2000 == 0) cat(sprintf("  perm %d/%d (null max so far %.1f)\n",
                                   pi, nperm, max(null_max)))
}
cat(sprintf("Permutations done. Null max mass: median=%.2f max=%.2f\n",
            median(null_max), max(null_max)))

# ---- Corrected p for observed clusters (primary threshold) ----
res_list <- list()
for (ei in 1:3) {
  cl <- obs_clusters_all[[ei]]
  if (is.null(cl)) next
  cl$effect <- effect_cols[[ei]]
  cl$corrected_p <- vapply(cl$mass, function(m) mean(null_max >= m), numeric(1))
  cl$significant <- cl$corrected_p < 0.05
  res_list[[length(res_list) + 1]] <- cl
}
results <- do.call(rbind, res_list)
write.csv(results, file.path(DIR_ADV, "data", "cluster_permutation_results.csv"), row.names = FALSE)

null_df <- data.frame(max_cluster_mass = null_max)
write.csv(null_df, file.path(DIR_ADV, "data", "null_max_mass_distribution.csv"), row.names = FALSE)

cat("\n===== Cluster permutation results (primary threshold p<.025) =====\n")
if (nrow(results) == 0) {
  cat("No observed clusters at the primary threshold.\n")
} else {
  print(results %>% arrange(effect, start_ms), digits = 4)
}
cat("\nSensitivity-threshold (p<.05) cluster counts:\n")
for (ei in 1:3) {
  cl <- obs_clusters_sens[[ei]]
  cat(sprintf("  %s: %d clusters\n", effect_cols[[ei]],
              if (is.null(cl)) 0 else nrow(cl)))
}

# ---- Mark significant clusters on group_t ----
group_t$significant_prim <- FALSE
group_t$significant_sens <- FALSE

# Mark via interval join (effect × time-range × sign)
# (use `results`, which already carries effect + corrected_p + significant)
if (nrow(results) > 0) {
  sig_map <- results[, c("effect", "start_ms", "end_ms", "sign", "significant")]
} else {
  sig_map <- data.frame(effect = character(), start_ms = numeric(), end_ms = numeric(),
                        sign = integer(), significant = logical())
}
group_t$significant_prim <- FALSE
group_t$significant_sens <- FALSE
for (i in seq_len(nrow(group_t))) {
  m <- which(sig_map$effect == group_t$effect[i] &
               group_t$time_from_feedback_ms[i] >= sig_map$start_ms &
               group_t$time_from_feedback_ms[i] <= sig_map$end_ms &
               sign(group_t$t[i]) == sig_map$sign)
  if (length(m)) group_t$significant_prim[i] <- any(sig_map$significant[m])
}
for (ei in 1:3) {
  cl <- obs_clusters_sens[[ei]]
  if (is.null(cl)) next
  for (i in which(group_t$effect == effect_cols[[ei]])) {
    if (any(group_t$time_from_feedback_ms[i] >= cl$start_ms &
            group_t$time_from_feedback_ms[i] <= cl$end_ms &
            sign(group_t$t[i]) == cl$sign)) {
      group_t$significant_sens[i] <- TRUE
    }
  }
}
write.csv(group_t, file.path(DIR_ADV, "data", "timepoint_group_t.csv"), row.names = FALSE)

# ---- Figures ----
theme_adv <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank())

eff_lab <- c(beta_PE = "PE (unsigned_pe_z)",
             beta_w = "State (w_z)",
             beta_ix = "PE × State (pe_x_w)")

# fig4: observed t(t) with significant clusters shaded
g4 <- ggplot(group_t, aes(time_from_feedback_ms, t)) +
  geom_hline(yintercept = c(-tcrit_prim, tcrit_prim), linetype = "dashed", color = "grey60") +
  geom_hline(yintercept = 0, color = "grey40") +
  geom_line(linewidth = 0.7) +
  geom_point(aes(color = significant_prim), size = 1.4) +
  scale_color_manual(values = c("FALSE" = NA, "TRUE" = "firebrick"),
                     name = "Corrected cluster (p<.05)", drop = FALSE) +
  facet_wrap(~ effect, ncol = 1, scales = "free_y",
             labeller = labeller(effect = eff_lab)) +
  labs(x = "Time from feedback (ms)", y = "Group t-statistic",
       title = "Timepoint one-sample t (df=12); dashed = cluster-forming threshold p<.025",
       subtitle = "Red points lie inside FWER-corrected significant clusters (Scheme A)") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig4_timepoint_t_clusters.png"), g4, width = 7, height = 8, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig4_timepoint_t_clusters.pdf"), g4, width = 7, height = 8)

# fig5: null distribution + observed masses
null_df2 <- data.frame(max_cluster_mass = null_max)
obs_df <- data.frame(effect = results$effect, mass = results$mass)
g5 <- ggplot(null_df2, aes(max_cluster_mass)) +
  geom_histogram(bins = 60, fill = "grey75", color = "white") +
  geom_vline(data = obs_df, aes(xintercept = mass, color = effect),
             linewidth = 1) +
  scale_color_brewer(palette = "Dark2") +
  labs(x = "Global max cluster mass (null)", y = "Permutations",
       title = sprintf("Sign-flip null distribution of global max cluster mass (N=%d perms)", nperm),
       color = "Observed cluster") +
  theme_adv
ggsave(file.path(DIR_ADV, "figures", "fig5_cluster_permutation.png"), g5, width = 8, height = 5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig5_cluster_permutation.pdf"), g5, width = 8, height = 5)

cat("\n=== 15_cluster_permutation.R done ===\n")
