# make_pe_pupil_figure.R — Nature-style 2-panel data figure
# Prediction-error -> pupil coupling: time localization + trial decay
#
# Panel a: uPE -> pupil effect (beta at mean trial) across feedback windows.
#   Shows the effect is localized to the late window and masked in the 2-s mean.
# Panel b: uPE -> pupil coupling slope vs trial (-1/0/+1 SD), per sub-window.
#   Shows monotonic decay of coupling with learning.
#
# Backend: R (ggplot2 + patchwork) — exclusive (nature-figure skill).
# Sources (read-only, no model refit):
#   output/tables/pe_trial_slopes.csv     (slope/se/ci at trial -1/0/+1 SD)
#   output/tables/pe_trial_screening.csv  (interaction beta + q_BH_uPE)
# Output: output/figures/pe_pupil_coupling_nature.{svg,pdf,tiff,png}

.libPaths(c("D:/2026project/dynamic lr in belief updating/眼动demo/analysis/model_fitting/Rlib",
            .libPaths()))

suppressPackageStartupMessages({
  library(ggplot2)
  library(dplyr)
  library(patchwork)
})

ROOT <- "D:/2026project/dynamic lr in belief updating/眼动demo/analysis/pupil_trial_trajectory"
setwd(ROOT)
dir.create("output/figures", showWarnings = FALSE, recursive = TRUE)

# ---- nature contract theme + export helper ----
theme_nature <- function(base_size = 6.5, base_family = "Arial") {
  theme_classic(base_size = base_size, base_family = base_family) +
    theme(
      axis.line        = element_line(linewidth = 0.35, colour = "black"),
      axis.ticks       = element_line(linewidth = 0.35, colour = "black"),
      axis.title       = element_text(size = base_size),
      axis.text        = element_text(size = base_size - 0.5),
      legend.title     = element_text(size = base_size - 0.3),
      legend.text      = element_text(size = base_size - 0.7),
      strip.text       = element_text(size = base_size - 0.3, face = "bold"),
      plot.title       = element_text(size = base_size + 0.5, face = "bold"),
      plot.tag         = element_text(size = 8, face = "bold"),
      plot.caption     = element_text(size = 6.0, hjust = 0),
      panel.grid       = element_blank()
    )
}

save_pub_r <- function(plot, filename, width_mm = 183, height_mm = 92, dpi = 600) {
  w <- width_mm / 25.4
  h <- height_mm / 25.4
  if (requireNamespace("svglite", quietly = TRUE)) {
    svglite::svglite(paste0(filename, ".svg"), width = w, height = h)
  } else {
    grDevices::svg(paste0(filename, ".svg"), width = w, height = h, family = "Arial")
  }
  print(plot); dev.off()
  grDevices::cairo_pdf(paste0(filename, ".pdf"), width = w, height = h, family = "Arial")
  print(plot); dev.off()
  ragg::agg_tiff(paste0(filename, ".tiff"), width = w, height = h, units = "in", res = dpi)
  print(plot); dev.off()
  ragg::agg_png(paste0(filename, ".png"), width = w, height = h, units = "in", res = 300)
  print(plot); dev.off()
}

# ---- palette (one neutral family + one signal family) ----
blue   <- "#3182BD"   # hero: late window
gmid   <- "#767676"   # neutral mid
glight <- "#B8B8B8"   # neutral light
gdark  <- "#272727"   # neutral dark / text

# ---- read source tables ----
slopes <- read.csv("output/tables/pe_trial_slopes.csv", stringsAsFactors = FALSE)
screen <- read.csv("output/tables/pe_trial_screening.csv", stringsAsFactors = FALSE)
slopes <- subset(slopes, pe == "unsigned_pe_cwc")
screen <- subset(screen, pe == "unsigned_pe_cwc")

win_lab <- c(
  fb_early = "FB early (0\u2013500 ms)",
  fb_mid   = "FB mid (500\u20131500 ms)",
  fb_late  = "FB late (1500\u20132000 ms)",
  feedback = "Feedback (0\u20132000 ms)"
)
slopes$win <- factor(win_lab[slopes$window],
                     levels = unname(win_lab[c("feedback", "fb_early", "fb_mid", "fb_late")]))

fmt_p <- function(p) ifelse(p < 0.001, "<.001", sprintf("%.3f", p))

# =====================================================================
# Panel a — time localization: uPE effect (at mean trial) per window
# =====================================================================
main <- subset(slopes, trial_pos == 0)
main$col   <- ifelse(main$window == "fb_late", blue, gmid)
main$fill  <- ifelse(main$window == "fb_late", blue, "white")
main$shape <- ifelse(main$window == "feedback", 21, 16)   # 2-s mean = open point
main$lab   <- paste0("\u03b2 ", sprintf("%.1f", main$slope),
                     " (p=", fmt_p(main$p), ")")

p_a <- ggplot(main, aes(x = slope, y = win)) +
  geom_vline(xintercept = 0, linetype = "dashed", colour = gmid, linewidth = 0.35) +
  geom_errorbar(aes(xmin = ci_low, xmax = ci_high, colour = col),
                width = 0, linewidth = 0.8) +
  geom_point(aes(colour = col, fill = fill, shape = shape),
             size = 2.2, stroke = 0.5) +
  geom_text(aes(x = ci_high, label = lab), hjust = 0, nudge_x = 5,
            size = 2.1, colour = gdark, family = "Arial") +
  scale_colour_identity() +
  scale_fill_identity() +
  scale_shape_identity() +
  scale_x_continuous(name = "Unsigned PE \u2192 pupil effect  (a.u. per 1 SD uPE)",
                     limits = c(-90, 190), breaks = seq(-50, 150, 50)) +
  labs(y = NULL, title = "Time localization of the PE\u2013pupil effect") +
  theme_nature()

# =====================================================================
# Panel b — trial decay: coupling slope vs trial, per sub-window
# =====================================================================
sub <- subset(slopes, window != "feedback")
sub$win2 <- factor(win_lab[sub$window],
                   levels = unname(win_lab[c("fb_early", "fb_mid", "fb_late")]))
sub$lcol <- ifelse(sub$window == "fb_late", blue,
                   ifelse(sub$window == "fb_mid", gmid, glight))
sub$lwd  <- ifelse(sub$window == "fb_late", 0.9, 0.5)

lab_end <- sub %>% filter(trial_pos == 1) %>%
  mutate(lab = c(fb_early = "early", fb_mid = "mid", fb_late = "late")[window])

p_b <- ggplot(sub, aes(x = trial_pos, y = slope, group = win2)) +
  geom_hline(yintercept = 0, linetype = "dashed", colour = gmid, linewidth = 0.35) +
  geom_line(aes(colour = lcol, linewidth = lwd)) +
  geom_errorbar(aes(ymin = ci_low, ymax = ci_high, colour = lcol),
                width = 0.06, linewidth = 0.5) +
  geom_point(aes(colour = lcol), size = 2.0) +
  geom_text(data = lab_end, aes(x = trial_pos + 0.06, y = slope, label = lab,
                                colour = lcol), hjust = 0, size = 2.2, family = "Arial") +
  scale_colour_identity() +
  scale_linewidth_identity() +
  scale_x_continuous(name = "Trial (centered)",
                     breaks = c(-1, 0, 1),
                     labels = c("\u22121 SD\n(early)", "Mean", "+1 SD\n(late)"),
                     limits = c(-1.35, 1.6)) +
  labs(y = "PE \u2192 pupil coupling slope  (a.u. per 1 SD uPE)",
       title = "Coupling decays across trials") +
  theme_nature()

# =====================================================================
# Compose + export
# =====================================================================
cap <- paste0(
  "a: unsigned-PE \u2192 pupil effect (\u03b2 \u00b1 95% CI) at mean trial, by feedback window; ",
  "localized to the late window and masked in the 2-s mean.  ",
  "b: coupling slope (\u00b1 95% CI) vs trial (1 SD \u2248 17 trials).  ",
  "uPE\u00d7trial interaction: fb_early \u03b2=\u22122.21 (q_BH=.033, FDR-corrected), ",
  "fb_mid \u03b2=\u22122.98, fb_late \u03b2=\u22123.11 (p=.083).")

fig <- (p_a | p_b) + plot_annotation(tag_levels = "a", caption = cap) & theme_nature()
save_pub_r(fig, "output/figures/pe_pupil_coupling_nature",
           width_mm = 183, height_mm = 92, dpi = 600)

cat("Panel a (uPE effect at mean trial):\n")
print(main[, c("window", "slope", "ci_low", "ci_high", "p")], row.names = FALSE, digits = 3)
cat("\nPanel b interaction terms:\n")
print(screen[match(c("fb_early", "fb_mid", "fb_late"), screen$window),
             c("window", "int_beta", "int_p", "q_BH_uPE")], row.names = FALSE, digits = 4)
cat("\n-> output/figures/pe_pupil_coupling_nature.{svg,pdf,tiff,png}\n")
cat("=== make_pe_pupil_figure.R done ===\n")
