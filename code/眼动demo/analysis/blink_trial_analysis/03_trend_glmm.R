#
# 03_trend_glmm.R — Core trend analysis of blink frequency (count GLMM)
#
# Question: Does trial-level blink frequency show a stable within-block trend?
#
# DV = blink_count (trial-level true blink events), offset = log(duration_sec).
#
# Model-family decision (empirical, documented):
#   FB round 2 primary model shows NO overdispersion after exposure offset +
#   subject random effects (Pearson chi2/df ~= 0.9; NB theta -> very large,
#   NB == Poisson). Therefore Poisson GLMM is the primary model; the
#   negative-binomial version is fitted as a robustness check.
#   All-blocks models (which include short no-feedback trials) DO show
#   overdispersion (~1.9) -> both Poisson and NB reported there.
#
# Primary battery (FB round 2, n=13 subjects, ~760 trials), all (1|subject):
#   M0: blink_count ~ 1 + offset(log_duration)
#   M1: + trial10                       (trial_cwc/10, units of 10 trials)
#   M2: + trial10 + trial10_sq          # preferred
# Random-slope supplement: M2 with (1 + trial10 | subject) -> BLUPs + slope variance.
#
# Secondary (all 4 blocks, ~1900 rows):
#   All-blocks interaction: block_type(sum-coded) * trial10 + trial10_sq + global100
#   Block-level:            factor(block_index) + trial10 (block 1 reference)
#
# "Stable trend" verdict (FB round 2, M2):
#   trial10 significant, trial10_sq n.s.  -> stable (monotone) linear trend
#   both significant                      -> nonlinear trend (inverted-U/U)
#   trial10_sq significant, linear n.s.   -> pure quadratic (U / inverted-U)
#   neither significant                   -> no systematic trend
#
# Input:  output/analysis_ready_fbround2.csv, output/analysis_ready_allblocks.csv
# Output: output/tables/trend_glmm_results.csv, output/tables/trend_model_comparison.csv,
#         output/tables/trend_verdict.txt, output/figures/trend_*.pdf/.png
#

# ---- Setup (MUST be before library calls) ----
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(lme4)
library(ggplot2)
library(dplyr)
library(tidyr)

ROOT <- getwd()
if (!grepl("blink_trial_analysis", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/blink_trial_analysis"
  setwd(ROOT)
}
cat(sprintf("Working directory: %s\n", ROOT))

fb2 <- read.csv("output/analysis_ready_fbround2.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
ab  <- read.csv("output/analysis_ready_allblocks.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "blink_valid")) {
  if (col %in% names(fb2)) fb2[[col]] <- as.logical(fb2[[col]])
  if (col %in% names(ab))  ab[[col]]  <- as.logical(ab[[col]])
}

df <- subset(fb2, analysis_include == TRUE)
df$duration_sec <- df$trial_observed_duration_ms / 1000
df$trial10 <- df$trial_cwc / 10
df$trial10_sq <- df$trial10^2

ab_valid <- subset(ab, analysis_include == TRUE)
ab_valid$duration_sec <- ab_valid$duration_sec   # already present
ab_valid$trial10 <- ab_valid$trial_cwc / 10
ab_valid$trial10_sq <- ab_valid$trial10^2
ab_valid$global100 <- ab_valid$trial_global_cwc / 100
ab_valid$block_type <- factor(ab_valid$block_type, levels = c("no_feedback", "feedback"))
contrasts(ab_valid$block_type) <- c(-0.5, 0.5)   # no_feedback = -0.5, feedback = +0.5
ab_valid$block_index_f <- factor(ab_valid$block_index)

cat(sprintf("FB round 2: %d trials, %d subjects (analysis_include)\n",
            nrow(df), length(unique(df$subject))))
cat(sprintf("All blocks: %d trials, %d subjects\n",
            nrow(ab_valid), length(unique(ab_valid$subject))))

dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

theme_blink <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"),
        legend.position = "bottom")

# Standard control (default convergence checks) for (1|subject) models,
# which converge cleanly. A relaxed gradient tolerance is used only for the
# random-slope model whose max|grad|=0.011 sits just above lme4's 0.002
# default; its estimates are verified identical across bobyqa / Nelder-Mead /
# nlopt optimizers, so the borderline gradient is a false positive.
ctrl_std <- glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
ctrl_slope <- glmerControl(
  optimizer = "bobyqa", optCtrl = list(maxfun = 2e5),
  check.conv.grad = lme4::.makeCC(action = "warning", tol = 0.05, relTol = NULL)
)

# ---- Helpers ----
manual_overdisp <- function(m) {
  pr <- residuals(m, "pearson")
  sum(pr^2) / df.residual(m)
}
fit_p <- function(fixed, data, re = "(1 | subject)", ctrl = ctrl_std, label = "") {
  m <- tryCatch(
    glmer(as.formula(paste(fixed, re, sep = " + ")), family = poisson,
          data = data, control = ctrl),
    error = function(e) {
      cat(sprintf("    [Poisson %s error] %s\n", label, conditionMessage(e)))
      NULL
    }
  )
  if (!is.null(m)) {
    g <- max(abs(m@optinfo$derivs$gradient))
    cat(sprintf("    %-22s conv=%d sing=%s grad=%.4f AIC=%.1f overdisp=%.2f\n",
                label, m@optinfo$conv$opt, isSingular(m), g, AIC(m),
                manual_overdisp(m)))
  }
  m
}
fit_nb <- function(fixed, data, re = "(1 | subject)", ctrl = ctrl_std, label = "") {
  m <- tryCatch(
    glmer.nb(as.formula(paste(fixed, re, sep = " + ")), data = data, control = ctrl),
    error = function(e) {
      cat(sprintf("    [NB %s error] %s\n", label, conditionMessage(e)))
      NULL
    }
  )
  if (!is.null(m)) {
    g <- max(abs(m@optinfo$derivs$gradient))
    cat(sprintf("    %-22s conv=%d sing=%s grad=%.4f AIC=%.1f theta=%.1f\n",
                label, m@optinfo$conv$opt, isSingular(m), g, AIC(m),
                getME(m, "glmer.nb.theta")))
  }
  m
}
coef_table <- function(m, model_label, family) {
  s <- summary(m)
  co <- s$coefficients
  out <- data.frame(
    model = model_label, family = family, term = rownames(co),
    estimate = co[, "Estimate"], se = co[, "Std. Error"],
    z = co[, "z value"], p = co[, "Pr(>|z|)"], stringsAsFactors = FALSE
  )
  out$rr <- exp(out$estimate)
  out$rr_lower <- exp(out$estimate - 1.96 * out$se)
  out$rr_upper <- exp(out$estimate + 1.96 * out$se)
  rownames(out) <- NULL
  out
}
aic_row <- function(m, label, family) {
  data.frame(model = label, family = family,
             k = length(fixef(m)) + length(getME(m, "theta")),
             AIC = AIC(m), BIC = BIC(m),
             logLik = as.numeric(logLik(m)), stringsAsFactors = FALSE)
}
do_lrt <- function(m_small, m_large, label) {
  a <- anova(m_small, m_large)
  chisq_col <- if ("Chisq" %in% names(a)) "Chisq" else NA_character_
  df_col <- if ("Df" %in% names(a)) "Df"
            else if ("Chi Df" %in% names(a)) "Chi Df" else NA_character_
  p_col <- if ("Pr(>Chisq)" %in% names(a)) "Pr(>Chisq)" else NA_character_
  if (is.na(chisq_col) || is.na(p_col) || nrow(a) < 2) {
    cat(sprintf("    LRT %s: no test available\n", label))
    return(data.frame(label = label, chisq = NA_real_, df = NA_integer_, p = NA_real_))
  }
  cat(sprintf("    LRT %s: chi2(%.0f)=%.2f, p=%.4f\n",
              label, a[2, df_col], a[2, chisq_col], a[2, p_col]))
  data.frame(label = label, chisq = a[2, chisq_col],
             df = a[2, df_col], p = a[2, p_col])
}

# ===================================================================
# PRIMARY: feedback round 2 — Poisson battery (1|subject)
# ===================================================================
cat("\n============================================\n")
cat("PRIMARY: feedback round 2 (Poisson GLMM, (1|subject))\n")
cat("============================================\n")

p0 <- fit_p("blink_count ~ 1 + offset(log_duration)", df, label = "M0_pois")
p1 <- fit_p("blink_count ~ 1 + trial10 + offset(log_duration)", df, label = "M1_pois")
p2 <- fit_p("blink_count ~ 1 + trial10 + trial10_sq + offset(log_duration)", df, label = "M2_pois")

lrt_rows <- list()
lrt_rows[[1]] <- do_lrt(p0, p1, "M0 -> M1 (linear)")
lrt_rows[[2]] <- do_lrt(p1, p2, "M1 -> M2 (quad)")

# Observed zero-blink proportion (context for RE-mixture interpretation)
cat(sprintf("    Observed zero-blink trials: %.1f%%\n", 100 * mean(df$blink_count == 0)))

# ---- NB robustness (1|subject) ----
cat("\n  NB robustness (glmer.nb, (1|subject)):\n")
n0 <- fit_nb("blink_count ~ 1 + offset(log_duration)", df, label = "M0_nb")
n1 <- fit_nb("blink_count ~ 1 + trial10 + offset(log_duration)", df, label = "M1_nb")
n2 <- fit_nb("blink_count ~ 1 + trial10 + trial10_sq + offset(log_duration)", df, label = "M2_nb")
if (!is.null(n0) && !is.null(n1)) lrt_rows[[3]] <- do_lrt(n0, n1, "NB M0 -> M1 (linear)")
if (!is.null(n1) && !is.null(n2)) lrt_rows[[4]] <- do_lrt(n1, n2, "NB M1 -> M2 (quad)")

# ---- Random-slope supplement (BLUPs + slope variance) ----
cat("\n  Random-slope supplement (1+trial10|subject):\n")
p2_slope <- fit_p("blink_count ~ 1 + trial10 + trial10_sq + offset(log_duration)",
                  df, re = "(1 + trial10 | subject)", ctrl = ctrl_slope, label = "M2_pois_slope")
if (!is.null(p2_slope)) {
  vc <- as.data.frame(VarCorr(p2_slope))
  cat(sprintf("    RE SD: intercept=%.3f, trial10 slope=%.3f\n",
              vc$sdcor[1], vc$sdcor[2]))
}

# ---- Results table ----
res <- rbind(
  coef_table(p2, "M2_pois", "Poisson"),
  coef_table(n2, "M2_nb", "NB"),
  coef_table(p2_slope, "M2_pois_slope", "Poisson")
)
write.csv(res, "output/tables/trend_glmm_results.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/trend_glmm_results.csv\n")

comp <- rbind(
  aic_row(p0, "M0_pois", "Poisson"),
  aic_row(p1, "M1_pois", "Poisson"),
  aic_row(p2, "M2_pois", "Poisson"),
  aic_row(n0, "M0_nb", "NB"),
  aic_row(n1, "M1_nb", "NB"),
  aic_row(n2, "M2_nb", "NB")
)
comp <- merge(comp, do.call(rbind, lrt_rows), by.x = "model",
              by.y = "label", all.x = TRUE, sort = FALSE)
write.csv(comp, "output/tables/trend_model_comparison.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/trend_model_comparison.csv\n")

cat("\n===== FB2 PRIMARY FIXED EFFECTS (M2_pois, rate ratios) =====\n")
print(subset(res, model == "M2_pois")[, c("term", "estimate", "se", "z", "p", "rr", "rr_lower", "rr_upper")],
      row.names = FALSE, digits = 4)

# ---- Stability verdict ----
c2 <- subset(res, model == "M2_pois")
b <- function(t) { x <- subset(c2, term == t); if (nrow(x) == 0) NA else x$estimate }
pp <- function(t) { x <- subset(c2, term == t); if (nrow(x) == 0) NA else x$p }
be_lin <- b("trial10"); bp_lin <- pp("trial10")
be_quad <- b("trial10_sq"); bp_quad <- pp("trial10_sq")

verdict <- if (is.na(bp_lin) || is.na(bp_quad)) {
  "Could not estimate trend coefficients"
} else if (bp_lin < 0.05 && bp_quad < 0.05) {
  sprintf(paste0("SIGNIFICANT NONLINEAR (inverted-U) TREND: linear RR=%.3f per 10 trials ",
                 "(p=%.4f) and quadratic (p=%.4f) both significant; rate rises ~%.0f%% from ",
                 "trial 1 to 60 then flattens/declines near trial ~%.0f"),
          exp(be_lin), bp_lin, bp_quad,
          100 * (exp(be_lin * 2.95 + be_quad * 2.95^2) - 1), 30.5 - be_lin / (2 * be_quad) * 10)
} else if (bp_lin < 0.05) {
  sprintf("STABLE LINEAR TREND: RR=%.3f per 10 trials, p=%.4f (per-trial change %.2f%%); quadratic n.s. (p=%.4f)",
          exp(be_lin), bp_lin, 100 * (exp(be_lin / 10) - 1), bp_quad)
} else if (bp_quad < 0.05) {
  sprintf("NONLINEAR (U/inverted-U) WITHOUT LINEAR COMPONENT: quadratic p=%.4f, linear n.s. (p=%.4f)",
          bp_quad, bp_lin)
} else {
  sprintf("NO SYSTEMATIC TREND: linear p=%.4f, quadratic p=%.4f", bp_lin, bp_quad)
}
cat(sprintf("\n*** Verdict (fb round 2): %s ***\n", verdict))
writeLines(verdict, "output/tables/trend_verdict.txt")

# ---- Figure: FB2 fitted trajectory + empirical ----
grp_fb2 <- df %>%
  group_by(trial_in_block) %>%
  summarise(m = mean(blink_rate_trial_per_min, na.rm = TRUE),
            se = sd(blink_rate_trial_per_min, na.rm = TRUE) / sqrt(n()),
            .groups = "drop")

grid <- data.frame(trial_in_block = seq(1, 60, by = 1))
grid$trial_cwc <- grid$trial_in_block - mean(df$trial_in_block)
grid$trial10 <- grid$trial_cwc / 10
grid$trial10_sq <- grid$trial10^2

b <- fixef(p2); V <- vcov(p2)
Z <- as.matrix(cbind("(Intercept)" = 1, trial10 = grid$trial10, trial10_sq = grid$trial10_sq))
eta <- as.numeric(Z %*% b)
se_eta <- sqrt(diag(Z %*% V %*% t(Z)))
mean_dur <- mean(df$duration_sec)
grid$rate <- exp(eta) / mean_dur * 60
grid$rate_lower <- exp(eta - 1.96 * se_eta) / mean_dur * 60
grid$rate_upper <- exp(eta + 1.96 * se_eta) / mean_dur * 60

p_fb2 <- ggplot(grp_fb2, aes(x = trial_in_block, y = m)) +
  geom_ribbon(data = grid, aes(x = trial_in_block, ymin = rate_lower, ymax = rate_upper),
              alpha = 0.2, fill = "steelblue", inherit.aes = FALSE) +
  geom_line(data = grid, aes(x = trial_in_block, y = rate),
            color = "steelblue", linewidth = 1.1, inherit.aes = FALSE) +
  geom_point(color = "grey30", size = 1.4) +
  geom_errorbar(aes(ymin = m - se, ymax = m + se), width = 0, color = "grey30", alpha = 0.5) +
  labs(x = "Trial in block (feedback round 2)", y = "Blink rate (/min)",
       title = "Blink frequency trend — feedback round 2",
       subtitle = "Points: group M±SE; line: Poisson GLMM fit (M2, offset=log duration); shading: 95% CI") +
  theme_blink
ggsave("output/figures/trend_fb2_trajectory.pdf", p_fb2, width = 8, height = 5)
ggsave("output/figures/trend_fb2_trajectory.png", p_fb2, width = 8, height = 5, dpi = 150)
cat("-> output/figures/trend_fb2_trajectory.pdf/png\n")

# ---- BLUP random slopes (fb2, from slope model) ----
if (!is.null(p2_slope)) {
  ranef_df <- as.data.frame(ranef(p2_slope)$subject)
  ranef_df$subject <- rownames(ranef_df)
  if ("trial10" %in% names(ranef_df)) {
    p_blup <- ggplot(ranef_df, aes(x = reorder(subject, trial10), y = trial10)) +
      geom_point(color = "steelblue", size = 2.5) +
      geom_hline(yintercept = 0, linetype = "dashed") +
      coord_flip() +
      labs(x = "Subject", y = "Random slope BLUP (trial10)",
           title = "Per-subject trial trends (fb round 2, Poisson M2)") +
      theme_blink
    ggsave("output/figures/trend_blup_slope_fb2.pdf", p_blup, width = 7, height = 5)
    ggsave("output/figures/trend_blup_slope_fb2.png", p_blup, width = 7, height = 5, dpi = 150)
    cat("-> output/figures/trend_blup_slope_fb2.pdf/png\n")
  }
}

# ===================================================================
# SECONDARY: all-blocks models
# ===================================================================
cat("\n============================================\n")
cat("SECONDARY: all 4 blocks\n")
cat("============================================\n")

cat("  All-blocks interaction model:\n")
m_ab_p <- fit_p("blink_count ~ 1 + block_type * trial10 + trial10_sq + global100 + offset(log_duration)",
                ab_valid, re = "(1 + trial10 | subject)", ctrl = ctrl_slope, label = "allblocks_pois")
m_ab_nb <- fit_nb("blink_count ~ 1 + block_type * trial10 + trial10_sq + global100 + offset(log_duration)",
                  ab_valid, label = "allblocks_nb")

cat("  Block-level model (block 1 reference):\n")
m_blk_p <- fit_p("blink_count ~ 1 + block_index_f + trial10 + offset(log_duration)",
                 ab_valid, label = "blocklevel_pois")
m_blk_nb <- fit_nb("blink_count ~ 1 + block_index_f + trial10 + offset(log_duration)",
                   ab_valid, label = "blocklevel_nb")

res_ab <- rbind(
  coef_table(m_ab_p, "allblocks_interaction", "Poisson"),
  coef_table(m_blk_p, "block_level", "Poisson"),
  coef_table(m_ab_nb, "allblocks_interaction", "NB"),
  coef_table(m_blk_nb, "block_level", "NB")
)
write.csv(res_ab, "output/tables/trend_secondary_results.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/trend_secondary_results.csv\n")

cat("\n===== ALL-BLOCKS INTERACTION (Poisson) =====\n")
print(subset(res_ab, model == "allblocks_interaction" & family == "Poisson")[, c("term", "estimate", "se", "z", "p", "rr")],
      row.names = FALSE, digits = 4)
cat("\n===== BLOCK-LEVEL (Poisson, vs block 1) =====\n")
print(subset(res_ab, model == "block_level" & family == "Poisson")[, c("term", "estimate", "se", "z", "p", "rr")],
      row.names = FALSE, digits = 4)

# ---- Figure: all-blocks empirical + block-level fitted rates ----
grp_ab <- ab_valid %>%
  group_by(block_index, trial_in_block) %>%
  summarise(m = mean(blink_rate_per_min, na.rm = TRUE),
            se = sd(blink_rate_per_min, na.rm = TRUE) / sqrt(n()),
            .groups = "drop")

blk_grid <- expand.grid(block_index_f = factor(1:4), trial10 = 0,
                        log_duration = mean(ab_valid$log_duration),
                        stringsAsFactors = FALSE)
bb <- fixef(m_blk_p); Vb <- vcov(m_blk_p)
Zb <- model.matrix(~ 1 + block_index_f + trial10, data = blk_grid)
eta_b <- as.numeric(Zb %*% bb)
se_b <- sqrt(diag(Zb %*% Vb %*% t(Zb)))
mean_dur_ab <- mean(ab_valid$duration_sec)
blk_grid$rate <- exp(eta_b) / mean_dur_ab * 60
blk_grid$lower <- exp(eta_b - 1.96 * se_b) / mean_dur_ab * 60
blk_grid$upper <- exp(eta_b + 1.96 * se_b) / mean_dur_ab * 60
blk_grid$block_index <- as.integer(as.character(blk_grid$block_index_f))

p_ab <- ggplot(grp_ab, aes(x = trial_in_block, y = m)) +
  geom_point(color = "grey50", size = 1.2, alpha = 0.6) +
  geom_errorbar(aes(ymin = m - se, ymax = m + se), width = 0, color = "grey50", alpha = 0.4) +
  geom_point(data = blk_grid, aes(x = 0, y = rate), color = "steelblue", size = 3, inherit.aes = FALSE) +
  geom_errorbar(data = blk_grid, aes(x = 0, ymin = lower, ymax = upper),
                width = 0.5, color = "steelblue", inherit.aes = FALSE) +
  facet_wrap(~ block_index, ncol = 4, scales = "free_x",
             labeller = label_bquote(Block ~ .(block_index))) +
  labs(x = "Trial in block", y = "Blink rate (/min)",
       title = "Blink rate by block — group M±SE & block-level Poisson model (blue, at block center)") +
  theme_blink
ggsave("output/figures/trend_allblocks_by_block.pdf", p_ab, width = 12, height = 4)
ggsave("output/figures/trend_allblocks_by_block.png", p_ab, width = 12, height = 4, dpi = 150)
cat("-> output/figures/trend_allblocks_by_block.pdf/png\n")

# ---- Forest plot (fb2 primary + block-level) ----
forest_df <- subset(res, model == "M2_pois" & term %in% c("trial10", "trial10_sq"))
forest_df <- rbind(forest_df, subset(res_ab, model == "block_level" & family == "Poisson"))
forest_df$label <- ifelse(forest_df$model == "M2_pois" & forest_df$term == "trial10",
                          "Trial (linear, fb2; per 10 trials)",
                     ifelse(forest_df$model == "M2_pois" & forest_df$term == "trial10_sq",
                          "Trial (quadratic, fb2; per 10 trials)",
                     ifelse(forest_df$term == "trial10", "Trial (linear, all blocks; per 10 trials)",
                     ifelse(forest_df$term == "block_index_f2", "Block 2 vs 1",
                     ifelse(forest_df$term == "block_index_f3", "Block 3 vs 1",
                     ifelse(forest_df$term == "block_index_f4", "Block 4 vs 1",
                            forest_df$term))))))
forest_df$label <- factor(forest_df$label, levels = rev(unique(forest_df$label)))

p_forest <- ggplot(forest_df, aes(x = rr, y = label)) +
  geom_vline(xintercept = 1, linetype = "dashed", color = "grey50") +
  geom_point(size = 2.5, color = "steelblue") +
  geom_errorbarh(aes(xmin = rr_lower, xmax = rr_upper), height = 0.2, color = "steelblue") +
  labs(x = "Rate ratio (RR, 95% CI)", y = "",
       title = "Blink-frequency fixed effects (Poisson GLMM)",
       subtitle = "RR = exp(β): multiplicative change in blink rate per unit predictor") +
  theme_blink
ggsave("output/figures/trend_forest.pdf", p_forest, width = 8, height = 5)
ggsave("output/figures/trend_forest.png", p_forest, width = 8, height = 5, dpi = 150)
cat("-> output/figures/trend_forest.pdf/png\n")

cat(sprintf("\n=== Verdict: %s ===\n", verdict))
cat("\n=== 03_trend_glmm.R done ===\n")
