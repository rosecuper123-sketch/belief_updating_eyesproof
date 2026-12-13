#
# 11_window_trend_blink.R — Blink-rate trial trend across three windows
#
# Question: Which cognitive stage (baseline / decision / feedback) drives the
#           trial-level rise in blink rate? Compare the within-trial trend of
#           blink rate across three windows.
#
# Windows (30s-unit blink rate = per_min / 2):
#   baseline : fixation cross 0-1000 ms
#   decision : stimulus onset -> response (dynamic RT)
#   feedback : feedback onset 0-2000 ms
#
# Models (LMM, (1|subject), REML=FALSE):
#   blink_rate_*_30s ~ 1 + trial10 + trial10_sq
#   (decision additionally + rt_cwc as sensitivity)
#
# Input : output/analysis_ready_fbround2.csv
# Output: output/tables/window_trend_blink_results.csv
#         output/figures/window_trend_blink_forest.pdf/png
#         output/figures/window_trend_blink_trajectory.pdf/png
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

lmer_opt <- lmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

# ---- Load ----
df <- read.csv("output/analysis_ready_fbround2.csv", na.strings = c("NA", ""),
               stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
df <- subset(df, analysis_include == TRUE)

df$trial10 <- df$trial_cwc / 10
df$trial10_sq <- df$trial10^2

df$blink_rate_baseline_30s <- df$blink_rate_baseline_per_min / 2
df$blink_rate_decision_30s <- df$blink_rate_decision_per_min / 2
df$blink_rate_feedback_30s <- df$blink_rate_feedback_per_min / 2

cat(sprintf("Sample: %d trials, %d subjects\n", nrow(df), length(unique(df$subject))))

# ---- Helpers ----
WINDOWS <- c(baseline = "blink_rate_baseline_30s",
             decision = "blink_rate_decision_30s",
             feedback = "blink_rate_feedback_30s")

fit_lmer <- function(f) {
  tryCatch(lmer(as.formula(paste(f, "+ (1 | subject)")), data = df,
                REML = FALSE, control = lmer_opt),
           error = function(e) NULL)
}

extract_terms <- function(m, model, window) {
  if (is.null(m)) return(NULL)
  co <- summary(m)$coefficients
  terms <- c("trial10", "trial10_sq")
  out <- lapply(terms, function(t) {
    idx <- which(rownames(co) == t)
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

results <- list()

for (wn in names(WINDOWS)) {
  dv <- WINDOWS[[wn]]
  cat(sprintf("\n===== Window: %s =====\n", wn))

  # Main: linear + quadratic
  f <- paste(dv, "~ trial10 + trial10_sq")
  m <- fit_lmer(f)
  cat(sprintf("  main (lin+quad) %s\n", ifelse(is.null(m), "FAILED", "ok")))
  results[[length(results) + 1]] <- extract_terms(m, "main", wn)

  # LRT: linear vs null (intercept only)
  m0 <- fit_lmer(paste(dv, "~ 1"))
  mlin <- fit_lmer(paste(dv, "~ trial10"))
  if (!is.null(mlin) && !is.null(m0)) {
    lrt <- anova(m0, mlin)
    cat(sprintf("  LRT linear: chi2(%.0f)=%.2f, p=%.4f\n",
                lrt[2, "Df"], lrt[2, "Chisq"], lrt[2, "Pr(>Chisq)"]))
  }

  # decision: rt sensitivity
  if (wn == "decision") {
    m_rt <- fit_lmer(paste(dv, "~ trial10 + trial10_sq + rt_cwc"))
    cat(sprintf("  +rt_cwc       %s\n", ifelse(is.null(m_rt), "FAILED", "ok")))
    results[[length(results) + 1]] <- extract_terms(m_rt, "decision_rt", wn)
  }
}

res <- do.call(rbind, results)
write.csv(res, "output/tables/window_trend_blink_results.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/window_trend_blink_results.csv\n")

cat("\n===== KEY RESULTS (trial10 = linear trend per 10 trials) =====\n")
lin <- res[res$term == "trial10", ]
print(lin[, c("window", "model", "estimate", "se", "t", "p")],
      row.names = FALSE, digits = 4)

# ===================================================================
# Figure 1: forest plot of linear trend (trial10) across windows
# ===================================================================
cat("\n===== Figure: forest plot =====\n")
ff <- lin[lin$model == "main", ]
ff$window_lab <- factor(ff$window, levels = names(WINDOWS))

p_forest <- ggplot(ff, aes(x = estimate, y = window_lab)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_point(size = 2.6, color = "steelblue") +
  geom_errorbarh(aes(xmin = ci_lower, xmax = ci_upper), height = 0.2, color = "steelblue") +
  labs(x = "Linear trend (blinks/30s per 10 trials, 95% CI)",
       y = "Window",
       title = "Which window drives the trial-level blink-rate rise?",
       subtitle = "baseline = fixation; decision = stimulus→response; feedback = post-feedback 0–2s") +
  theme_blink
ggsave("output/figures/window_trend_blink_forest.pdf", p_forest, width = 7.5, height = 3.5)
ggsave("output/figures/window_trend_blink_forest.png", p_forest, width = 7.5, height = 3.5, dpi = 150)
cat("-> output/figures/window_trend_blink_forest.pdf/png\n")

# ===================================================================
# Figure 2: binned blink rate across trials, three windows
# ===================================================================
cat("\n===== Figure: trajectory =====\n")
df$trial_bin <- cut(df$trial_in_block, breaks = seq(0, 60, by = 10), include.lowest = TRUE)
traj <- df %>%
  pivot_longer(cols = all_of(unname(WINDOWS)), names_to = "window", values_to = "rate") %>%
  group_by(trial_bin, window) %>%
  summarise(m = mean(rate, na.rm = TRUE),
            se = sd(rate, na.rm = TRUE) / sqrt(n()), .groups = "drop")
traj$window_lab <- factor(traj$window, levels = unname(WINDOWS),
                          labels = c("baseline", "decision", "feedback"))

p_traj <- ggplot(traj, aes(x = trial_bin, y = m, color = window_lab, group = window_lab)) +
  geom_point(position = position_dodge(width = 0.3), size = 2) +
  geom_line(position = position_dodge(width = 0.3), linewidth = 1) +
  geom_errorbar(aes(ymin = m - se, ymax = m + se), width = 0,
                position = position_dodge(width = 0.3)) +
  scale_color_manual(values = c("baseline" = "grey50", "decision" = "steelblue",
                                "feedback" = "firebrick"), name = "Window") +
  labs(x = "Trial in block (10-trial bins)", y = "Blink rate (blinks / 30s)",
       title = "Blink-rate trajectory across trials by window") +
  theme_blink
ggsave("output/figures/window_trend_blink_trajectory.pdf", p_traj, width = 8, height = 4.5)
ggsave("output/figures/window_trend_blink_trajectory.png", p_traj, width = 8, height = 4.5, dpi = 150)
cat("-> output/figures/window_trend_blink_trajectory.pdf/png\n")

cat("\n=== 11_window_trend_blink.R done ===\n")
