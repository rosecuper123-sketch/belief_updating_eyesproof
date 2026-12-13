"""
Dual-axis figure: valence (Win-Loss) difference across trials for pupil and blink.

Core conclusion: In the feedback-mid window (500-1500 ms), the Win-Loss
difference follows mirror-opposite nonlinear trajectories across trials —
pupil shows a U-shape (trough at mid-experiment, loss-dominant), blink shows an
inverted-U (peak at mid-experiment, win-dominant).

Data: quadratic interaction coefficients from the LMMs
  pupil (fb_mid, Q_quad):  Win-Loss = b0 + b1*trial10 + b2*trial10^2
    b0=-23.502, b1=-0.883, b2= 5.901  (interaction p=.040)
  blink (fb_mid, Q_quad):  Win-Loss = b0 + b1*trial10 + b2*trial10^2
    b0=  2.771, b1= 0.621, b2=-1.073  (interaction p=.022)
  trial10 = trial_cwc/10; -1/0/+1 SD = -1.728/0/+1.728.

Output: SVG (editable) + PDF + PNG in output/figures/.
"""

import numpy as np
import matplotlib as mpl
import matplotlib.pyplot as plt

mpl.rcParams.update({
    "font.family": "sans-serif",
    "font.sans-serif": ["Arial", "Helvetica", "DejaVu Sans", "sans-serif"],
    "svg.fonttype": "none",     # editable text in SVG
    "pdf.fonttype": 42,         # editable TrueType text in PDF
    "font.size": 7,
    "axes.spines.right": False,
    "axes.spines.top": False,
    "axes.linewidth": 0.8,
    "legend.frameon": False,
})

# ---- Model coefficients (fb_mid Q_quad) ----
PUPIL = dict(b0=-23.502, b1=-0.883, b2=5.901, label="Pupil (Win−Loss)", color="#3B7DD8")
BLINK = dict(b0=2.771,  b1=0.621,  b2=-1.073, label="Blink (Win−Loss)", color="#D8553B")

TRIAL_SD10 = 1.728       # 1 SD of trial10
MEAN_TRIAL = 30.5        # mean of trial_in_block (1-60)

# ---- Reconstruct continuous curves over trial 1-60 ----
trial = np.linspace(1, 60, 300)
trial10 = (trial - MEAN_TRIAL) / 10.0

def winloss(coef, t10):
    return coef["b0"] + coef["b1"] * t10 + coef["b2"] * t10 ** 2

# Draw only within ±1 SD (data-supported range); mask quadratic extrapolation.
in_range = np.abs(trial10) <= TRIAL_SD10
pupil_y = np.where(in_range, winloss(PUPIL, trial10), np.nan)
blink_y = np.where(in_range, winloss(BLINK, trial10), np.nan)

# Simple-slope anchor points at -1/0/+1 SD
sd_trials = MEAN_TRIAL + np.array([-TRIAL_SD10, 0, TRIAL_SD10]) * 10
pupil_pts = winloss(PUPIL, np.array([-TRIAL_SD10, 0, TRIAL_SD10]))
blink_pts = winloss(BLINK, np.array([-TRIAL_SD10, 0, TRIAL_SD10]))

# ---- Figure ----
fig, ax1 = plt.subplots(figsize=(4.6, 3.4))

ax1.plot(trial, pupil_y, color=PUPIL["color"], lw=1.4, zorder=3)
ax1.plot(sd_trials, pupil_pts, "o", ms=4, color=PUPIL["color"], mec="white", mew=0.6, zorder=4)
ax1.axhline(0, color="0.65", lw=0.8, ls="--", zorder=1)
ax1.set_xlabel("Trial in block")
ax1.set_ylabel("Pupil Win−Loss (a.u.)", color=PUPIL["color"])
ax1.tick_params(axis="y", labelcolor=PUPIL["color"])
ax1.set_ylim(-30, 12)

ax2 = ax1.twinx()
ax2.plot(trial, blink_y, color=BLINK["color"], lw=1.4, zorder=3)
ax2.plot(sd_trials, blink_pts, "s", ms=4, color=BLINK["color"], mec="white", mew=0.6, zorder=4)
ax2.set_ylabel("Blink Win−Loss (blinks / 30 s)", color=BLINK["color"])
ax2.tick_params(axis="y", labelcolor=BLINK["color"])
ax2.set_ylim(-5, 5)
ax2.spines["right"].set_visible(True)   # twin axis spine for the right y-axis

# ±1 SD boundary markers (curves are fitted only within this range)
for ax in (ax1, ax2):
    ax.axvline(MEAN_TRIAL - TRIAL_SD10 * 10, color="0.75", lw=0.7, ls=":")
    ax.axvline(MEAN_TRIAL + TRIAL_SD10 * 10, color="0.75", lw=0.7, ls=":")

# Direct labels at the mid-experiment extremum
ax1.annotate("Pupil: loss-dominant\nmid-experiment", xy=(30, pupil_pts[1]),
             xytext=(30, pupil_pts[1] - 3), ha="center", fontsize=6.5,
             color=PUPIL["color"], arrowprops=dict(arrowstyle="-", color=PUPIL["color"], lw=0.6))
ax2.annotate("Blink: win-dominant\nmid-experiment", xy=(30, blink_pts[1]),
             xytext=(30, blink_pts[1] + 1.6), ha="center", fontsize=6.5,
             color=BLINK["color"], arrowprops=dict(arrowstyle="-", color=BLINK["color"], lw=0.6))

# Statistics annotation
ax1.text(0.02, 0.98,
         "feedback mid (500–1500 ms)\n"
         "pupil quadratic β = 5.90, p = .040\n"
         "blink quadratic β = −1.07, p = .022\n"
         "curves fitted within ±1 SD (dotted lines)",
         transform=ax1.transAxes, va="top", ha="left", fontsize=6)

fig.tight_layout()

for ext, dpi in [("svg", None), ("pdf", None), ("png", 600)]:
    path = f"output/figures/valence_trajectory_dual_axis.{ext}"
    fig.savefig(path, bbox_inches="tight", dpi=dpi)
    print("->", path)

print("Peak/trough values:", "pupil", pupil_pts, "blink", blink_pts)
