"""Audit pilot betting trajectories from the original behavior MAT files.

Run with --behavior-dir, --qc-manifest and --published-trials pointing to the
private source data. Only aggregate outputs are written to --output-dir.
"""
from __future__ import annotations

import argparse
import csv
import itertools
import json
import re
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.io import loadmat


def subject_id(value: str) -> str:
    match = re.search(r"S(?:UB)?\s*0*(\d+)", value, re.I)
    if not match:
        raise ValueError(f"Unrecognized subject ID: {value}")
    return f"S{int(match.group(1))}"


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def exact_sign_flip(deltas: np.ndarray) -> float:
    observed = abs(float(deltas.mean()))
    null = [abs(float(np.mean(deltas * signs))) for signs in itertools.product((-1, 1), repeat=len(deltas))]
    return sum(x >= observed - 1e-12 for x in null) / len(null)


def summarize(choices: np.ndarray) -> dict:
    # subjects x 60 trials; tests use subjects, never pooled trials, as units.
    early = choices[:, :20].mean(axis=1)
    late = choices[:, 40:].mean(axis=1)
    delta = late - early
    rng = np.random.default_rng(20261216)
    boot = delta[rng.integers(0, len(delta), size=(20000, len(delta)))].mean(axis=1)
    return {
        "n_subjects": int(len(choices)),
        "n_trials_per_subject": 60,
        "early_1_20": float(early.mean()),
        "late_41_60": float(late.mean()),
        "late_minus_early": float(delta.mean()),
        "n_positive": int((delta > 0).sum()),
        "n_negative": int((delta < 0).sum()),
        "n_zero": int((delta == 0).sum()),
        "mean_delta_bootstrap_95pct": [float(x) for x in np.quantile(boot, [0.025, 0.975])],
        "two_sided_exact_sign_flip_p": exact_sign_flip(delta),
        "ten_trial_rates": [float(x) for x in choices.reshape(len(choices), 6, 10).mean(axis=(0, 2))],
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--behavior-dir", required=True, type=Path)
    parser.add_argument("--qc-manifest", required=True, type=Path)
    parser.add_argument("--published-trials", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--aggregate-dir", type=Path, help="Directory for deidentified group CSV; defaults to output-dir")
    args = parser.parse_args()

    qc = read_csv(args.qc_manifest)
    selected = {subject_id(r["subject"]): r["decision"] for r in qc if r["decision"] in ("include_primary", "include_caution")}
    if len(selected) != 7 or list(selected.values()).count("include_primary") != 4:
        raise ValueError("QC roster differs from audited 7-person snapshot; review before reanalysis")
    published = {(subject_id(r["subject"]), int(r["trial_in_block"])): r for r in read_csv(args.published_trials)}
    files = {}
    for path in args.behavior_dir.glob("*.mat"):
        sid = subject_id(path.name)
        if sid in files:
            raise ValueError(f"Duplicate behavior file for {sid}")
        files[sid] = path

    first, second, groups = [], [], []
    for sid in sorted(selected, key=lambda s: int(s[1:])):
        if sid not in files:
            raise ValueError(f"Missing behavior file for {sid}")
        mat = loadmat(files[sid])
        rounds = []
        for key in ("haveres1", "haveres2"):
            data = np.asarray(mat[key], dtype=float)
            if data.shape != (60, 4):
                raise ValueError(f"{sid} {key}: expected 60 x 4, got {data.shape}")
            choice = data[:, 0]
            if not np.isin(choice, [0, 1]).all():
                raise ValueError(f"{sid} {key}: nonbinary choice")
            rounds.append(choice)
        for trial, choice in enumerate(rounds[1], 1):
            row = published.get((sid, trial))
            if row is None or int(row["choice"]) != int(choice):
                raise ValueError(f"Published CSV and original MAT disagree for {sid}, trial {trial}")
        first.append(rounds[0]); second.append(rounds[1]); groups.append(selected[sid])

    first, second = np.array(first), np.array(second)
    primary = np.array([g == "include_primary" for g in groups])
    results = {
        "source_check": "420 of 420 second-round choices matched original MAT files",
        "qc_rule": "include_primary or include_caution; seven complete 60-trial pairs",
        "round_1": summarize(first),
        "round_2": summarize(second),
        "round_2_primary_only": summarize(second[primary]),
        "round_2_caution_only": summarize(second[~primary]),
        "round_2_minus_round_1_overall": float(second.mean() - first.mean()),
    }
    args.output_dir.mkdir(parents=True, exist_ok=True)
    aggregate_dir = args.aggregate_dir or args.output_dir
    aggregate_dir.mkdir(parents=True, exist_ok=True)
    (args.output_dir / "bet_trajectory_summary.json").write_text(json.dumps(results, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    with (aggregate_dir / "bet_trajectory_aggregate.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=["round", "trial_start", "trial_end", "n_subjects", "n_choices", "bet_rate"])
        writer.writeheader()
        for round_name, matrix in (("round_1", first), ("round_2", second)):
            for idx in range(6):
                values = matrix[:, idx * 10:(idx + 1) * 10]
                writer.writerow(dict(round=round_name, trial_start=idx * 10 + 1, trial_end=(idx + 1) * 10,
                                     n_subjects=len(matrix), n_choices=values.size, bet_rate=f"{values.mean():.6f}"))

    fig, axes = plt.subplots(1, 2, figsize=(10, 4), sharey=True, constrained_layout=True)
    x = np.arange(5.5, 60, 10)
    for ax, title, matrix in zip(axes, ("Round 1: 70% outcomes", "Round 2: 30% prior / 60% outcomes"), (first, second)):
        ax.plot(x, matrix.reshape(len(matrix), 6, 10).mean(axis=(0, 2)), "o-", color="#164b79", lw=2.3, label="Group mean")
        ax.set(title=title, xlabel="Trial in feedback block", ylim=(-0.03, 1.03), xlim=(0, 61))
        ax.grid(alpha=0.2)
    axes[0].set_ylabel("Betting probability (choice = 1)")
    axes[1].legend(frameon=False)
    fig.savefig(args.output_dir / "bet_trajectory.png", dpi=180)
    plt.close(fig)

    # Dedicated second-round time series: raw group rate at each trial and
    # a centered 9-trial moving average for visual guidance only.
    per_trial = second.mean(axis=0)
    window = 9
    smooth = np.array([per_trial[max(0, i - window // 2):min(60, i + window // 2 + 1)].mean() for i in range(60)])
    with (aggregate_dir / "round2_betting_per_trial.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=["trial_in_block", "n_subjects", "n_bets", "bet_rate", "centered_9_trial_average"])
        writer.writeheader()
        for i, (rate, average) in enumerate(zip(per_trial, smooth), 1):
            writer.writerow(dict(trial_in_block=i, n_subjects=len(second), n_bets=int(second[:, i - 1].sum()),
                                 bet_rate=f"{rate:.6f}", centered_9_trial_average=f"{average:.6f}"))
    fig, ax = plt.subplots(figsize=(10, 4.8), constrained_layout=True)
    trials = np.arange(1, 61)
    ax.plot(trials, per_trial, color="#9bb2c5", lw=1, marker=".", ms=4, alpha=0.75, label="Observed rate per trial (7 people)")
    ax.plot(trials, smooth, color="#164b79", lw=2.5, label="Centered 9-trial moving average")
    for edge in (20.5, 40.5):
        ax.axvline(edge, color="0.75", lw=0.8, ls="--")
    ax.set(xlabel="Trial in second feedback round", ylabel="Betting rate", xlim=(1, 60), ylim=(-0.03, 1.03),
           title="Pilot betting trajectory: second feedback round")
    ax.grid(alpha=0.2)
    ax.legend(frameon=False, loc="upper left")
    fig.savefig(args.output_dir / "round2_betting_timeseries.png", dpi=200)
    fig.savefig(args.output_dir / "round2_betting_timeseries.svg")
    plt.close(fig)
    print(json.dumps(results, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
