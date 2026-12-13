#
# 08_lr_valence_blink.R — Blink frequency × positive/negative LR × feedback valence
#
# Question: Does the positive learning rate (lr_pos) modulate post-WIN blink
#           response, and the negative learning rate (lr_neg) modulate post-LOSS
#           blink response? (i.e. does asymmetric learning have a blink correlate)
#
# Blink frequency in units of "blinks per 30 seconds", within the post-feedback
# window (feedback 0-2s and its early/mid/late subwindows).
# reward_y -> factor Loss(0) / Win(1). lr_pos/lr_neg = within-subject centered.
#
# Models (LMM, (1|subject), REML=FALSE):
#   A: rate ~ reward_y * lr_pos_time_cwc + trial10 + rt_sec_cwc + unsigned_pe_cwc
#   B: rate ~ reward_y * lr_neg_time_cwc + trial10 + rt_sec_cwc + unsigned_pe_cwc
#   C: rate ~ reward_y * (lr_pos_time_cwc + lr_neg_time_cwc) + ...   (full, VIF-gated)
#
# Key terms: reward_yWin (win vs loss main effect),
#            reward_yWin:lr_pos_time_cwc (lr_pos modulates win response),
#            reward_yWin:lr_neg_time_cwc (lr_neg modulates loss response).
#
# Input : output/analysis_ready_fbround2.csv
# Output: output/tables/lr_valence_blink_results.csv
#         output/figures/lr_valence_blink_forest.pdf/png
#         output/figures/lr_valence_blink_winloss.pdf/png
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

# ---- Load & construct ----
df <- read.csv("output/analysis_ready_fbround2.csv", na.strings = c("NA", ""),
               stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
df <- subset(df, analysis_include == TRUE)

df$trial10 <- df$trial_cwc / 10
df$trial10_sq <- df$trial10^2
df$rt_sec_cwc <- df$rt_cwc / 1000
df$reward_y <- factor(df$reward_y, levels = c(0, 1), labels = c("Loss", "Win"))

# 30s-unit blink rates (feedback window + subwindows)
df$blink_rate_feedback_30s <- df$blink_rate_feedback_per_min / 2
df$blink_rate_fb_early_30s  <- df$blink_rate_fb_early_per_min / 2
df$blink_rate_fb_mid_30s    <- df$blink_rate_fb_mid_per_min / 2
df$blink_rate_fb_late_30s   <- df$blink_rate_fb_late_per_min / 2

cat(sprintf("Sample: %d trials, %d subjects\n", nrow(df), length(unique(df$subject))))
cat(sprintf("Win/Loss: %s\n", paste(table(df$reward_y), collapse = " / ")))

# ---- Helpers ----
WINDOWS <- c(feedback = "blink_rate_feedback_30s",
             fb_early = "blink_rate_fb_early_30s",
             fb_mid   = "blink_rate_fb_mid_30s",
             fb_late  = "blink_rate_fb_late_30s")
COV <- "trial10 + rt_sec_cwc + unsigned_pe_cwc"

fit_lmer <- function(f) {
  tryCatch(lmer(as.formula(paste(f, "+ (1 | subject)")), data = df,
                REML = FALSE, control = lmer_opt),
           error = function(e) NULL)
}

extract_terms <- function(m, model, window) {
  if (is.null(m)) return(NULL)
  co <- summary(m)$coefficients
  terms <- c("reward_yWin", "lr_pos_time_cwc", "lr_neg_time_cwc",
             "reward_yWin:lr_pos_time_cwc", "reward_yWin:lr_neg_time_cwc")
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

results <- list()

for (wn in names(WINDOWS)) {
  dv <- WINDOWS[[wn]]
  cat(sprintf("\n===== Window: %s (%s) =====\n", wn, dv))

  # Model A: lr_pos * reward
  fA <- paste(dv, "~ reward_y * lr_pos_time_cwc +", COV)
  mA <- fit_lmer(fA)
  cat(sprintf("  A (lr_pos)  %s\n", ifelse(is.null(mA), "FAILED", "ok")))
  results[[length(results) + 1]] <- extract_terms(mA, "A_lrpos", wn)

  # Model B: lr_neg * reward
  fB <- paste(dv, "~ reward_y * lr_neg_time_cwc +", COV)
  mB <- fit_lmer(fB)
  cat(sprintf("  B (lr_neg)  %s\n", ifelse(is.null(mB), "FAILED", "ok")))
  results[[length(results) + 1]] <- extract_terms(mB, "B_lrneg", wn)

  # Model C: lr_pos + lr_neg (full), VIF-gated
  fC <- paste(dv, "~ reward_y * (lr_pos_time_cwc + lr_neg_time_cwc) +", COV)
  mC <- fit_lmer(fC)
  if (!is.null(mC) && !isSingular(mC)) {
    cat("  C (full)    ok\n")
  } else {
    cat("  C (full)    singular/collinear -> skipped\n")
    mC <- NULL
  }
  results[[length(results) + 1]] <- extract_terms(mC, "C_full", wn)

  # LRT: A vs no-interaction (reward + lr_pos only)
  mA0 <- fit_lmer(paste(dv, "~ reward_y + lr_pos_time_cwc +", COV))
  if (!is.null(mA) && !is.null(mA0)) {
    lrt <- anova(mA0, mA)
    cat(sprintf("  LRT A interaction: chi2(%.0f)=%.2f, p=%.4f\n",
                lrt[2, "Df"], lrt[2, "Chisq"], lrt[2, "Pr(>Chisq)"]))
  }
  mB0 <- fit_lmer(paste(dv, "~ reward_y + lr_neg_time_cwc +", COV))
  if (!is.null(mB) && !is.null(mB0)) {
    lrt <- anova(mB0, mB)
    cat(sprintf("  LRT B interaction: chi2(%.0f)=%.2f, p=%.4f\n",
                lrt[2, "Df"], lrt[2, "Chisq"], lrt[2, "Pr(>Chisq)"]))
  }
}

res <- do.call(rbind, results)
write.csv(res, "output/tables/lr_valence_blink_results.csv",
          row.names = FALSE, fileEncoding = "UTF-8")
cat("\n-> output/tables/lr_valence_blink_results.csv\n")

# ---- Summary print (key terms) ----
cat("\n===== KEY RESULTS (reward_yWin main + interactions) =====\n")
key <- res[res$term %in% c("reward_yWin", "reward_yWin:lr_pos_time_cwc",
                           "reward_yWin:lr_neg_time_cwc"), ]
print(key[, c("window", "model", "term", "estimate", "se", "t", "p")],
      row.names = FALSE, digits = 4)

# ===================================================================
# Figure 1: forest plot of interaction + win-main effects
# ===================================================================
cat("\n===== Figure: forest plot =====\n")
ff <- res[res$term %in% c("reward_yWin", "reward_yWin:lr_pos_time_cwc",
                          "reward_yWin:lr_neg_time_cwc"), ]
ff <- ff[complete.cases(ff[, c("estimate", "se")]), ]
ff$window_lab <- factor(ff$window, levels = names(WINDOWS))
ff$term_lab <- factor(ff$term,
  levels = c("reward_yWin:lr_neg_time_cwc", "reward_yWin:lr_pos_time_cwc", "reward_yWin"),
  labels = c("Win × lr_neg", "Win × lr_pos", "Win vs Loss main"))

p_forest <- ggplot(ff, aes(x = estimate, y = window_lab, color = term_lab)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_point(position = position_dodge(width = 0.6), size = 2.4) +
  geom_errorbarh(aes(xmin = ci_lower, xmax = ci_upper),
                 height = 0.2, position = position_dodge(width = 0.6)) +
  scale_color_manual(values = c("Win vs Loss main" = "grey40",
                                "Win × lr_pos" = "steelblue",
                                "Win × lr_neg" = "firebrick"),
                     name = "") +
  facet_wrap(~ model, ncol = 1) +
  labs(x = "Fixed effect estimate (95% CI), 30s-unit blink rate",
       y = "Feedback window",
       title = "Post-feedback blink rate: LR × valence effects",
       subtitle = "A = lr_pos; B = lr_neg; C = full model") +
  theme_blink
ggsave("output/figures/lr_valence_blink_forest.pdf", p_forest, width = 8, height = 8)
ggsave("output/figures/lr_valence_blink_forest.png", p_forest, width = 8, height = 8, dpi = 150)
cat("-> output/figures/lr_valence_blink_forest.pdf/png\n")

# ===================================================================
# Figure 2: win/loss blink rate vs lr_pos/lr_neg (feedback window, binned)
# ===================================================================
cat("\n===== Figure: win/loss by LR bins =====\n")
df$lr_pos_bin <- cut(df$lr_pos_time_cwc, breaks = quantile(df$lr_pos_time_cwc, probs = seq(0, 1, 0.25), na.rm = TRUE),
                     include.lowest = TRUE)
df$lr_neg_bin <- cut(df$lr_neg_time_cwc, breaks = quantile(df$lr_neg_time_cwc, probs = seq(0, 1, 0.25), na.rm = TRUE),
                     include.lowest = TRUE)

agg_pos <- df %>%
  group_by(reward_y, lr_pos_bin) %>%
  summarise(m = mean(blink_rate_feedback_30s, na.rm = TRUE),
            se = sd(blink_rate_feedback_30s, na.rm = TRUE) / sqrt(n()), .groups = "drop")
p_pos <- ggplot(agg_pos, aes(x = lr_pos_bin, y = m, color = reward_y, group = reward_y)) +
  geom_point(position = position_dodge(width = 0.4), size = 2) +
  geom_errorbar(aes(ymin = m - se, ymax = m + se), width = 0,
                position = position_dodge(width = 0.4)) +
  geom_line(position = position_dodge(width = 0.4)) +
  scale_color_manual(values = c("Loss" = "firebrick", "Win" = "steelblue")) +
  labs(x = "lr_pos_time (quartile bins, CWC)", y = "Feedback blink rate (blinks / 30s)",
       title = "Post-feedback blink rate by lr_pos and valence") +
  theme_blink

agg_neg <- df %>%
  group_by(reward_y, lr_neg_bin) %>%
  summarise(m = mean(blink_rate_feedback_30s, na.rm = TRUE),
            se = sd(blink_rate_feedback_30s, na.rm = TRUE) / sqrt(n()), .groups = "drop")
p_neg <- ggplot(agg_neg, aes(x = lr_neg_bin, y = m, color = reward_y, group = reward_y)) +
  geom_point(position = position_dodge(width = 0.4), size = 2) +
  geom_errorbar(aes(ymin = m - se, ymax = m + se), width = 0,
                position = position_dodge(width = 0.4)) +
  geom_line(position = position_dodge(width = 0.4)) +
  scale_color_manual(values = c("Loss" = "firebrick", "Win" = "steelblue")) +
  labs(x = "lr_neg_time (quartile bins, CWC)", y = "Feedback blink rate (blinks / 30s)",
       title = "Post-feedback blink rate by lr_neg and valence") +
  theme_blink

p_wl <- gridExtra::grid.arrange(p_pos, p_neg, ncol = 2)
ggsave("output/figures/lr_valence_blink_winloss.pdf", p_wl, width = 12, height = 5)
ggsave("output/figures/lr_valence_blink_winloss.png", p_wl, width = 12, height = 5, dpi = 150)
cat("-> output/figures/lr_valence_blink_winloss.pdf/png\n")

cat("\n=== 08_lr_valence_blink.R done ===\n")
