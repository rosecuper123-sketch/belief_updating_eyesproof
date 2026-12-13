# 99b_wtime_bins.R — descriptive: decision pupil by w_time bins + w distribution
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib", .libPaths()))
setwd("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory")
df <- read.csv("output/analysis_ready.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
df$analysis_include <- as.logical(df$analysis_include)
d <- subset(df, analysis_include == TRUE & !is.na(w_time_mean) & !is.na(decision_pupil_corrected))

# w is near-binary (k=10): check actual distribution first
cat("w_time_mean quantiles:\n")
print(quantile(d$w_time_mean, probs = c(0, 0.05, 0.25, 0.5, 0.75, 0.95, 1), na.rm = TRUE))
cat(sprintf("\nProportion of trials with w_time_mean < 0.05: %.3f\n",
            mean(d$w_time_mean < 0.05, na.rm = TRUE)))
cat(sprintf("Proportion with w_time_mean > 0.95: %.3f\n",
            mean(d$w_time_mean > 0.95, na.rm = TRUE)))

cat("\nPer-subject w range:\n")
for (s in levels(as.factor(d$subject))) {
  w <- d$w_time_mean[d$subject == s]
  cat(sprintf("  %s: w_min=%.3f w_max=%.3f w_mean=%.3f\n", s, min(w), max(w), mean(w)))
}

cat("\nDecision pupil by w_state (cut at 0.3/0.7 like 09_strategy):\n")
d$w_state <- cut(d$w_time_mean, breaks = c(-Inf, 0.3, 0.7, Inf),
                 labels = c("explore w<0.3", "transition 0.3-0.7", "exploit w>0.7"))
for (lv in levels(d$w_state)) {
  x <- d$decision_pupil_corrected[d$w_state == lv]
  cat(sprintf("  %-20s n=%-4d M=%.1f SD=%.1f\n", lv, sum(!is.na(x)), mean(x, na.rm = TRUE), sd(x, na.rm = TRUE)))
}
