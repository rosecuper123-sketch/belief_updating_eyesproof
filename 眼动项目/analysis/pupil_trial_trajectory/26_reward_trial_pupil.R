#
# 26_reward_trial_pupil.R — Does the valence (win vs loss) pupil difference change across trials?
#
# Question: Does the Win−Loss difference in post-feedback pupil size vary over
#           trials (i.e. reward_y × trial interaction)?
#
# DV: feedback pupil (pre-fb corrected): feedback_pupil_corrected (summary) +
#     fb_early/mid/late_prefb_corrected (subwindows).
# reward_y merged from aligned_eye_latents.csv -> factor Loss(0)/Win(1).
#
# Models (LMM, (1|subject), REML=FALSE):
#   L (linear):   dv ~ reward_y * trial10 + rt_cwc + blink_count_trial + unsigned_pe_cwc
#   Q (quadratic): dv ~ reward_y * trial10 + reward_y:trial10_sq + trial10_sq
#                     + rt_cwc + blink_count_trial + unsigned_pe_cwc
#
# Key: reward_yWin:trial10 (valence diff changes linearly with trial),
#      reward_yWin:trial10_sq (quadratic). Simple slopes: Win−Loss at ±1 SD.
#
# Input : output/analysis_ready.csv  +  ../alignment/aligned/aligned_eye_latents.csv
# Output: output/tables/reward_trial_pupil_results.csv, reward_trial_pupil_slopes.csv
#         output/figures/reward_trial_pupil_{trajectory,forest}.pdf/png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(lme4)
  library(lmerTest)
  library(ggplot2)
  library(dplyr)
  library(tidyr)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))
dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

theme_blink <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"),
        legend.position = "bottom")

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ---- Load & merge reward_y ----
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "trial_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df$subject <- factor(df$subject)
df <- subset(df, analysis_include == TRUE)

aligned <- read.csv("../alignment/aligned/aligned_eye_latents.csv",
                    stringsAsFactors = FALSE, encoding = "UTF-8")
aligned$subject <- factor(aligned$subject)
df <- merge(df, aligned[, c("subject", "global_trial_id", "reward_y", "choice_y")],
            by = c("subject", "global_trial_id"), all.x = TRUE)
df$reward_y <- factor(df$reward_y, levels = c(0, 1), labels = c("Loss", "Win"))

df$trial10 <- df$trial_cwc / 10
df$trial10_sq <- df$trial10^2

cat(sprintf("Sample: %d trials, %d subjects; Win/Loss %s\n",
            nrow(df), length(unique(df$subject)),
            paste(table(df$reward_y), collapse = "/")))

# ---- Helpers ----
WINDOWS <- c(feedback = "feedback_pupil_corrected",
             fb_early = "fb_early_prefb_corrected",
             fb_mid   = "fb_mid_prefb_corrected",
             fb_late  = "fb_late_prefb_corrected")

COV <- "rt_cwc + blink_count_trial + unsigned_pe_cwc"

fit_lmer <- function(f) {
  tryCatch(lmer(as.formula(paste(f, "+ (1 | subject)")), data = df,
                REML = FALSE, control = lmer_opt),
           error = function(e) NULL)
}

extract_terms <- function(m, model, window) {
  if (is.null(m)) return(NULL)
  co <- summary(m)$coefficients
  terms <- c("reward_yWin", "reward_yWin:trial10", "reward_yWin:trial10_sq")
  out <- lapply(terms, function(t) {
    idx <- which(rownames(co) == t)
    if (length(idx) == 0) idx <- grep(t, rownames(co), fixed = TRUE)
    if (length(idx) == 0) {
      return(data.frame(model = model, window = window, term = t,
                        estimate = NA_real_, se = NA_real_, df = NA_real_,
                        t = NA_real_, p = NA_real_))
    }
    r <- co[idx[1], ]
    data.frame(model = model, window = window, term = t,
               estimate = r[["Estimate"]], se = r[["Std. Error"]],
               df = r[["df"]], t = r[["t value"]], p = r[["Pr(>|t|)"]])
  })
  out <- do.call(rbind, out)
  out$ci_lower <- out$estimate - 1.96 * out$se
  out$ci_upper <- out$estimate + 1.96 * out$se
  out
}

winloss_at <- function(m, t) {
  if (is.null(m)) return(c(est = NA_real_, se = NA_real_))
  b <- fixef(m); V <- vcov(m)
  terms <- c("reward_yWin", "reward_yWin:trial10", "reward_yWin:trial10_sq")
  idx <- sapply(terms, function(tt) {
    i <- which(names(b) == tt)
    if (length(i) == 0) i <- grep(tt, names(b), fixed = TRUE)
    if (length(i) == 0) NA_integer_ else i[1]
  })
  g <- c(1, t, t^2); g <- g[!is.na(idx)]; idx <- idx[!is.na(idx)]
  est <- sum(b[idx] * g)
  se <- sqrt(as.numeric(t(g) %*% V[idx, idx, drop = FALSE] %*% g))
  c(est = est, se = se)
}

results <- list(); slopes <- list()

for (wn in names(WINDOWS)) {
  dv <- WINDOWS[[wn]]
  cat(sprintf("\n===== Window: %s =====\n", wn))

  fL <- paste(dv, "~ reward_y * trial10 +", COV)
  mL <- fit_lmer(fL)
  cat(sprintf("  L (linear)  %s\n", ifelse(is.null(mL), "FAILED", "ok")))
  results[[length(results) + 1]] <- extract_terms(mL, "L_linear", wn)

  fQ <- paste(dv, "~ reward_y * trial10 + reward_y:trial10_sq + trial10_sq +", COV)
  mQ <- fit_lmer(fQ)
  cat(sprintf("  Q (quad)    %s\n", ifelse(is.null(mQ), "FAILED", "ok")))
  results[[length(results) + 1]] <- extract_terms(mQ, "Q_quad", wn)

  mL0 <- fit_lmer(paste(dv, "~ reward_y + trial10 +", COV))
  if (!is.null(mL) && !is.null(mL0)) {
    lrt <- anova(mL0, mL)
    cat(sprintf("  LRT linear interaction: chi2(%.0f)=%.2f, p=%.4f\n",
                lrt[2, "Df"], lrt[2, "Chisq"], lrt[2, "Pr(>Chisq)"]))
  }

  sds <- sd(df$trial10, na.rm = TRUE)
  tvals <- c(-1, 0, 1) * sds
  m_for_slope <- if (!is.null(mQ)) mQ else mL
  for (k in seq_along(tvals)) {
    wl <- winloss_at(m_for_slope, tvals[k])
    slopes[[length(slopes) + 1]] <- data.frame(
      window = wn, trial_sd = c(-1, 0, 1)[k], trial10 = tvals[k],
      winloss_est = wl[["est"]], winloss_se = wl[["se"]])
  }
}

res <- do.call(rbind, results)
write.csv(res, "output/tables/reward_trial_pupil_results.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/reward_trial_pupil_results.csv\n")

slopes_df <- do.call(rbind, slopes)
write.csv(slopes_df, "output/tables/reward_trial_pupil_slopes.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/reward_trial_pupil_slopes.csv\n")

cat("\n===== KEY RESULTS =====\n")
print(res[, c("window", "model", "term", "estimate", "se", "t", "p")],
      row.names = FALSE, digits = 4)
cat("\n===== SIMPLE SLOPES (Win-Loss pupil difference) =====\n")
print(slopes_df, row.names = FALSE, digits = 4)

# ===================================================================
# Figure 1: valence difference (Win-Loss) across trials (binned)
# ===================================================================
cat("\n===== Figure: valence difference across trials =====\n")
df$trial_bin <- cut(df$trial_in_block, breaks = seq(0, 60, by = 10), include.lowest = TRUE)
winloss_bin <- df %>%
  group_by(trial_bin) %>%
  summarise(win = mean(feedback_pupil_corrected[reward_y == "Win"], na.rm = TRUE),
            loss = mean(feedback_pupil_corrected[reward_y == "Loss"], na.rm = TRUE),
            diff = win - loss, .groups = "drop")

p_traj <- ggplot(winloss_bin, aes(x = trial_bin, y = diff)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_col(fill = "steelblue", alpha = 0.7, width = 0.7) +
  labs(x = "Trial in block (10-trial bins)", y = "Win − Loss pupil (a.u., corrected)",
       title = "Valence difference in post-feedback pupil across trials",
       subtitle = "Positive = win > loss; bars = binned group difference") +
  theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank())
ggsave("output/figures/reward_trial_pupil_trajectory.pdf", p_traj, width = 8, height = 5)
ggsave("output/figures/reward_trial_pupil_trajectory.png", p_traj, width = 8, height = 5, dpi = 150)
cat("-> output/figures/reward_trial_pupil_trajectory.pdf/png\n")

# ===================================================================
# Figure 2: forest plot of reward_y:trial10 interaction across windows
# ===================================================================
cat("\n===== Figure: forest plot =====\n")
ff <- res[res$term == "reward_yWin:trial10", ]
ff <- ff[complete.cases(ff[, c("estimate", "se")]), ]
ff$window_lab <- factor(ff$window, levels = names(WINDOWS))
ff$model_lab <- factor(ff$model, levels = c("L_linear", "Q_quad"))

p_forest <- ggplot(ff, aes(x = estimate, y = window_lab, color = model_lab)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_point(position = position_dodge(width = 0.5), size = 2.4) +
  geom_errorbarh(aes(xmin = ci_lower, xmax = ci_upper),
                 height = 0.2, position = position_dodge(width = 0.5)) +
  scale_color_manual(values = c("L_linear" = "steelblue", "Q_quad" = "firebrick"),
                     labels = c("Linear", "Quadratic"), name = "") +
  labs(x = "reward_yWin:trial10 interaction (β ± 95% CI)",
       y = "Feedback pupil window",
       title = "Does the Win−Loss pupil difference change with trial?",
       subtitle = "Interaction coefficient: per 10-trial increase") +
  theme_blink
ggsave("output/figures/reward_trial_pupil_forest.pdf", p_forest, width = 8, height = 5)
ggsave("output/figures/reward_trial_pupil_forest.png", p_forest, width = 8, height = 5, dpi = 150)
cat("-> output/figures/reward_trial_pupil_forest.pdf/png\n")

cat("\n=== 26_reward_trial_pupil.R done ===\n")
