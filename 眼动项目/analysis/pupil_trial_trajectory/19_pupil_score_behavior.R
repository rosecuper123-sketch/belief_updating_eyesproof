#
# 19_pupil_score_behavior.R — Does the trial-level physiological score predict
# downstream behaviour?  (H4)
#
# Phase 7 of the advanced pupil–model joint analysis.
# Design: docs/superpowers/specs/2026-08-08-advanced-pupil-model-design.md
#
# Outcome on trial t+1 (within subject):
#   PRIMARY   rt_next_z = within-subject z of next-trial RT            (LMM, lme4)
#   SECONDARY switch     = choice[t+1] != choice[t]  (0/1)             (GLMM, binomial)
# Predictor of interest: pupil_score_ix_z (within-subject z of the LOSO
# score from Phase 6). Controls: unsigned_pe_z, w_z, pe_x_w, reward,
# trial_z, rt_z (current-trial RT, controlling autocorrelation), (1|subject).
#
# Subject-level leave-one-subject-out CV (the only allowed CV level):
#   fit LMM on 11 subjects → predict held-out subject's rt_next_z →
#   Pearson r within held-out subject. Compare a model WITH the score vs a
#   reduced model WITHOUT it (Δ predictive r). No trial-level CV anywhere.
#
# CONVERGENCE GATE: EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY.
#
# Inputs:
#   output/advanced/data/pupil_scores_loso.csv        (Phase 6)
#   alignment/aligned/aligned_eye_latents.csv         (latents + behavior)
# Outputs:
#   data/behavior_prediction_rt_lmm.csv   tables/behavior_prediction_rt_lmm.csv
#   data/behavior_prediction_switch_glmm.csv  tables/behavior_prediction_switch_glmm.csv
#   data/behavior_prediction_loso_cv.csv
#   figures/fig10_behavior_prediction.png/pdf
#

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressMessages({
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
DIR_ADV <- file.path(ROOT, "output", "advanced")
for (d in c("data", "tables", "figures")) {
  dir.create(file.path(DIR_ADV, d), showWarnings = FALSE, recursive = TRUE)
}
SCORE_FILE <- file.path(DIR_ADV, "data", "pupil_scores_loso.csv")
ALIGN_FILE <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/alignment/aligned/aligned_eye_latents.csv"
for (f in c(SCORE_FILE, ALIGN_FILE)) if (!file.exists(f)) stop("Missing input: ", f)

EXPLORATORY <- "EXPLORATORY — MODEL CONVERGENCE NOT YET SATISFACTORY"
cat("==== Pupil score → behaviour (Phase 7, H4) ====\n")
cat("Convergence gate: ", EXPLORATORY, "\n", sep = "")

# ---- 1. Trial-level assembly ----
scores <- read.csv(SCORE_FILE, stringsAsFactors = FALSE)
al <- read.csv(ALIGN_FILE, stringsAsFactors = FALSE, encoding = "UTF-8")
names(al)[1] <- "subject"
al <- subset(al, feedback_round == 2)
al <- al[, c("subject", "global_trial_id", "trial_in_block",
             "w_time_mean", "unsigned_pe_mean", "rt_ms", "choice_y", "reward_y", "trial_valid")]
names(al)[names(al) == "choice_y"] <- "choice"
names(al)[names(al) == "reward_y"] <- "reward"

d <- merge(scores, al, by = c("subject", "global_trial_id", "trial_in_block"),
           suffixes = c("", "_al"))
# prefer score-file RT/choice/reward (identical values expected)
d <- d[order(d$subject, d$trial_in_block), ]

# next-trial outcomes (within subject)
d <- d %>%
  group_by(subject) %>%
  mutate(rt_next = lead(rt_ms),
         rt_next_z = as.numeric(scale(rt_next)),   # within-subject z (scaled centered)
         choice_next = lead(choice),
         switch = as.integer(choice_next != choice)) %>%
  ungroup()

# predictor z-scores at trial level
d <- d %>%
  group_by(subject) %>%
  mutate(pupil_score_ix_z = as.numeric(scale(pupil_score_ix)),
         unsigned_pe_z = as.numeric(scale(unsigned_pe_mean)),
         w_z = as.numeric(scale(w_time_mean)),
         rt_z = as.numeric(scale(rt_ms)),
         trial_z = as.numeric(scale(trial_in_block)),
         pe_x_w = unsigned_pe_z * w_z) %>%
  ungroup()

d <- subset(d, trial_valid == TRUE & is.finite(pupil_score_ix) & is.finite(rt_next) &
              is.finite(unsigned_pe_mean) & is.finite(w_time_mean))
# drop the very last trial (no next) and any with constant predictors (S26-like)
d <- subset(d, is.finite(rt_next_z))
cat(sprintf("Behaviour prediction data: %d trials, %d subjects\n",
            nrow(d), length(unique(d$subject))))
cat("Subjects:", paste(sort(unique(d$subject)), collapse = " "), "\n")

# ---- 2. Primary LMM: score → next-trial RT ----
cat("\n===== LMM: pupil_score_ix → next-trial RT =====\n")
m_rt <- lmer(rt_next_z ~ pupil_score_ix_z + unsigned_pe_z + w_z + pe_x_w +
               reward + trial_z + rt_z + (1 | subject), data = d)
rt_fe <- as.data.frame(summary(m_rt)$coefficients)
rt_fe$term <- rownames(rt_fe)
rt_fe <- rt_fe[, c("term", "Estimate", "Std. Error", "df", "t value", "Pr(>|t|)")]
names(rt_fe) <- c("term", "beta", "se", "df", "t", "p")
write.csv(rt_fe, file.path(DIR_ADV, "data", "behavior_prediction_rt_lmm.csv"), row.names = FALSE)
write.csv(rt_fe, file.path(DIR_ADV, "tables", "behavior_prediction_rt_lmm.csv"), row.names = FALSE)
print(rt_fe, digits = 4, row.names = FALSE)

# ---- 3. Secondary GLMM: score → choice switch ----
d$switch <- factor(d$switch, levels = c(0, 1))
cat("\n===== GLMM: pupil_score_ix → choice switch =====\n")
m_sw <- tryCatch(glmer(switch ~ pupil_score_ix_z + unsigned_pe_z + w_z + pe_x_w +
                         reward + trial_z + (1 | subject),
                       data = d, family = binomial),
                 error = function(e) { cat("GLMM failed:", conditionMessage(e), "\n"); NULL })
if (!is.null(m_sw)) {
  sw_fe <- as.data.frame(summary(m_sw)$coefficients)
  sw_fe$term <- rownames(sw_fe)
  sw_fe$or <- exp(sw_fe$Estimate)
  sw_fe <- sw_fe[, c("term", "Estimate", "Std. Error", "z value", "Pr(>|z|)", "or")]
  names(sw_fe) <- c("term", "beta", "se", "z", "p", "OR")
  write.csv(sw_fe, file.path(DIR_ADV, "data", "behavior_prediction_switch_glmm.csv"), row.names = FALSE)
  write.csv(sw_fe, file.path(DIR_ADV, "tables", "behavior_prediction_switch_glmm.csv"), row.names = FALSE)
  print(sw_fe, digits = 4, row.names = FALSE)
}

# ---- 4. Subject-level LOSO CV (RT) ----
# Fit on 11 subjects, predict held-out subject, Pearson r within held-out.
cat("\n===== Subject-level LOSO CV for next-trial RT =====\n")
cv <- data.frame()
subjects <- sort(unique(d$subject))
for (s in subjects) {
  tr <- subset(d, subject != s)
  te <- subset(d, subject == s)
  fit_tr <- tryCatch(lmer(rt_next_z ~ pupil_score_ix_z + unsigned_pe_z + w_z + pe_x_w +
                            reward + trial_z + rt_z + (1 | subject), data = tr),
                     error = function(e) NULL)
  fit_tr_no <- tryCatch(lmer(rt_next_z ~ unsigned_pe_z + w_z + pe_x_w +
                               reward + trial_z + rt_z + (1 | subject), data = tr),
                        error = function(e) NULL)
  if (is.null(fit_tr) || is.null(fit_tr_no)) next
  te$pred <- predict(fit_tr, newdata = te, re.form = NA)
  te$pred_no <- predict(fit_tr_no, newdata = te, re.form = NA)
  r_score <- suppressWarnings(cor(te$pred, te$rt_next_z))
  r_null  <- suppressWarnings(cor(te$pred_no, te$rt_next_z))
  cv <- rbind(cv, data.frame(held_out = s, n = nrow(te),
                             r_score = r_score, r_null = r_null,
                             delta_r = r_score - r_null))
}
write.csv(cv, file.path(DIR_ADV, "data", "behavior_prediction_loso_cv.csv"), row.names = FALSE)
cat("Per-fold held-out correlation (predicted vs actual next-RT):\n")
print(cv, digits = 3, row.names = FALSE)
cat(sprintf("\nLOSO mean r: with score = %.4f, without score = %.4f, Δr = %.4f\n",
            mean(cv$r_score, na.rm = TRUE), mean(cv$r_null, na.rm = TRUE),
            mean(cv$delta_r, na.rm = TRUE)))

# ---- 5. Figure ----
theme_adv <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(), legend.position = "bottom")

# fig10a: fixed-effect estimate of the score on next-RT (forest-style)
rt_est <- rt_fe[rt_fe$term == "pupil_score_ix_z", ]
g10a <- ggplot(cv, aes(x = held_out, y = r_score)) +
  geom_col(fill = "steelblue", alpha = 0.8) +
  geom_point(aes(y = r_null), color = "grey40", size = 2) +
  geom_hline(yintercept = 0, linetype = "dashed") +
  labs(x = "Held-out subject", y = "LOSO predictive r (predicted vs actual next-RT)",
       title = "Subject-level LOSO CV: score model (bars) vs no-score (dots)") +
  theme_adv

# fig10b: binned score → mean next-RT (descriptive)
g10b <- d %>%
  mutate(score_bin = cut(pupil_score_ix_z, breaks = 5)) %>%
  group_by(score_bin) %>%
  summarise(rt_mean = mean(rt_next_z, na.rm = TRUE),
            se = sd(rt_next_z, na.rm = TRUE) / sqrt(n()), n = n(), .groups = "drop") %>%
  ggplot(aes(score_bin, rt_mean)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_pointrange(aes(ymin = rt_mean - se, ymax = rt_mean + se)) +
  labs(x = "Pupil score (within-subject z, 5 bins)", y = "Mean next-trial RT (z)",
       title = "Descriptive: score → next-trial RT") +
  theme_adv

g10 <- patchwork::wrap_plots(g10a, g10b, ncol = 2)
ggsave(file.path(DIR_ADV, "figures", "fig10_behavior_prediction.png"), g10, width = 11, height = 4.5, dpi = 150)
ggsave(file.path(DIR_ADV, "figures", "fig10_behavior_prediction.pdf"), g10, width = 11, height = 4.5)

cat("\nNOTE:", EXPLORATORY, "\n")
cat("=== 19_pupil_score_behavior.R done ===\n")
