from __future__ import annotations

import argparse
from pathlib import Path

from eyelink_pipeline import PipelineConfig, run_full_pipeline
from eyelink_pipeline.window_analysis import analyze_subject_windows, discover_subjects_from_data, has_completed_window_analysis


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Integrated EyeLink EDF conversion and window timecourse analysis.")
    parser.add_argument("--data-dir", type=Path, default=PipelineConfig().data_dir)
    parser.add_argument("--derivatives-dir", type=Path, default=PipelineConfig().derivatives_dir)
    parser.add_argument("--edfmex-dir", type=Path, default=PipelineConfig().edfmex_dir)
    parser.add_argument("--matlab-workflow-dir", type=Path, default=PipelineConfig().matlab_workflow_dir)
    parser.add_argument("--matlab", default=PipelineConfig().matlab_executable, help="MATLAB executable name or full path.")
    parser.add_argument("--subject", default=None, help="Subject to analyze. Omit with --all-subjects to analyze all exports.")
    parser.add_argument("--all-subjects", action="store_true", help="Analyze all subject folders in derivatives-dir.")
    parser.add_argument("--subjects-from-data", action="store_true", help="Analyze only subjects whose EDF files are present in data-dir.")
    parser.add_argument("--only-missing-analysis", action="store_true", help="Skip subjects that already have complete window analysis outputs.")
    parser.add_argument("--skip-conversion", action="store_true", help="Skip MATLAB EDF conversion and only run Python analysis.")
    parser.add_argument("--first-n-trials", type=int, default=60)
    parser.add_argument("--pre-window-ms", type=int, nargs=2, default=None, metavar=("START", "END"))
    parser.add_argument("--post-window-ms", type=int, nargs=2, default=None, metavar=("START", "END"))
    parser.add_argument("--smooth-trials", type=int, default=9)
    parser.add_argument("--output-dir", type=Path, default=None, help="Only used for a single subject analysis.")
    parser.add_argument('--v3-mat', type=Path, help='V3 behavior MAT for one --subject. All 140 trials.')
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    if not args.all_subjects and not args.subject and not args.subjects_from_data:
        raise SystemExit("Specify --subject S01, --all-subjects, or --subjects-from-data")

    config = PipelineConfig(
        data_dir=args.data_dir,
        derivatives_dir=args.derivatives_dir,
        edfmex_dir=args.edfmex_dir,
        matlab_workflow_dir=args.matlab_workflow_dir,
        matlab_executable=args.matlab,
        first_n_trials=args.first_n_trials,
        pre_window_ms=tuple(args.pre_window_ms) if args.pre_window_ms is not None else None,
        post_window_ms=tuple(args.post_window_ms) if args.post_window_ms is not None else None,
        smooth_trials=args.smooth_trials,
    )

    if args.v3_mat:
        if not args.subject or args.all_subjects or args.subjects_from_data:
            raise SystemExit('V3 needs one --subject per behavior MAT')
        from run_v3 import analyze
        if not args.skip_conversion:
            from eyelink_pipeline.matlab_bridge import run_matlab_conversion
            run_matlab_conversion(data_dir=config.data_dir, edfmex_dir=config.edfmex_dir,
                output_dir=config.derivatives_dir, workflow_dir=config.matlab_workflow_dir,
                matlab_executable=config.matlab_executable, conversion_script=config.conversion_script,
                timeout_sec=None, force_reprocess=True)
        result = analyze(args.derivatives_dir / args.subject, args.v3_mat)
        print(f'V3: {len(result)} trials')
        return

    if args.subject and args.skip_conversion:
        subject_dir = args.derivatives_dir / args.subject
        if args.only_missing_analysis and has_completed_window_analysis(
            subject_dir,
            args.subject,
            config.output_folder_name,
            args.first_n_trials,
        ):
            print(f"[skip] {args.subject}: existing window analysis found")
            return
        result = analyze_subject_windows(
            derivatives_dir=args.derivatives_dir,
            subject=args.subject,
            output_dir=args.output_dir,
            first_n_trials=args.first_n_trials,
            pre_window_ms=tuple(args.pre_window_ms) if args.pre_window_ms is not None else None,
            post_window_ms=tuple(args.post_window_ms) if args.post_window_ms is not None else None,
            smooth_trials=args.smooth_trials,
        )
        print(f"Wrote {result.output_dir}")
        print(f"Metrics: {result.metrics_csv}")
        return

    if args.subjects_from_data:
        subjects = discover_subjects_from_data(args.data_dir)
    elif args.all_subjects:
        subjects = None
    else:
        subjects = [args.subject]

    results = run_full_pipeline(
        config=config,
        subjects=subjects,
        run_conversion=not args.skip_conversion,
        subjects_from_data=False,
        only_missing_analysis=args.only_missing_analysis,
    )
    if not results:
        print("No subjects required analysis.")
        return
    for result in results:
        print(f"[{result.subject}] {result.output_dir}")


if __name__ == "__main__":
    main()


