#
# 06_latents_glmm.R — Joint analysis: blink frequency ~ M3.1 latent variables
#
# Question: Does trial-level blink frequency track the M3.1 cognitive-model
#           latents (strategy weight w, prediction error, belief update,
#           learning rates, gate change)?
#
# DV      = blink_count (trial-level true blink events == n_true_blink_events).
# Offset  = log(duration_sec)  (exposure in seconds).
# Family  = Poisson GLMM (glmer) primary; NB (glmer.nb) robustness. FB round 2
#           shows NO overdispersion after offset + (1|subject) (03 script).
#
# Structural collinearity (verified in pupil 21_lmm_latents_extension.R):
#   - Within subject, lr_pos/lr_neg are ~exactly collinear with w_time
#     (lr_pos_time_cwc == b_s * w_time_cwc) -> only testable via substitution
#     or between-subject (_btw) L2 predictors.
#   - transition_proximity = 4*w*(1-w) is a quadratic transform of w.
#   - delta_w is a forward difference w[t+1]-w[t]: NA at trial 60 (13 NAs).
#   - S26 has zero within-subject w variance (p0=0.5 -> L==0 -> w constant).
#
# Model ladder (all with offset(log_duration) + (1|subject)):
#   M_trend : blink_count ~ 1 + trial10 + trial10_sq + rt_cwc
#   screening: M_trend + one latent at a time
#   combined : M_trend + clean block (w, transition_proximity) + outcome block
#              (signed_pe, unsigned_pe, alpha_used, belief_update), with VIF gate
#   substitution: replace w_time_cwc with lr_asymmetry_cwc / p_time_cwc
#   L2       : + lr_pos_time_btw + lr_neg_time_btw  (between-subject)
#   delta_w  : trial-60-dropped subset
#
# Input : output/analysis_ready_fbround2.csv
# Output: output/tables/latent_corr_matrix.csv, latent_corr_pairs.csv,
#         latent_vif.csv, latent_screening.csv, latent_combined.csv,
#         latent_sensitivity.csv
#         output/figures/latent_corr_heatmap.pdf/png,
#         latent_screening_forest.pdf/png, latent_combined_forest.pdf/png
#

# ---- Setup (MUST be before library calls) ----
.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(lme4)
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

# ---- Load & prepare ----
df <- read.csv("output/analysis_ready_fbround2.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
for (col in c("analysis_include", "blink_valid")) {
  if (col %in% names(df)) df[[col]] <- as.logical(df[[col]])
}
df <- subset(df, analysis_include == TRUE)
df$subject <- factor(df$subject)

# Trial trend predictors (blink 03 convention: units of 10 trials)
df$trial10 <- df$trial_cwc / 10
df$trial10_sq <- df$trial10^2

# RT control, rescaled to SECONDS so its scale matches the unit-scale latents
# (raw rt_cwc in ms ~ 1000x larger than w_time_cwc -> "very large eigenvalue"
# convergence warnings in the Poisson GLMM).
df$rt_sec_cwc <- df$rt_cwc / 1000

# Exposure offset (already log_seconds in the CSV; recompute defensively)
df$duration_sec <- df$trial_observed_duration_ms / 1000
df$log_duration <- log(df$duration_sec)

# LR asymmetry (12_lr_asymmetry_fb_valence.R convention)
df$lr_asymmetry_cwc <- df$lr_pos_time_cwc - df$lr_neg_time_cwc
df$lr_asym_btw <- df$lr_pos_time_btw - df$lr_neg_time_btw

# delta_w subset (drop trial 60 where forward difference is undefined)
d_now <- subset(df, !is.na(delta_w_cwc))

cat(sprintf("FB round 2 (analysis_include): %d trials, %d subjects\n",
            nrow(df), length(unique(df$subject))))
cat(sprintf("delta_w subset (trial 60 dropped): %d trials\n", nrow(d_now)))
cat(sprintf("Observed zero-blink trials: %.1f%%\n", 100 * mean(df$blink_count == 0)))

# ---- Helpers (mirror 03_trend_glmm.R) ----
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
    cat(sprintf("    %-28s conv=%d sing=%s grad=%.4f AIC=%.1f overdisp=%.2f\n",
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
    cat(sprintf("    %-28s conv=%d sing=%s grad=%.4f AIC=%.1f theta=%.1f\n",
                label, m@optinfo$conv$opt, isSingular(m), g, AIC(m),
                getME(m, "glmer.nb.theta")))
  }
  m
}
calc_vif <- function(fit) {
  # Fixed-effects-only VIF via lm (random effects ignored for this check)
  terms <- labels(terms(fit))
  n_terms <- length(terms)
  if (n_terms == 0) return(data.frame(term = character(), vif = numeric()))
  vif_vals <- setNames(numeric(n_terms), terms)
  for (i in seq_len(n_terms)) {
    t_i <- terms[i]
    others <- setdiff(terms, t_i)
    if (length(others) == 0) { vif_vals[i] <- NA; next }
    f <- as.formula(paste(t_i, "~", paste(others, collapse = " + ")))
    r2 <- summary(lm(f, data = model.frame(fit)))$r.squared
    vif_vals[i] <- ifelse(r2 >= 1, Inf, 1 / (1 - r2))
  }
  data.frame(term = names(vif_vals), vif = unname(vif_vals))
}
do_lrt <- function(m_small, m_large, label) {
  a <- tryCatch(anova(m_small, m_large), error = function(e) NULL)
  if (is.null(a) || nrow(a) < 2 || !("Pr(>Chisq)" %in% names(a))) {
    return(data.frame(label = label, chisq = NA_real_, df = NA_integer_, p = NA_real_))
  }
  cat(sprintf("    LRT %s: chi2(%s)=%.2f, p=%.4f\n",
              label, a[2, "Df"], a[2, "Chisq"], a[2, "Pr(>Chisq)"]))
  data.frame(label = label, chisq = a[2, "Chisq"], df = a[2, "Df"],
             p = a[2, "Pr(>Chisq)"])
}

# Extract fixed-effect row(s) for term(s) of interest from a fitted model
extract_terms <- function(m, model_label, terms_of_interest, family = "Poisson") {
  if (is.null(m)) return(NULL)
  s <- summary(m)
  co <- s$coefficients
  out <- lapply(terms_of_interest, function(t) {
    if (!(t %in% rownames(co))) {
      return(data.frame(model = model_label, family = family, term = t,
                        estimate = NA_real_, se = NA_real_, z = NA_real_,
                        p = NA_real_, rr = NA_real_,
                        rr_lower = NA_real_, rr_upper = NA_real_,
                        stringsAsFactors = FALSE))
    }
    r <- co[t, ]
    data.frame(model = model_label, family = family, term = t,
               estimate = r[["Estimate"]], se = r[["Std. Error"]],
               z = r[["z value"]], p = r[["Pr(>|z|)"]],
               rr = exp(r[["Estimate"]]),
               rr_lower = exp(r[["Estimate"]] - 1.96 * r[["Std. Error"]]),
               rr_upper = exp(r[["Estimate"]] + 1.96 * r[["Std. Error"]]),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, out)
}

# ---- Latent definitions ----
# Full M3.1 latent set (CWC versions). choice_pred == y_pred == p_time proxy,
# often collinear; kept in the map but flagged by VIF.
ALL_CWC <- c("w_time_cwc", "transition_proximity_cwc", "signed_pe_cwc",
             "unsigned_pe_cwc", "alpha_used_cwc", "belief_update_cwc",
             "delta_w_cwc", "lr_pos_time_cwc", "lr_neg_time_cwc",
             "p_time_cwc", "L_time_cwc", "choice_pred_cwc")

COV <- "trial10 + trial10_sq + rt_sec_cwc"
BASE_FIXED <- sprintf("blink_count ~ 1 + %s + offset(log_duration)", COV)

# ===================================================================
# Step A — Collinearity map (Pearson r among CWC latents)
# ===================================================================
cat("\n===== Step A: collinearity map =====\n")
cor_vars <- intersect(ALL_CWC, names(df))
cc <- df[complete.cases(df[, cor_vars]), ]
cor_mat <- cor(cc[, cor_vars], use = "pairwise.complete.obs")
write.csv(round(cor_mat, 3), "output/tables/latent_corr_matrix.csv", fileEncoding = "UTF-8")

cor_long <- data.frame(var1 = character(), var2 = character(), r = numeric(),
                       flag = character(), stringsAsFactors = FALSE)
for (i in seq_along(cor_vars)) {
  for (j in seq_along(cor_vars)) {
    if (j > i) {
      r <- cor_mat[i, j]
      flag <- ifelse(abs(r) > 0.7,
                     ifelse(abs(r) > 0.99, "exact_dependence", "high"), "")
      cor_long <- rbind(cor_long,
                        data.frame(var1 = cor_vars[i], var2 = cor_vars[j],
                                   r = round(r, 4), flag = flag,
                                   stringsAsFactors = FALSE))
    }
  }
}
cor_long$pair <- sprintf("%s ~ %s", cor_long$var1, cor_long$var2)
write.csv(cor_long, "output/tables/latent_corr_pairs.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("Flagged pairs (|r|>0.7):\n")
if (any(cor_long$flag != "")) {
  print(cor_long[cor_long$flag != "", c("pair", "r", "flag")], row.names = FALSE)
} else {
  cat("  none\n")
}

tryCatch({
  cm <- as.data.frame(cor_mat)
  cm$v1 <- rownames(cm)
  cm <- pivot_longer(cm, cols = -v1, names_to = "v2", values_to = "value")
  g_cor <- ggplot(cm, aes(v1, v2, fill = value)) +
    geom_tile(color = "white") +
    geom_text(aes(label = sprintf("%.2f", value)), size = 2.4) +
    scale_fill_gradient2(low = "steelblue", mid = "white", high = "firebrick",
                         midpoint = 0, limits = c(-1, 1)) +
    theme_bw(base_size = 9) +
    theme(axis.text.x = element_text(angle = 45, hjust = 1)) +
    labs(title = "Within-subject centered M3.1 latent correlations (blink sample)",
         x = "", y = "")
  ggsave("output/figures/latent_corr_heatmap.pdf", g_cor, width = 9, height = 8)
  ggsave("output/figures/latent_corr_heatmap.png", g_cor, width = 9, height = 8, dpi = 150)
  cat("-> output/figures/latent_corr_heatmap.pdf/png\n")
}, error = function(e) cat("Heatmap skipped:", conditionMessage(e), "\n"))

# ===================================================================
# Step B — VIF of the full latent block
# ===================================================================
cat("\n===== Step B: VIF of full latent block =====\n")
vif_vars <- intersect(ALL_CWC, names(df))
vif_lm <- lm(as.formula(paste("blink_count ~", COV, "+",
                              paste(vif_vars, collapse = " + "))), data = df)
vif_df <- calc_vif(vif_lm)
vif_df$flag <- ifelse(is.infinite(vif_df$vif) | is.na(vif_df$vif),
                      "structural (infinite)",
                      ifelse(vif_df$vif > 10, "high", ""))
vif_df <- vif_df[order(-ifelse(is.infinite(vif_df$vif), 1e9, vif_df$vif)), ]
write.csv(vif_df, "output/tables/latent_vif.csv", row.names = FALSE, fileEncoding = "UTF-8")
print(vif_df, row.names = FALSE)

# ===================================================================
# Step C — One-at-a-time additive screening
# ===================================================================
cat("\n===== Step C: one-at-a-time additive screening (Poisson) =====\n")
screen_rows <- list()
for (L in ALL_CWC) {
  use_data <- if (L == "delta_w_cwc") d_now else df
  dat_cc <- use_data[complete.cases(use_data[, c("blink_count", "log_duration",
                                                 "trial10", "trial10_sq", "rt_sec_cwc", L)]), ]

  mb <- fit_p(BASE_FIXED, dat_cc, label = paste0("base_", L))
  ma <- fit_p(paste(BASE_FIXED, "+", L), dat_cc, label = paste0("add_", L))

  # VIF of the added term (fixed-effects-only)
  add_lm <- tryCatch(lm(as.formula(paste("blink_count ~", COV, "+", L,
                                         "+ offset(log_duration)")), data = dat_cc),
                     error = function(e) NULL)
  vif_L <- if (!is.null(add_lm) && L %in% calc_vif(add_lm)$term) {
    calc_vif(add_lm)$vif[calc_vif(add_lm)$term == L]
  } else NA_real_

  collinear <- if (is.infinite(vif_L) || (is.finite(vif_L) && vif_L > 10) ||
                   (!is.null(ma) && isSingular(ma))) "collinear" else ""

  lrt <- do_lrt(mb, ma, L)

  co <- extract_terms(ma, "screening", L)
  if (!is.null(co)) {
    co$vif <- vif_L
    co$collinear_flag <- collinear
    co$lrt_chisq <- lrt$chisq
    co$lrt_p <- lrt$p
    co$n <- nrow(dat_cc)
    co$model <- "M_trend + latent"
    screen_rows[[length(screen_rows) + 1]] <- co
  }
}
screening <- do.call(rbind, screen_rows)
screening$q_BH <- p.adjust(screening$p, method = "BH")
write.csv(screening, "output/tables/latent_screening.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat(sprintf("\nScreening: %d fits. p<.10 raw:\n", nrow(screening)))
sig <- screening[!is.na(screening$p) & screening$p < 0.10, ]
if (nrow(sig)) {
  print(sig[, c("term", "rr", "z", "p", "q_BH", "lrt_p", "vif", "collinear_flag", "n")],
        row.names = FALSE)
}

# ===================================================================
# Step D — Combined / substitution / between-subject models
# ===================================================================
cat("\n===== Step D: combined / substitution / between-subject models =====\n")
combined_rows <- list()

add_model <- function(name, base_fixed, add_terms, data, terms_of_interest) {
  dat_cc <- data[complete.cases(data[, unique(c("blink_count", "log_duration",
                                                "trial10", "trial10_sq", "rt_sec_cwc",
                                                add_terms))]), ]
  add_f <- paste(base_fixed, "+", paste(add_terms, collapse = " + "))
  mb <- fit_p(base_fixed, dat_cc, label = paste0(name, "_base"))
  ma <- fit_p(add_f, dat_cc, label = name)

  # VIF of added terms
  vif_add <- tryCatch(calc_vif(lm(as.formula(paste("blink_count ~", COV, "+",
                                                   paste(add_terms, collapse = " + "),
                                                   "+ offset(log_duration)")), data = dat_cc)),
                      error = function(e) NULL)

  lrt <- do_lrt(mb, ma, name)
  rows <- list()
  for (t in terms_of_interest) {
    co <- extract_terms(ma, name, t)
    if (!is.null(co)) {
      vif_t <- if (!is.null(vif_add) && t %in% vif_add$term) vif_add$vif[vif_add$term == t] else NA_real_
      co$vif <- vif_t
      co$collinear_flag <- if (is.infinite(vif_t) || (is.finite(vif_t) && vif_t > 10) ||
                               (!is.null(ma) && isSingular(ma))) "collinear" else ""
      co$lrt_chisq <- lrt$chisq
      co$lrt_p <- lrt$p
      co$n <- nrow(dat_cc)
      rows[[length(rows) + 1]] <- co
    }
  }
  do.call(rbind, rows)
}

# D1. Clean temporal block: w_time (strategy weight)
combined_rows[[length(combined_rows) + 1]] <-
  add_model("m_add_w", BASE_FIXED, "w_time_cwc", df, "w_time_cwc")

# D2. + transition_proximity (may be collinear with w)
combined_rows[[length(combined_rows) + 1]] <-
  add_model("m_add_w_trans", paste(BASE_FIXED, "+ w_time_cwc"),
            "transition_proximity_cwc", df, "transition_proximity_cwc")

# D3. Outcome latents, added one at a time onto w_time (VIF-gated)
for (L in c("signed_pe_cwc", "unsigned_pe_cwc", "alpha_used_cwc", "belief_update_cwc")) {
  combined_rows[[length(combined_rows) + 1]] <-
    add_model(paste0("m_add_w_", sub("_cwc$", "", L)),
              paste(BASE_FIXED, "+ w_time_cwc"), L, df, L)
}

# D4. Substitution: replace w_time_cwc with lr_asymmetry_cwc (lr collinear with w)
combined_rows[[length(combined_rows) + 1]] <-
  add_model("m_sub_lrasym", BASE_FIXED, "lr_asymmetry_cwc", df, "lr_asymmetry_cwc")

# D5. Substitution: replace w_time_cwc with p_time_cwc (choice probability)
combined_rows[[length(combined_rows) + 1]] <-
  add_model("m_sub_p", BASE_FIXED, "p_time_cwc", df, "p_time_cwc")

# D6. delta_w (gate change), trial-60 dropped
combined_rows[[length(combined_rows) + 1]] <-
  add_model("m_add_deltaW", BASE_FIXED, "delta_w_cwc", d_now, "delta_w_cwc")

# D7. Between-subject L2: learning-rate level effects
combined_rows[[length(combined_rows) + 1]] <-
  add_model("m_add_L2_btw", BASE_FIXED,
            c("lr_pos_time_btw", "lr_neg_time_btw"), df,
            c("lr_pos_time_btw", "lr_neg_time_btw"))

combined <- do.call(rbind, combined_rows)
combined$q_BH <- p.adjust(combined$p, method = "BH")
write.csv(combined, "output/tables/latent_combined.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("\nCombined model results (p<.10 raw):\n")
sigc <- combined[!is.na(combined$p) & combined$p < 0.10, ]
if (nrow(sigc)) {
  print(sigc[, c("model", "term", "rr", "z", "p", "q_BH", "lrt_p", "vif", "collinear_flag", "n")],
        row.names = FALSE)
}

# ===================================================================
# Step E — Forest plots
# ===================================================================
cat("\n===== Step E: forest plots =====\n")

tryCatch({
  sf <- screening[complete.cases(screening[, c("rr", "rr_lower", "rr_upper")]), ]
  sf$term_lab <- gsub("_cwc$", "", sf$term)
  sf$sig <- ifelse(!is.na(sf$q_BH) & sf$q_BH < 0.05, "q_BH<0.05", "n.s.")
  g1 <- ggplot(sf, aes(x = rr, y = term_lab)) +
    geom_vline(xintercept = 1, linetype = "dashed", color = "grey50") +
    geom_point(aes(color = sig), size = 2.2) +
    geom_errorbarh(aes(xmin = rr_lower, xmax = rr_upper), height = 0.25) +
    scale_color_manual(values = c("q_BH<0.05" = "firebrick", "n.s." = "grey50"),
                       guide = "none") +
    labs(x = "Rate ratio (RR = exp(β), 95% CI)", y = "",
         title = "Blink frequency ~ M3.1 latents (screening, one-at-a-time)",
         subtitle = "Poisson GLMM + offset(log duration); red = q_BH < 0.05") +
    theme_blink
  ggsave("output/figures/latent_screening_forest.pdf", g1, width = 8, height = 6)
  ggsave("output/figures/latent_screening_forest.png", g1, width = 8, height = 6, dpi = 150)
  cat("-> output/figures/latent_screening_forest.pdf/png\n")
}, error = function(e) cat("Screening forest skipped:", conditionMessage(e), "\n"))

tryCatch({
  cf <- combined[complete.cases(combined[, c("rr", "rr_lower", "rr_upper")]), ]
  cf$term_lab <- gsub("_cwc$|_btw$", "", cf$term)
  cf$sig <- ifelse(!is.na(cf$q_BH) & cf$q_BH < 0.05, "q_BH<0.05", "n.s.")
  g2 <- ggplot(cf, aes(x = rr, y = term_lab)) +
    geom_vline(xintercept = 1, linetype = "dashed", color = "grey50") +
    geom_point(aes(color = sig), size = 2.2) +
    geom_errorbarh(aes(xmin = rr_lower, xmax = rr_upper), height = 0.25) +
    facet_wrap(~ model, ncol = 1, scales = "free_y") +
    scale_color_manual(values = c("q_BH<0.05" = "firebrick", "n.s." = "grey50"),
                       guide = "none") +
    labs(x = "Rate ratio (RR = exp(β), 95% CI)", y = "",
         title = "Combined / substitution / between-subject latent models") +
    theme_blink
  ggsave("output/figures/latent_combined_forest.pdf", g2, width = 9, height = 10)
  ggsave("output/figures/latent_combined_forest.png", g2, width = 9, height = 10, dpi = 150)
  cat("-> output/figures/latent_combined_forest.pdf/png\n")
}, error = function(e) cat("Combined forest skipped:", conditionMessage(e), "\n"))

# ===================================================================
# Step F — Sensitivity: NB robustness + S26 exclusion
# ===================================================================
cat("\n===== Step F: sensitivity (NB + S26 exclusion) =====\n")
sens_rows <- list()

# NB robustness: glmer.nb is EXPECTED to fail here — after offset + (1|subject)
# the fb-round-2 blink counts show no overdispersion (theta -> Inf), which is
# exactly why Poisson is the correct family (see 03_trend_glmm.R). We attempt
# each NB fit quietly and keep it only if it converges; failures are expected.
cat("  NB robustness (expected failure: theta -> Inf => Poisson correct):\n")
for (L in ALL_CWC) {
  use_data <- if (L == "delta_w_cwc") d_now else df
  dat_cc <- use_data[complete.cases(use_data[, c("blink_count", "log_duration",
                                                 "trial10", "trial10_sq", "rt_sec_cwc", L)]), ]
  mnb <- suppressWarnings(suppressMessages(
    tryCatch(glmer.nb(as.formula(paste(BASE_FIXED, "+", L, "+ (1 | subject)")),
                      data = dat_cc, control = ctrl_std),
             error = function(e) NULL)
  ))
  if (is.null(mnb)) {
    cat(sprintf("    nb_%-20s -> no convergence (theta -> Inf expected)\n", L))
  } else {
    co <- extract_terms(mnb, "nb_screening", L, family = "NB")
    if (!is.null(co)) {
      co$n <- nrow(dat_cc)
      co$theta <- getME(mnb, "glmer.nb.theta")
      sens_rows[[length(sens_rows) + 1]] <- co
    }
  }
}

# S26 exclusion: refit the w_time model without S26 (zero w variance)
df_noS26 <- subset(df, subject != "S26")
m_w_all <- fit_p(paste(BASE_FIXED, "+ w_time_cwc"), df, label = "w_all_subjects")
m_w_no26 <- fit_p(paste(BASE_FIXED, "+ w_time_cwc"), df_noS26, label = "w_excl_S26")
for (lbl in c("all_subjects", "excl_S26")) {
  m <- if (lbl == "all_subjects") m_w_all else m_w_no26
  co <- extract_terms(m, sprintf("w_%s", lbl), "w_time_cwc")
  if (!is.null(co)) {
    co$n <- if (lbl == "all_subjects") nrow(df) else nrow(df_noS26)
    sens_rows[[length(sens_rows) + 1]] <- co
  }
}

sensitivity <- do.call(rbind, sens_rows)
sensitivity$q_BH <- p.adjust(sensitivity$p, method = "BH")
write.csv(sensitivity, "output/tables/latent_sensitivity.csv", row.names = FALSE, fileEncoding = "UTF-8")
cat("\nNB screening + S26 sensitivity saved -> output/tables/latent_sensitivity.csv\n")

# ---- Console summary ----
cat("\n\n========== 06_latents_glmm.R SUMMARY ==========\n")
cat(sprintf("Sample: %d valid trials, %d subjects (S11, S22-S33); delta_w subset %d\n",
            nrow(df), length(unique(df$subject)), nrow(d_now)))
cat("\nScreening (Poisson, one-at-a-time) — all latents:\n")
print(screening[, c("term", "rr", "z", "p", "q_BH", "lrt_p", "vif", "collinear_flag")],
      row.names = FALSE, digits = 4)
cat("\nCombined models:\n")
print(combined[, c("model", "term", "rr", "z", "p", "q_BH", "lrt_p", "vif")],
      row.names = FALSE, digits = 4)
cat("\nOutputs:\n")
cat("  output/tables/latent_corr_matrix.csv / latent_corr_pairs.csv\n")
cat("  output/tables/latent_vif.csv\n")
cat("  output/tables/latent_screening.csv\n")
cat("  output/tables/latent_combined.csv\n")
cat("  output/tables/latent_sensitivity.csv\n")
cat("  output/figures/latent_corr_heatmap.pdf/png\n")
cat("  output/figures/latent_screening_forest.pdf/png\n")
cat("  output/figures/latent_combined_forest.pdf/png\n")
cat("\n=== 06_latents_glmm.R done ===\n")
