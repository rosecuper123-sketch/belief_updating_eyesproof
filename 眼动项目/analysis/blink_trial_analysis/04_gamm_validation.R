#
# 04_gamm_validation.R — GAMM validation of the parametric trend assumption
#
# Does the within-block blink-rate trend require more than linear + quadratic?
# Two mgcv::gam fits, both REML, Poisson, same random structure
# (random intercept s(subject, bs="re") + random linear slope
#  s(trial_in_block, subject, bs="re")):
#   Parametric: blink_count ~ trial10 + trial10_sq + ...
#   Smooth:     blink_count ~ s(trial_in_block, k=8) + ...
# Verdict: EDF(s(trial_in_block)) ~ 1-2 and AIC prefers parametric
#          -> linear+quadratic is adequate (the 03 model)
#          EDF >> 2 and AIC prefers smooth -> genuine extra nonlinearity
#
# Family: FB round 2 has no overdispersion (03) -> Poisson primary; nb(theta=NULL)
#         robustness. All-blocks IS overdispersed -> nb(theta=NULL).
# Note: bam(discrete=TRUE) does not support nb(); use gam() throughout.
#
# Input:  output/analysis_ready_fbround2.csv, output/analysis_ready_allblocks.csv
# Output: output/tables/gamm_results.csv, output/figures/gamm_*.pdf/.png
#

# ---- Setup (MUST be before library calls) ----
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

library(mgcv)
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
df$subject <- factor(df$subject)

ab_valid <- subset(ab, analysis_include == TRUE)
ab_valid$trial10 <- ab_valid$trial_cwc / 10
ab_valid$block_type <- factor(ab_valid$block_type, levels = c("no_feedback", "feedback"))
ab_valid$subject <- factor(ab_valid$subject)

cat(sprintf("FB round 2: %d rows | All blocks: %d rows\n", nrow(df), nrow(ab_valid)))

dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)
dir.create("output/tables", showWarnings = FALSE, recursive = TRUE)

# Robust extraction of a smooth's EDF/test (column is Chi.sq for non-gaussian)
smooth_stats <- function(m, term) {
  st <- summary(m)$s.table
  if (!term %in% rownames(st)) return(c(edf = NA, ref_df = NA, stat = NA, p = NA))
  row <- st[term, ]
  stat_col <- intersect(c("F", "Chi.sq"), names(row))[1]
  if (is.na(stat_col)) return(c(edf = unname(row["edf"]), ref_df = unname(row["Ref.df"]),
                                stat = NA, p = unname(row["p-value"])))
  c(edf = unname(row["edf"]), ref_df = unname(row["Ref.df"]),
    stat = unname(row[stat_col]), p = unname(row["p-value"]))
}

# ===================================================================
# FB ROUND 2: smooth vs parametric (Poisson)
# ===================================================================
cat("\n============================================\n")
cat("FB ROUND 2 — GAMM smooth vs parametric (Poisson)\n")
cat("============================================\n")

re_struct <- "s(subject, bs = \"re\") + s(trial_in_block, subject, bs = \"re\")"
m_param_p <- gam(as.formula(paste(
  "blink_count ~ trial10 + trial10_sq +", re_struct, "+ offset(log_duration)")),
  family = poisson, data = df, method = "REML")
m_smooth_p <- gam(as.formula(paste(
  "blink_count ~ s(trial_in_block, k = 8) +", re_struct, "+ offset(log_duration)")),
  family = poisson, data = df, method = "REML")

cat(sprintf("  Parametric (Poisson): AIC=%.1f  BIC=%.1f  dev.expl=%.1f%%\n",
            AIC(m_param_p), BIC(m_param_p), summary(m_param_p)$dev.expl * 100))
cat(sprintf("  Smooth    (Poisson): AIC=%.1f  BIC=%.1f  dev.expl=%.1f%%\n",
            AIC(m_smooth_p), BIC(m_smooth_p), summary(m_smooth_p)$dev.expl * 100))
dAIC <- AIC(m_smooth_p) - AIC(m_param_p)
cat(sprintf("  dAIC (smooth - param) = %.2f  -> %s\n", dAIC,
            ifelse(dAIC < -2, "prefers smooth",
            ifelse(dAIC > 2, "prefers parametric", "essentially ties"))))

sp <- smooth_stats(m_smooth_p, "s(trial_in_block)")
cat(sprintf("  EDF of s(trial_in_block) = %.2f (Ref.df %.2f, Chi.sq=%.2f, p=%.4f)\n",
            sp["edf"], sp["ref_df"], sp["stat"], sp["p"]))
cat(sprintf("  EDF ~ 1-2 -> ~linear/quadratic; EDF >> 2 -> extra nonlinearity\n"))

# NB robustness
cat("\n  NB robustness (nb(theta=NULL)):\n")
m_smooth_nb <- tryCatch(
  gam(as.formula(paste(
    "blink_count ~ s(trial_in_block, k = 8) +", re_struct, "+ offset(log_duration)")),
    family = nb(theta = NULL), data = df, method = "REML"),
  error = function(e) { cat(sprintf("    [NB GAMM error] %s\n", conditionMessage(e))); NULL }
)
if (!is.null(m_smooth_nb)) {
  sp_nb <- smooth_stats(m_smooth_nb, "s(trial_in_block)")
  cat(sprintf("  NB GAMM: AIC=%.1f, theta=%.2f, EDF(s(trial))=%.2f\n",
              AIC(m_smooth_nb), m_smooth_nb$family$getTheta(TRUE), sp_nb["edf"]))
}

# ---- gam.check diagnostics ----
pdf("output/figures/gamm_diag_fb2.pdf", width = 10, height = 8)
par(mfrow = c(2, 2))
gam.check(m_smooth_p, old.style = FALSE)
dev.off()
cat("-> output/figures/gamm_diag_fb2.pdf\n")

# ---- Figure: group smooth + empirical ----
grp_fb2 <- df %>%
  group_by(trial_in_block) %>%
  summarise(m = mean(blink_rate_trial_per_min, na.rm = TRUE),
            se = sd(blink_rate_trial_per_min, na.rm = TRUE) / sqrt(n()),
            .groups = "drop")

pdf("output/figures/gamm_smooth_fb2.pdf", width = 8, height = 5)
plot(m_smooth_p, select = 1, shade = TRUE,
     shade.col = rgb(0.27, 0.51, 0.71, 0.25), rug = FALSE, seWithMean = TRUE,
     main = "Group-level smooth of blink trend (fb round 2, Poisson GAMM)",
     xlab = "Trial in block", ylab = "Partial effect on log(count)")
dev.off()
cat("-> output/figures/gamm_smooth_fb2.pdf\n")

# Per-subject rate trajectories (descriptive)
p_per <- ggplot(df, aes(x = trial_in_block, y = blink_rate_trial_per_min)) +
  geom_point(alpha = 0.25, size = 1, color = "grey50") +
  geom_smooth(method = "loess", se = FALSE, color = "steelblue", linewidth = 0.8) +
  facet_wrap(~ subject, ncol = 5, scales = "free_y") +
  labs(x = "Trial in block", y = "Blink rate (/min)",
       title = "Per-subject blink-rate trajectories (fb round 2)") +
  theme_bw(base_size = 10) +
  theme(panel.grid.minor = element_blank(),
        strip.background = element_rect(fill = "grey90"))
ggsave("output/figures/gamm_per_subject_fb2.pdf", p_per, width = 12, height = 7)
ggsave("output/figures/gamm_per_subject_fb2.png", p_per, width = 12, height = 7, dpi = 150)
cat("-> output/figures/gamm_per_subject_fb2.pdf/png\n")

# ===================================================================
# ALL BLOCKS: NB GAMM (block_type x trial smooth + global drift)
# ===================================================================
cat("\n============================================\n")
cat("ALL BLOCKS — NB GAMM (block_type x trial, global drift)\n")
cat("============================================\n")

m_ab_nb <- tryCatch(
  gam(blink_count ~ block_type + s(trial_in_block, by = block_type, k = 6) +
        s(trial_global, k = 6) + s(subject, bs = "re") + offset(log_duration),
      family = nb(theta = NULL), data = ab_valid, method = "REML"),
  error = function(e) {
    cat(sprintf("    [allblocks NB GAMM error] %s\n", conditionMessage(e)))
    NULL
  }
)

# ---- Results table ----
gamm_rows <- list(
  data.frame(model = "fb2_smooth", family = "Poisson",
             AIC = AIC(m_smooth_p), BIC = BIC(m_smooth_p),
             EDF_trial = sp["edf"], edf_ref_df = sp["ref_df"],
             smooth_stat = sp["stat"], smooth_p = sp["p"]),
  data.frame(model = "fb2_parametric", family = "Poisson",
             AIC = AIC(m_param_p), BIC = BIC(m_param_p),
             EDF_trial = NA, edf_ref_df = NA, smooth_stat = NA, smooth_p = NA)
)
if (!is.null(m_smooth_nb)) {
  gamm_rows[[3]] <- data.frame(
    model = "fb2_smooth", family = "NB",
    AIC = AIC(m_smooth_nb), BIC = BIC(m_smooth_nb),
    EDF_trial = sp_nb["edf"], edf_ref_df = sp_nb["ref_df"],
    smooth_stat = sp_nb["stat"], smooth_p = sp_nb["p"])
}
if (!is.null(m_ab_nb)) {
  sm <- summary(m_ab_nb)
  st <- sm$s.table
  s_nf <- smooth_stats(m_ab_nb, "s(trial_in_block):block_typeno_feedback")
  s_fb <- smooth_stats(m_ab_nb, "s(trial_in_block):block_typefeedback")
  s_gl <- smooth_stats(m_ab_nb, "s(trial_global)")
  cat(sprintf("  All-blocks NB GAMM: AIC=%.1f, theta=%.2f, dev.expl=%.1f%%\n",
              AIC(m_ab_nb), m_ab_nb$family$getTheta(TRUE), sm$dev.expl * 100))
  cat(sprintf("  EDF s(trial) no-feedback = %.2f (p=%.4f)\n", s_nf["edf"], s_nf["p"]))
  cat(sprintf("  EDF s(trial) feedback   = %.2f (p=%.4f)\n", s_fb["edf"], s_fb["p"]))
  cat(sprintf("  EDF s(trial_global)     = %.2f (p=%.4f)\n", s_gl["edf"], s_gl["p"]))
  cat("\n  All smooth terms:\n")
  print(st, digits = 4)
  cat(sprintf("  block_type (feedback vs no-feedback): beta=%.3f, p=%.4f\n",
              sm$p.coeff["block_typefeedback"],
              sm$p.table["block_typefeedback", "Pr(>|z|)"]))
  gamm_rows[[4]] <- data.frame(
    model = "allblocks_interaction", family = "NB",
    AIC = AIC(m_ab_nb), BIC = BIC(m_ab_nb),
    EDF_trial = s_fb["edf"], edf_ref_df = s_fb["ref_df"],
    smooth_stat = s_fb["stat"], smooth_p = s_fb["p"])

  pdf("output/figures/gamm_smooth_allblocks.pdf", width = 10, height = 5)
  par(mfrow = c(1, 2))
  plot(m_ab_nb, select = 1, shade = TRUE, rug = FALSE, seWithMean = TRUE,
       main = "Trial smooth — no-feedback blocks",
       xlab = "Trial in block", ylab = "Partial effect (log rate)")
  plot(m_ab_nb, select = 2, shade = TRUE, rug = FALSE, seWithMean = TRUE,
       main = "Trial smooth — feedback blocks",
       xlab = "Trial in block", ylab = "Partial effect (log rate)")
  dev.off()
  cat("-> output/figures/gamm_smooth_allblocks.pdf\n")
}

gamm_results <- do.call(rbind, gamm_rows)
rownames(gamm_results) <- NULL
write.csv(gamm_results, "output/tables/gamm_results.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("-> output/tables/gamm_results.csv\n")

cat("\n===== GAMM RESULTS =====\n")
print(gamm_results, row.names = FALSE, digits = 4)

cat("\n=== 04_gamm_validation.R done ===\n")
