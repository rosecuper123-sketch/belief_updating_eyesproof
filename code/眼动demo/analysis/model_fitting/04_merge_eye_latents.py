from __future__ import annotations

import argparse
import re
from pathlib import Path

import pandas as pd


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
    parser = argparse.ArgumentParser(description="Merge M3.1 trial latents with second-round EyeLink metrics.")
    parser.add_argument("--latents", required=True, type=Path)
    parser.add_argument("--eye-trials", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    latents = pd.read_csv(args.latents)
    eye = pd.read_csv(args.eye_trials)
    latent_required = {"subject", "trial_in_block", "choice", "reward", "w_time_mean", "unsigned_pe_mean"}
    eye_required = {"subject", "feedback_round", "trial_in_block"}
    if missing := latent_required - set(latents.columns):
        raise ValueError(f"Latent table is missing columns: {sorted(missing)}")
    if missing := eye_required - set(eye.columns):
        raise ValueError(f"Eye table is missing columns: {sorted(missing)}")

    latents = latents.copy()
    eye = eye.loc[pd.to_numeric(eye["feedback_round"], errors="coerce").eq(2)].copy()
    latents["subject_canonical"] = latents["subject"].map(canonical_subject)
    eye["subject_eye_original"] = eye["subject"].astype(str)
    eye["subject_canonical"] = eye["subject"].map(canonical_subject)
    for frame in (latents, eye):
        frame["trial_in_block"] = pd.to_numeric(frame["trial_in_block"], errors="raise").astype(int)

    keys = ["subject_canonical", "trial_in_block"]
    assert_unique(latents, keys, "Latent table")
    assert_unique(eye, keys, "Eye table")
    if not latents.groupby("subject_canonical").size().eq(60).all():
        raise ValueError(f"Latent counts are not 60 per subject: {latents.groupby('subject_canonical').size().to_dict()}")
    eye_counts = eye.groupby("subject_canonical").size()
    expected_subjects = sorted(latents["subject_canonical"].unique())
    observed_counts = eye_counts.reindex(expected_subjects)
    if observed_counts.isna().any() or not observed_counts.eq(60).all():
        raise ValueError(f"Eye counts for fitted subjects are not 60: {observed_counts.to_dict()}")

    latent_payload = latents.drop(columns=["subject"])
    merged = eye.merge(latent_payload, on=keys, how="inner", validate="one_to_one", indicator=True)
    expected_rows = len(latents)
    if len(merged) != expected_rows or not merged["_merge"].eq("both").all():
        raise ValueError(f"Merge produced {len(merged)} rows; expected {expected_rows}")
    merged = merged.drop(columns="_merge").sort_values(keys).reset_index(drop=True)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    merged.to_csv(args.output, index=False, encoding="utf-8-sig")
    qc = pd.DataFrame(
        {
            "subject": expected_subjects,
            "n_merged": [int((merged["subject_canonical"] == s).sum()) for s in expected_subjects],
            "n_excluded_eye_trials": [
                int(pd.to_numeric(merged.loc[merged["subject_canonical"] == s, "exclude_trial"], errors="coerce").fillna(0).astype(bool).sum())
                if "exclude_trial" in merged.columns
                else 0
                for s in expected_subjects
            ],
        }
    )
    qc_path = args.output.with_name(args.output.stem + "_merge_qc.csv")
    qc.to_csv(qc_path, index=False, encoding="utf-8-sig")
    print(f"Saved {len(merged)} merged rows to {args.output}")
    print(qc.to_string(index=False))


if __name__ == "__main__":
    main()

