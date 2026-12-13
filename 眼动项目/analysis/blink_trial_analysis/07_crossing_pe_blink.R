#
# 07_crossing_pe_blink.R — Blink frequency × belief reversal (crossing) + PE
#
# Question: Does blink frequency RISE during belief reversal (post vs pre
#           crossing), and does its relation to prediction error (PE) change
#           across the crossing?
#
# Blink frequency is expressed in units of "blinks per 30 seconds".
# Crossing = per-subject crossing_trial_median (first trial where L >= theta);
#   post_crossing = trial_in_block >= crossing_trial_median (0/1).
# PE = unsigned_pe_cwc (absolute prediction error, within-subject centered).
#
# Models (crossing-valid subjects only, crossing_trial_prob >= 0.5 -> 12 subj):
#   MAIN (trial-level, Poisson + offset):
#     blink_count ~ post_crossing + unsigned_pe_cwc + post_crossing:unsigned_pe_cwc
#                   + trial10 + trial10_sq + offset(log(duration_sec/30)) + (1|subject)
#   WINDOW (decision + feedback + fb subwindows, 30s-unit rate, LMM):
#     blink_rate_*_30s ~ post_crossing + unsigned_pe_cwc + post_crossing:unsigned_pe_cwc
#                        + trial10 [+ rt_sec_cwc] + (1|subject)
#
# Input : output/analysis_ready_fbround2.csv
# Output: output/tables/crossing_pe_blink_results.csv
#         output/figures/crossing_blink_trajectory.pdf/png
#         output/figures/crossing_blink_forest.pdf/png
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
if (!grepl("blink_trial_analysis", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/blink_trial_analysis"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))
dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

theme_blink <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"),
        legend.position = "bottom")

ctrl_std <- glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ---- Load & construct crossing split ----
df <- read.csv("output/analysis_ready_fbround2.csv", na.strings = c("NA", ""),
               stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
df <- subset(df, analysis_include == TRUE)

df$trial10 <- df$trial_cwc / 10
df$trial10_sq <- df$trial10^2
df$rt_sec_cwc <- df$rt_cwc / 1000

# Crossing split (pupil 10_crossing_alignment.R convention)
df$trial_rel_crossing <- df$trial_in_block - df$crossing_trial_median
df$post_crossing <- as.numeric(df$trial_rel_crossing >= 0)   # 0/1
df$crossing_valid <- !is.na(df$crossing_trial_prob) & df$crossing_trial_prob >= 0.5

d <- subset(df, crossing_valid == TRUE)
cat(sprintf("crossing-valid: %d trials, %d subjects (excluded S26 etc.)\n",
            nrow(d), length(unique(d$subject))))
cat(sprintf("pre/post crossing trials: pre=%d, post=%d\n",
            sum(d$post_crossing == 0), sum(d$post_crossing == 1)))

# 30-second-unit blink rates
df$blink_rate_30s <- df$blink_count / (df$duration_sec / 30)
df$blink_rate_decision_30s <- df$blink_rate_decision_per_min / 2
df$blink_rate_feedback_30s  <- df$blink_rate_feedback_per_min / 2
df$blink_rate_fb_early_30s  <- df$blink_rate_fb_early_per_min / 2
df$blink_rate_fb_mid_30s    <- df$blink_rate_fb_mid_per_min / 2
df$blink_rate_fb_late_30s   <- df$blink_rate_fb_late_per_min / 2
d <- subset(df, crossing_valid == TRUE)

# ---- Helpers ----
KEY_TERMS <- c("post_crossing", "unsigned_pe_cwc", "post_crossing:unsigned_pe_cwc")

extract_terms <- function(m, model, family) {
  co <- summary(m)$coefficients
  out <- lapply(KEY_TERMS, function(t) {
    idx <- which(rownames(co) == t)
    if (length(idx) == 0) idx <- grep(t, rownames(co), fixed = TRUE)
    if (length(idx) == 0) {
      return(data.frame(model = model, family = family, term = t,
                        estimate = NA_real_, se = NA_real_,
                        stat = NA_real_, p = NA_real_))
    }
    r <- co[idx[1], ]
    data.frame(model = model, family = family, term = t,
               estimate = r[["Estimate"]], se = r[["Std. Error"]],
               stat = if ("z value" %in% names(r)) r[["z value"]] else r[["t value"]],
               p = if ("Pr(>|z|)" %in% names(r)) r[["Pr(>|z|)"]] else r[["Pr(>|t|)"]])
  })
  out <- do.call(rbind, out)
  out$ci_lower <- out$estimate - 1.96 * out$se
  out$ci_upper <- out$estimate + 1.96 * out$se
  out
}

results <- list()

# ===================================================================
# MAIN: trial-level Poisson + offset (30s unit)
# ===================================================================
cat("\n===== MAIN: trial-level Poisson GLMM (30s-unit offset) =====\n")
main_fixed <- paste0("blink_count ~ 1 + post_crossing + unsigned_pe_cwc + ",
                     "post_crossing:unsigned_pe_cwc + trial10 + trial10_sq + ",
                     "offset(log(duration_sec/30))")
m_main <- glmer(as.formula(paste(main_fixed, "+ (1 | subject)")),
                family = poisson, data = d, control = ctrl_std)
g <- max(abs(m_main@optinfo$derivs$gradient))
cat(sprintf("  main_pois: conv=%d grad=%.4f AIC=%.1f\n",
            m_main@optinfo$conv$opt, g, AIC(m_main)))
results[[length(results) + 1]] <- extract_terms(m_main, "main_trial", "Poisson")

# NB robustness
m_main_nb <- suppressWarnings(tryCatch(
  glmer.nb(as.formula(paste(main_fixed, "+ (1 | subject)")), data = d, control = ctrl_std),
  error = function(e) NULL))
if (!is.null(m_main_nb)) {
  cat(sprintf("  main_nb: theta=%.1f\n", getME(m_main_nb, "glmer.nb.theta")))
  results[[length(results) + 1]] <- extract_terms(m_main_nb, "main_trial", "NB")
} else {
  cat("  main_nb: failed (theta -> Inf expected)\n")
}

# ===================================================================
# WINDOW: decision + feedback + fb subwindows (30s-unit rate, LMM)
# ===================================================================
cat("\n===== WINDOW: 30s-unit blink rate (LMM) =====\n")
win_specs <- list(
  decision = list(var = "blink_rate_decision_30s", extra = " + rt_sec_cwc"),
  feedback = list(var = "blink_rate_feedback_30s",  extra = ""),
  fb_early = list(var = "blink_rate_fb_early_30s",  extra = ""),
  fb_mid   = list(var = "blink_rate_fb_mid_30s",    extra = ""),
  fb_late  = list(var = "blink_rate_fb_late_30s",   extra = "")
)
for (wn in names(win_specs)) {
  spec <- win_specs[[wn]]
  f <- paste0(spec$var, " ~ 1 + post_crossing + unsigned_pe_cwc + ",
              "post_crossing:unsigned_pe_cwc + trial10", spec$extra, " + (1 | subject)")
  m <- tryCatch(lmer(as.formula(f), data = d, REML = FALSE, control = lmer_opt),
                error = function(e) NULL)
  if (is.null(m) || isSingular(m)) {
    f0 <- sub(" + (1 | subject)", " + (1 | subject)", f, fixed = TRUE)
    m <- tryCatch(lmer(as.formula(f), data = d, REML = FALSE, control = lmer_opt),
                  error = function(e) NULL)
  }
  cat(sprintf("  %-8s %s\n", wn, ifelse(is.null(m), "FAILED", "ok")))
  if (!is.null(m)) {
    results[[length(results) + 1]] <- extract_terms(m, wn, "LMM")
  }
}

res <- do.call(rbind, results)
write.csv(res, "output/tables/crossing_pe_blink_results.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/crossing_pe_blink_results.csv\n")

cat("\n===== KEY RESULTS =====\n")
print(res[, c("model", "term", "estimate", "se", "stat", "p")], row.names = FALSE, digits = 4)

# ===================================================================
# Figure 1: crossing-aligned blink-rate trajectory (30s unit)
# ===================================================================
cat("\n===== Figure: crossing-aligned trajectory =====\n")
d$rel_bin <- round(d$trial_rel_crossing / 3) * 3  # 3-trial bins
traj <- d %>%
  group_by(rel_bin) %>%
  summarise(m = mean(blink_rate_30s, na.rm = TRUE),
            se = sd(blink_rate_30s, na.rm = TRUE) / sqrt(n()),
            n = n(), .groups = "drop") %>%
  subset(n >= 5)

p_traj <- ggplot(traj, aes(x = rel_bin, y = m)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "firebrick", linewidth = 1) +
  geom_ribbon(aes(ymin = m - se, ymax = m + se), alpha = 0.2, fill = "steelblue") +
  geom_line(color = "steelblue", linewidth = 1.1) +
  geom_point(color = "steelblue", size = 2) +
  annotate("text", x = -6, y = max(traj$m + traj$se, na.rm = TRUE) * 0.95,
           label = "pre-crossing", hjust = 0, color = "grey30", size = 4) +
  annotate("text", x = 4, y = max(traj$m + traj$se, na.rm = TRUE) * 0.95,
           label = "post-crossing", hjust = 0, color = "grey30", size = 4) +
  labs(x = "Trial relative to crossing (0 = crossing trial)",
       y = "Blink rate (blinks / 30 s)",
       title = "Blink frequency around belief reversal (crossing)",
       subtitle = "Group M ± SE, 3-trial bins; vertical line = crossing") +
  theme_blink
ggsave("output/figures/crossing_blink_trajectory.pdf", p_traj, width = 8, height = 5)
ggsave("output/figures/crossing_blink_trajectory.png", p_traj, width = 8, height = 5, dpi = 150)
cat("-> output/figures/crossing_blink_trajectory.pdf/png\n")

# ===================================================================
# Figure 2: forest plot (post_crossing + interaction across models)
# ===================================================================
cat("\n===== Figure: forest plot =====\n")
ff <- res[res$term != "unsigned_pe_cwc", ]
ff$model_lab <- factor(ff$model, levels = unique(ff$model))
ff$term_lab <- ifelse(ff$term == "post_crossing", "post vs pre crossing",
                      ifelse(grepl(":", ff$term), "post × unsigned PE", ff$term))
ff$rr <- exp(ff$estimate)  # for Poisson interpret as RR; for LMM keep beta

p_forest <- ggplot(ff, aes(x = estimate, y = model_lab)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_point(aes(color = term_lab), size = 2.4, position = position_dodge(width = 0.6)) +
  geom_errorbarh(aes(xmin = ci_lower, xmax = ci_upper, color = term_lab),
                 height = 0.2, position = position_dodge(width = 0.6)) +
  scale_color_manual(values = c("post vs pre crossing" = "firebrick",
                                "post × unsigned PE" = "steelblue"),
                     name = "") +
  labs(x = "Effect estimate (95% CI); Poisson = log-RR, LMM = beta",
       y = "Model / window",
       title = "Crossing effects on blink frequency",
       subtitle = "main_trial = trial-level count (Poisson); others = 30s-unit rate (LMM)") +
  theme_blink
ggsave("output/figures/crossing_blink_forest.pdf", p_forest, width = 9, height = 5.5)
ggsave("output/figures/crossing_blink_forest.png", p_forest, width = 9, height = 5.5, dpi = 150)
cat("-> output/figures/crossing_blink_forest.pdf/png\n")

cat("\n=== 07_crossing_pe_blink.R done ===\n")
