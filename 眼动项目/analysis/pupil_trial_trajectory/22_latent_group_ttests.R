#
# 22_latent_group_ttests.R — Fine-grained group-level t-tests on M3.1 latents
#
# Classical frequentist tier (no RDS / no posterior). Per-subject means of the
# 9 M3.1 latent variables + lr_asymmetry, then:
#   - One-sample t-tests (vs 0 or vs 0.5 / chance)
#   - Paired t-tests: lr_pos vs lr_neg; win vs loss (alpha_used, unsigned_pe,
#     signed_pe); explore vs exploit (w); pre vs post crossing (6 latents)
# Cohen's d computed manually (no effsize package). BH-FDR across the whole family.
#
# Note: S26 has zero within-subject w variance (p0 = 0.5) and no crossing; it is
# retained in between-subject / one-sample analyses but dropped where a contrast
# requires both states.
#
# Input : output/analysis_ready.csv + ../alignment/aligned/aligned_eye_latents.csv
# Output: output/tables/latent_ttest_subject_means.csv
#         output/tables/latent_ttest_consolidated.csv
#         output/figures/latent_ttest_forest.pdf/png
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(ggplot2)
})

ROOT <- getwd()
if (!grepl("pupil_trial_trajectory", ROOT)) {
  ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
  setwd(ROOT)
}
dir.create("output/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("output/figures", recursive = TRUE, showWarnings = FALSE)

df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
df$subject <- factor(df$subject)
d <- subset(df, analysis_include == TRUE)

al <- read.csv("../alignment/aligned/aligned_eye_latents.csv",
               stringsAsFactors = FALSE, encoding = "UTF-8")
al$subject <- factor(al$subject)
d <- merge(d, al[, c("subject", "global_trial_id", "reward_y")],
           by = c("subject", "global_trial_id"), all.x = TRUE)
d$reward_y <- as.integer(as.character(d$reward_y))   # 0/1 numeric
d$lr_asymmetry <- d$lr_pos_time_mean - d$lr_neg_time_mean

LATENTS <- c("w_time_mean", "lr_pos_time_mean", "lr_neg_time_mean",
             "signed_pe_mean", "unsigned_pe_mean", "alpha_used_mean",
             "belief_update_mean", "transition_proximity_mean", "delta_w_mean")

cat(sprintf("Data: %d valid trials, %d subjects\n", nrow(d), length(unique(d$subject))))
cat(sprintf("Reward distribution: win=%d loss=%d\n",
            sum(d$reward_y == 1, na.rm = TRUE), sum(d$reward_y == 0, na.rm = TRUE)))

# ── Per-subject means ─────────────────────────────────────────────────────
subj <- data.frame(subject = sort(unique(d$subject)))
for (lv in c(LATENTS, "lr_asymmetry")) {
  subj[[lv]] <- tapply(d[[lv]], d$subject, function(x) mean(x, na.rm = TRUE))
}
subj$n_trials <- as.numeric(table(d$subject))
write.csv(subj, "output/tables/latent_ttest_subject_means.csv", row.names = FALSE,
          fileEncoding = "UTF-8")
cat(sprintf("Subject-mean table: %d rows -> output/tables/latent_ttest_subject_means.csv\n",
            nrow(subj)))

# ── Test collection ───────────────────────────────────────────────────────
rows <- list()
add_test <- function(test, type, contrast, latent, n, estimate, se, ci_low, ci_high,
                     t, df, p, d) {
  rows[[length(rows) + 1]] <<- data.frame(
    test = test, type = type, contrast = contrast, latent = latent,
    n = n, estimate = estimate, se = se, ci_low = ci_low, ci_high = ci_high,
    t = t, df = df, p = p, d = d, stringsAsFactors = FALSE)
}

# ── One-sample t-tests ────────────────────────────────────────────────────
ZERO_LATENTS <- c("signed_pe_mean", "belief_update_mean", "delta_w_mean",
                  "lr_asymmetry", "unsigned_pe_mean", "alpha_used_mean",
                  "transition_proximity_mean")
HALF_LATENTS <- c("w_time_mean", "lr_pos_time_mean", "lr_neg_time_mean")

cat("\n═══ One-sample t-tests ═══\n")
for (lv in ZERO_LATENTS) {
  x <- subj[[lv]]
  tt <- t.test(x, mu = 0)
  add_test("one-sample", "one-sample", "vs 0", lv, length(x),
           tt$estimate, NA, tt$conf.int[1], tt$conf.int[2],
           tt$statistic, tt$parameter, tt$p.value, tt$estimate / sd(x))
}
for (lv in HALF_LATENTS) {
  x <- subj[[lv]]
  tt <- t.test(x, mu = 0.5)
  add_test("one-sample", "one-sample", "vs 0.5 (chance)", lv, length(x),
           tt$estimate - 0.5, NA, tt$conf.int[1] - 0.5, tt$conf.int[2] - 0.5,
           tt$statistic, tt$parameter, tt$p.value, (tt$estimate - 0.5) / sd(x))
}

# ── Paired: lr_pos vs lr_neg ──────────────────────────────────────────────
tt <- t.test(subj$lr_pos_time_mean, subj$lr_neg_time_mean, paired = TRUE)
md <- mean(subj$lr_pos_time_mean - subj$lr_neg_time_mean)
add_test("paired", "paired", "lr_pos - lr_neg", "lr asymmetry (group)",
         nrow(subj), md, NA, tt$conf.int[1], tt$conf.int[2],
         tt$statistic, tt$parameter, tt$p.value,
         md / sd(subj$lr_pos_time_mean - subj$lr_neg_time_mean))

# ── Paired: win vs loss (alpha_used, unsigned_pe, signed_pe) ─────────────
cat("\n═══ Win vs Loss paired t-tests ═══\n")
for (lv in c("alpha_used_mean", "unsigned_pe_mean", "signed_pe_mean")) {
  win <- tapply(d[[lv]][d$reward_y == 1], as.character(d$subject)[d$reward_y == 1],
                function(x) mean(x, na.rm = TRUE))
  loss <- tapply(d[[lv]][d$reward_y == 0], as.character(d$subject)[d$reward_y == 0],
                 function(x) mean(x, na.rm = TRUE))
  common <- intersect(names(win), names(loss))
  xw <- win[common]; xl <- loss[common]
  tt <- t.test(xw, xl, paired = TRUE)
  diff <- xw - xl
  add_test("paired", "paired", "win - loss", lv, length(common),
           mean(diff), NA, tt$conf.int[1], tt$conf.int[2],
           tt$statistic, tt$parameter, tt$p.value, mean(diff) / sd(diff))
  cat(sprintf("  %s: win M=%.4f, loss M=%.4f, diff=%.4f, t=%.2f, p=%.4f, n=%d\n",
              lv, mean(xw), mean(xl), mean(diff), tt$statistic, tt$p.value, length(common)))
}

# ── Paired: w explore vs exploit ──────────────────────────────────────────
cat("\n═══ w explore vs exploit paired t-test ═══\n")
d$w_state <- ifelse(d$w_time_mean < 0.3, "explore",
                    ifelse(d$w_time_mean > 0.7, "exploit", "mid"))
explore <- tapply(d$w_time_mean[d$w_state == "explore"],
                  as.character(d$subject)[d$w_state == "explore"], mean)
exploit <- tapply(d$w_time_mean[d$w_state == "exploit"],
                  as.character(d$subject)[d$w_state == "exploit"], mean)
common <- intersect(names(explore), names(exploit))
if (length(common) >= 4) {
  xe <- explore[common]; xo <- exploit[common]
  tt <- t.test(xe, xo, paired = TRUE)
  diff <- xe - xo
  add_test("paired", "paired", "explore - exploit", "w_time_mean",
           length(common), mean(diff), NA, tt$conf.int[1], tt$conf.int[2],
           tt$statistic, tt$parameter, tt$p.value, mean(diff) / sd(diff))
  cat(sprintf("  w: explore M=%.4f, exploit M=%.4f, diff=%.4f, t=%.2f, p=%.4f, n=%d\n",
              mean(xe), mean(xo), mean(diff), tt$statistic, tt$p.value, length(common)))
} else {
  cat(sprintf("  Not enough subjects with both explore & exploit states (n=%d) — skipped\n",
              length(common)))
}

# ── Paired: pre vs post crossing ──────────────────────────────────────────
cat("\n═══ Pre vs post crossing paired t-tests ═══\n")
d$crossing_valid <- d$crossing_trial_prob >= 0.5
d$trial_rel_crossing <- d$trial_in_block - d$crossing_trial_median
d$post_crossing <- d$trial_rel_crossing >= 0
crossing_latents <- c("w_time_mean", "lr_pos_time_mean", "lr_neg_time_mean",
                      "lr_asymmetry", "unsigned_pe_mean", "belief_update_mean")

d_cross <- subset(d, crossing_valid == TRUE)
subj_cross <- sort(unique(d_cross$subject))
cat(sprintf("  Crossing-valid subjects: %d\n", length(subj_cross)))

for (lv in crossing_latents) {
  pre <- tapply(d_cross[[lv]][!d_cross$post_crossing],
                as.character(d_cross$subject)[!d_cross$post_crossing],
                function(x) mean(x, na.rm = TRUE))
  post <- tapply(d_cross[[lv]][d_cross$post_crossing],
                 as.character(d_cross$subject)[d_cross$post_crossing],
                 function(x) mean(x, na.rm = TRUE))
  common <- intersect(names(pre), names(post))
  xp <- pre[common]; xo <- post[common]
  tt <- t.test(xp, xo, paired = TRUE)
  diff <- xo - xp   # post - pre
  add_test("paired", "paired", "post - pre crossing", lv, length(common),
           mean(diff), NA, tt$conf.int[1], tt$conf.int[2],
           tt$statistic, tt$parameter, tt$p.value, mean(diff) / sd(diff))
  cat(sprintf("  %s: pre=%.4f, post=%.4f, diff=%.4f, t=%.2f, p=%.4f, n=%d\n",
              lv, mean(xp), mean(xo), mean(diff), tt$statistic, tt$p.value, length(common)))
}

# ── Consolidate, BH-FDR, write ────────────────────────────────────────────
res <- do.call(rbind, rows)
res$q_BH <- p.adjust(res$p, method = "BH")
write.csv(res, "output/tables/latent_ttest_consolidated.csv", row.names = FALSE,
          fileEncoding = "UTF-8")

cat("\n═══ Consolidated results (raw p<.10 shown) ═══\n")
sig <- res[!is.na(res$p) & res$p < 0.10, ]
if (nrow(sig)) {
  print(sig[, c("test", "contrast", "latent", "n", "estimate", "t", "df", "p",
                "q_BH", "d")], row.names = FALSE)
} else {
  cat("  (none)\n")
}

# ── Forest plot ───────────────────────────────────────────────────────────
tryCatch({
  pf <- res
  pf$ci_low <- ifelse(is.na(pf$ci_low), pf$estimate - 1.96 * pf$se, pf$ci_low)
  pf$ci_high <- ifelse(is.na(pf$ci_high), pf$estimate + 1.96 * pf$se, pf$ci_high)
  pf$label <- sprintf("%s | %s", pf$contrast, gsub("_mean$", "", pf$latent))
  pf$sig_lab <- ifelse(!is.na(pf$q_BH) & pf$q_BH < 0.05, "q_BH<.05",
                ifelse(!is.na(pf$p) & pf$p < 0.05, "p<.05",
                ifelse(!is.na(pf$p) & pf$p < 0.10, "p<.10", "ns")))
  pf$label <- factor(pf$label, levels = rev(pf$label))
  g <- ggplot(pf, aes(x = estimate, y = label)) +
    geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
    geom_point(aes(color = sig_lab), size = 2.5) +
    geom_errorbar(aes(xmin = ci_low, xmax = ci_high), width = 0.25) +
    scale_color_manual(values = c("q_BH<.05" = "firebrick", "p<.05" = "orange2",
                                  "p<.10" = "grey40", "ns" = "grey70")) +
    labs(x = "Effect size (mean or mean-diff) with 95% CI", y = "",
         title = "Group-level t-tests on M3.1 latent variables (n=13, pilot)",
         color = "") +
    theme_bw(base_size = 10)
  ggsave("output/figures/latent_ttest_forest.pdf", g, width = 8, height = 7)
  ggsave("output/figures/latent_ttest_forest.png", g, width = 8, height = 7, dpi = 150)
  cat("-> output/figures/latent_ttest_forest.pdf/png\n")
}, error = function(e) cat("Forest skipped:", conditionMessage(e), "\n"))

cat("\n═══ 22_latent_group_ttests.R done ═══\n")
cat("Outputs:\n")
cat("  output/tables/latent_ttest_subject_means.csv\n")
cat("  output/tables/latent_ttest_consolidated.csv\n")
cat("  output/figures/latent_ttest_forest.pdf/png\n")
