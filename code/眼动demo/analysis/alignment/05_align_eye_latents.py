from __future__ import annotations

import argparse
import re
from pathlib import Path

import pandas as pd

from config import ALIGNMENT_ROOT


def canonical_subject(value: object) -> str:
    match = re.search(r"S(?:UB)?\s*0*(\d+)", str(value), flags=re.IGNORECASE)
    if not match:
        raise ValueError(f"Cannot parse subject ID from {value!r}")
    return f"S{int(match.group(1))}"


def assert_unique(df: pd.DataFrame, keys: list[str], label: str) -> None:
    duplicated = df.duplicated(keys, keep=False)
    if duplicated.any():
        examples = df.loc[duplicated, keys].head(10).to_dict(orient="records")
        raise ValueError(f"{label} contains duplicate keys: {examples}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Align model latents with eye-tracking windows.")
    parser.add_argument("--latents", type=Path, default=ALIGNMENT_ROOT / "derived" / "alignment_trial_latents.csv")
    parser.add_argument("--eye-dir", type=Path, default=ALIGNMENT_ROOT / "aligned")
    parser.add_argument("--output", type=Path, default=ALIGNMENT_ROOT / "aligned" / "aligned_eye_latents.csv")
    parser.add_argument("--qc-output", type=Path, default=ALIGNMENT_ROOT / "aligned" / "alignment_qc.csv")
    args = parser.parse_args()

    if not args.latents.exists():
        raise FileNotFoundError(f"Latent file not found: {args.latents}")

    latents = pd.read_csv(args.latents)
    latent_required = {"subject", "trial_in_block", "choice", "reward", "w_time_mean", "unsigned_pe_mean"}
    if missing := latent_required - set(latents.columns):
        raise ValueError(f"Latent table missing columns: {sorted(missing)}")

    latents = latents.copy()
    latents["subject_canonical"] = latents["subject"].map(canonical_subject)
    latents["trial_in_block"] = pd.to_numeric(latents["trial_in_block"], errors="raise").astype(int)

    eye_files = {f.stem.replace("_eye_windows_new", "_eye_windows"): f for f in args.eye_dir.glob("*_eye_windows.csv")}
    for f in args.eye_dir.glob("*_eye_windows_new.csv"):
        eye_files[f.stem.replace("_eye_windows_new", "_eye_windows")] = f
    if not eye_files:
        raise FileNotFoundError(f"No eye window files found in {args.eye_dir}")
    eye_parts = []
    for key in sorted(eye_files):
        f = eye_files[key]
        df = pd.read_csv(f)
        if "feedback_round" in df.columns:
            df = df[df["feedback_round"] == 2].copy()
        df = df.drop_duplicates(subset=["subject", "trial_in_block"], keep="first")
        df["subject_canonical"] = df["subject"].map(canonical_subject)
        df["trial_in_block"] = pd.to_numeric(df["trial_in_block"], errors="raise").astype(int)
        eye_parts.append(df)
    eye = pd.concat(eye_parts, ignore_index=True)

    latent_keys = ["subject_canonical", "trial_in_block"]
    eye_keys = ["subject_canonical", "trial_in_block"]
    assert_unique(latents, latent_keys, "Latent table")
    assert_unique(eye, eye_keys, "Eye table")

    if not latents.groupby("subject_canonical").size().eq(60).all():
        raise ValueError(f"Latent counts are not 60 per subject: {latents.groupby('subject_canonical').size().to_dict()}")
    eye_counts = eye.groupby("subject_canonical").size()
    expected_subjects = sorted(latents["subject_canonical"].unique())
    observed_counts = eye_counts.reindex(expected_subjects)
    subjects_no_eye = [s for s in expected_subjects if pd.isna(observed_counts.get(s))]
    if subjects_no_eye:
        print(f"Note: Subjects in latents but NOT in eye data: {subjects_no_eye}")
        print(f"These subjects will be excluded from the aligned output.")
    subjects_bad_count = [s for s in expected_subjects if not pd.isna(observed_counts.get(s)) and observed_counts[s] != 60]
    if subjects_bad_count:
        raise ValueError(f"Eye counts for fitted subjects are not 60: {observed_counts.to_dict()}")

    common_subjects = sorted(set(latents["subject_canonical"]) & set(eye["subject_canonical"]))
    latents_sub = latents[latents["subject_canonical"].isin(common_subjects)].copy()
    eye_sub = eye[eye["subject_canonical"].isin(common_subjects)].copy()
    latent_payload = latents_sub.drop(columns=["subject"], errors="ignore")
    merged = eye_sub.merge(latent_payload, on=latent_keys, how="inner", validate="one_to_one", indicator=True)
    expected_rows = len(latents_sub)
    if len(merged) != expected_rows or not merged["_merge"].eq("both").all():
        raise ValueError(f"Merge produced {len(merged)} rows; expected {expected_rows}")
    print(f"Aligned subjects: {common_subjects}")
    merged = merged.drop(columns="_merge").sort_values(latent_keys).reset_index(drop=True)
    merged = merged.drop(columns=["subject_canonical"], errors="ignore")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = args.output.with_suffix(".tmp")
    merged.to_csv(tmp_out, index=False, encoding="utf-8-sig")
    try:
        tmp_out.replace(args.output)
    except PermissionError:
        new_out = args.output.with_stem(args.output.stem + "_new")
        tmp_out.replace(new_out)
        args.output = new_out

    if "trial_valid" not in merged.columns:
        merged["trial_valid"] = True
    if "baseline_valid" not in merged.columns:
        merged["baseline_valid"] = True
    if "decision_valid" not in merged.columns:
        merged["decision_valid"] = True
    if "feedback_valid" not in merged.columns:
        merged["feedback_valid"] = True

    qc = pd.DataFrame({
        "subject": common_subjects,
        "n_trials": [int((merged["subject"] == s).sum()) for s in common_subjects],
        "n_valid_trials": [
            int(merged.loc[merged["subject"] == s, "trial_valid"].sum())
            for s in common_subjects
        ],
        "valid_trial_ratio": [
            round(float(merged.loc[merged["subject"] == s, "trial_valid"].mean()), 4)
            for s in common_subjects
        ],
        "n_excluded": [
            int((~merged.loc[merged["subject"] == s, "trial_valid"]).sum())
            for s in common_subjects
        ],
    })
    tmp_qc = args.qc_output.with_suffix(".tmp")
    qc.to_csv(tmp_qc, index=False, encoding="utf-8-sig")
    try:
        tmp_qc.replace(args.qc_output)
    except PermissionError:
        new_qc = args.qc_output.with_stem(args.qc_output.stem + "_new")
        tmp_qc.replace(new_qc)

    print(f"Aligned {len(merged)} rows saved to {args.output}")
    print(f"QC saved to {args.qc_output}")
    print(qc.to_string(index=False))


if __name__ == "__main__":
    main()
