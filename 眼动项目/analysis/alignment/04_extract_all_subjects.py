from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

import pandas as pd

from config import ALIGNMENT_ROOT


def qc_summary(output_dir: Path) -> pd.DataFrame:
    eye_files = sorted(output_dir.glob("*_eye_windows.csv"))
    new_files = sorted(output_dir.glob("*_eye_windows_new.csv"))
    all_files = {f.stem.replace("_eye_windows_new", "_eye_windows"): f for f in eye_files}
    for f in new_files:
        key = f.stem.replace("_eye_windows_new", "_eye_windows")
        all_files[key] = f
    if not all_files:
        print("No eye window files found for QC summary")
        return pd.DataFrame()

    records = []
    for key in sorted(all_files):
        f = all_files[key]
        df = pd.read_csv(f)
        n_total = len(df)
        for col in ["baseline_valid", "decision_valid", "feedback_valid", "trial_valid"]:
            if col not in df.columns:
                df[col] = False
        n_bl = int(df["baseline_valid"].sum())
        n_dec = int(df["decision_valid"].sum())
        n_fb = int(df["feedback_valid"].sum())
        n_all = int(df["trial_valid"].sum())
        subject = df["subject"].iloc[0]
        records.append({
            "subject": subject,
            "n_trials": n_total,
            "baseline_valid": n_bl,
            "baseline_valid_ratio": round(n_bl / n_total, 4) if n_total else 0,
            "decision_valid": n_dec,
            "decision_valid_ratio": round(n_dec / n_total, 4) if n_total else 0,
            "feedback_valid": n_fb,
            "feedback_valid_ratio": round(n_fb / n_total, 4) if n_total else 0,
            "trial_valid": n_all,
            "trial_valid_ratio": round(n_all / n_total, 4) if n_total else 0,
        })

    summary = pd.DataFrame(records)
    summary = summary.drop_duplicates(subset="subject", keep="last")
    qc_file = output_dir / "eye_window_qc_summary.csv"
    summary.to_csv(qc_file, index=False, encoding="utf-8-sig")
    print(f"\nQC summary saved: {qc_file}")
    print(summary.to_string(index=False))
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description="Run 04_extract_eye_windows for all subjects in the manifest.")
    parser.add_argument("--manifest", type=Path, default=ALIGNMENT_ROOT.parent / "data_valid" / "data_valid_manifest_temp.csv")
    parser.add_argument("--include-caution", action="store_true", help="Also process subjects with include_caution decision")
    parser.add_argument("--derivatives-dir", type=Path, default=ALIGNMENT_ROOT.parent / "derivatives")
    parser.add_argument("--output-dir", type=Path, default=ALIGNMENT_ROOT / "aligned")
    parser.add_argument("--python", default=sys.executable, help="Python interpreter")
    args = parser.parse_args()

    if not args.manifest.exists():
        raise FileNotFoundError(f"Manifest not found: {args.manifest}")

    manifest = pd.read_csv(args.manifest)
    valid_decisions = ["include_primary"]
    if args.include_caution:
        valid_decisions.append("include_caution")
    subjects = manifest.loc[manifest["decision"].isin(valid_decisions), "subject"].tolist()

    if not subjects:
        print("No subjects to process")
        return

    for subject in subjects:
        print(f"\n=== {subject} ===")
        cmd = [
            args.python,
            str(ALIGNMENT_ROOT / "04_extract_eye_windows.py"),
            "--subject", subject,
            "--derivatives-dir", str(args.derivatives_dir),
            "--output-dir", str(args.output_dir),
        ]
        result = subprocess.run(cmd, capture_output=True, text=True)
        print(result.stdout)
        if result.returncode != 0:
            print(f"[ERROR] {subject}: {result.stderr.strip()}")

    print("\n===== QC SUMMARY =====")
    qc_summary(args.output_dir)


if __name__ == "__main__":
    main()
