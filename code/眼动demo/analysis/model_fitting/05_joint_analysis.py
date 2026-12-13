from __future__ import annotations

import argparse
import warnings
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

try:
    import statsmodels.api as sm
    import statsmodels.formula.api as smf
except ImportError as exc:
    raise SystemExit(
        "Missing Python dependency 'statsmodels'. Install requirements.txt with the "
        "same Python interpreter before running this script."
    ) from exc


def within_subject_z(df: pd.DataFrame, column: str) -> pd.Series:
    numeric = pd.to_numeric(df[column], errors="coerce")
    grouped = numeric.groupby(df["subject_canonical"])
    centered = numeric - grouped.transform("mean")
    scale = grouped.transform("std").replace(0, np.nan)
    return centered / scale


def tidy_result(result: object, model_name: str) -> pd.DataFrame:
    params = pd.Series(result.params)
    conf = pd.DataFrame(result.conf_int())
    conf.index = params.index
    return pd.DataFrame(
        {
            "model": model_name,
            "term": params.index,
            "estimate": params.values,
            "se": pd.Series(result.bse, index=params.index).reindex(params.index).values,
            "ci_low": conf.iloc[:, 0].values,
            "ci_high": conf.iloc[:, 1].values,
            "p_value": pd.Series(result.pvalues, index=params.index).reindex(params.index).values,
        }
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Exploratory M3.1 latent-variable and eye-metric models.")
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)

    df = pd.read_csv(args.input)
    required = {
        "subject_canonical", "trial_in_block", "w_time_mean", "unsigned_pe_mean",
        "rt_ms", "feedback_500_1500_corrected_mean", "blink_present",
    }
    if missing := required - set(df.columns):
        raise ValueError(f"Missing required columns: {sorted(missing)}")
    if "exclude_trial" in df.columns:
        include = ~pd.to_numeric(df["exclude_trial"], errors="coerce").fillna(1).astype(bool)
        df = df.loc[include].copy()

    df["log_rt"] = np.log1p(pd.to_numeric(df["rt_ms"], errors="coerce").clip(lower=0))
    source_map = {
        "z_w": "w_time_mean",
        "z_abs_pe": "unsigned_pe_mean",
        "z_trial": "trial_in_block",
        "z_log_rt": "log_rt",
    }
    if "gaze_error_radial_px" in df.columns:
        source_map["z_gaze"] = "gaze_error_radial_px"
    if "trial_valid_ratio" in df.columns:
        source_map["z_valid"] = "trial_valid_ratio"
    for target, source in source_map.items():
        df[target] = within_subject_z(df, source)

    pupil_cols = ["feedback_500_1500_corrected_mean", "subject_canonical", *source_map.keys()]
    pupil = df[pupil_cols].dropna().copy()
    pupil = pupil.rename(columns={"feedback_500_1500_corrected_mean": "pupil"})
    fixed_terms = ["z_w", "z_abs_pe", "z_trial", "z_log_rt"]
    if "z_gaze" in pupil.columns and pupil["z_gaze"].notna().any():
        fixed_terms.append("z_gaze")
    if "z_valid" in pupil.columns and pupil["z_valid"].notna().any():
        fixed_terms.append("z_valid")
    pupil = pupil.dropna(subset=["pupil", "subject_canonical", *fixed_terms])
    pupil_formula = "pupil ~ " + " + ".join(fixed_terms)
    pupil_model = smf.mixedlm(pupil_formula, pupil, groups=pupil["subject_canonical"])
    with warnings.catch_warnings(record=True) as pupil_warnings:
        warnings.simplefilter("always")
        pupil_fit = pupil_model.fit(reml=False, method="lbfgs")
    group_variance = float(np.asarray(pupil_fit.cov_re)[0, 0])
    singular_random_intercept = (not np.isfinite(group_variance)) or group_variance < 1e-8
    if singular_random_intercept:
        pupil_model = smf.gee(
            pupil_formula,
            groups="subject_canonical",
            data=pupil,
            family=sm.families.Gaussian(),
            cov_struct=sm.cov_struct.Exchangeable(),
        )
        pupil_fit = pupil_model.fit()
        pupil_model_name = "pupil_gee_gaussian_fallback"
        pupil_method_note = (
            "MixedLM random-intercept variance was effectively zero; coefficients from that "
            "singular fit were discarded. Reported pupil estimates use subject-clustered "
            "Gaussian GEE with exchangeable working correlation."
        )
    else:
        pupil_model_name = "pupil_mixedlm"
        pupil_method_note = (
            f"Random-intercept MixedLM retained (estimated group variance={group_variance:.6g})."
        )

    blink_terms = ["z_w", "z_abs_pe", "z_trial", "z_log_rt"]
    blink_cols = ["blink_present", "subject_canonical", *blink_terms]
    blink = df[blink_cols].dropna().copy()
    blink["blink_present"] = pd.to_numeric(blink["blink_present"], errors="raise").astype(int)
    blink_model = smf.gee(
        "blink_present ~ " + " + ".join(blink_terms),
        groups="subject_canonical",
        data=blink,
        family=sm.families.Binomial(),
        cov_struct=sm.cov_struct.Exchangeable(),
    )
    blink_fit = blink_model.fit()

    results = pd.concat(
        [tidy_result(pupil_fit, pupil_model_name), tidy_result(blink_fit, "blink_gee_binomial")],
        ignore_index=True,
    )
    results.to_csv(args.output_dir / "exploratory_model_coefficients.csv", index=False, encoding="utf-8-sig")
    (args.output_dir / "pupil_model_summary.txt").write_text(pupil_fit.summary().as_text(), encoding="utf-8")
    (args.output_dir / "pupil_model_method.txt").write_text(pupil_method_note + "\n", encoding="utf-8")
    (args.output_dir / "blink_model_summary.txt").write_text(blink_fit.summary().as_text(), encoding="utf-8")

    fig, axes = plt.subplots(1, 2, figsize=(11, 4.5))
    axes[0].scatter(df["w_time_mean"], df["feedback_500_1500_corrected_mean"], alpha=0.35, s=18)
    axes[0].set(xlabel="M3.1 w_time posterior mean", ylabel="Feedback pupil 500–1500 ms", title="Pupil and strategy gate")
    blink_curve = df.assign(w_bin=pd.qcut(df["w_time_mean"], q=5, duplicates="drop")).groupby("w_bin", observed=True).agg(
        w=("w_time_mean", "mean"), blink=("blink_present", "mean")
    )
    axes[1].plot(blink_curve["w"], blink_curve["blink"], marker="o")
    axes[1].set(xlabel="M3.1 w_time posterior mean", ylabel="Blink probability", title="Blink probability by gate quintile")
    fig.tight_layout()
    fig.savefig(args.output_dir / "eye_latent_overview.png", dpi=180)
    plt.close(fig)

    print(results.to_string(index=False))
    print(pupil_method_note)
    print(f"Outputs saved to {args.output_dir}")


if __name__ == "__main__":
    main()
