from __future__ import annotations

import subprocess
import tempfile
from pathlib import Path


def _matlab_quote(path: Path | str) -> str:
    text = str(path).replace("'", "''")
    return f"'{text}'"


def run_matlab_conversion(
    data_dir: Path,
    edfmex_dir: Path,
    output_dir: Path,
    workflow_dir: Path,
    matlab_executable: str = "matlab",
    conversion_script: str = "run_eyelink_workflow_v5",
    timeout_sec: int | None = None,
    force_reprocess: bool = False,
) -> subprocess.CompletedProcess[str]:
    """Run the MATLAB EDF->MAT/CSV workflow.

    `run_eyelink_workflow_v5` remains the complete converter. The incremental
    wrapper can be selected through `conversion_script`; it only decides which
    EDF files need a fresh conversion.
    """
    data_dir = Path(data_dir)
    edfmex_dir = Path(edfmex_dir)
    output_dir = Path(output_dir)
    workflow_dir = Path(workflow_dir)

    if not data_dir.exists():
        raise FileNotFoundError(f"Data directory not found: {data_dir}")
    if not edfmex_dir.exists():
        raise FileNotFoundError(f"edfmex directory not found: {edfmex_dir}")
    if not workflow_dir.exists():
        raise FileNotFoundError(f"MATLAB workflow directory not found: {workflow_dir}")

    output_dir.mkdir(parents=True, exist_ok=True)
    if conversion_script == "run_eyelink_workflow_incremental":
        command = (
            f"addpath({_matlab_quote(workflow_dir)}); "
            f"{conversion_script}({_matlab_quote(data_dir)}, {_matlab_quote(edfmex_dir)}, "
            f"{_matlab_quote(output_dir)}, {matlab_bool(force_reprocess)});"
        )
    else:
        command = (
            f"addpath({_matlab_quote(workflow_dir)}); "
            f"{conversion_script}({_matlab_quote(data_dir)}, {_matlab_quote(edfmex_dir)}, {_matlab_quote(output_dir)});"
        )

    with tempfile.NamedTemporaryFile("w", suffix=".m", encoding="utf-8", delete=False) as handle:
        script_path = Path(handle.name)
        handle.write("try\n")
        handle.write(f"    {command}\n")
        handle.write("catch ME\n")
        handle.write("    disp(getReport(ME, 'extended'));\n")
        handle.write("    exit(1);\n")
        handle.write("end\n")
        handle.write("exit(0);\n")

    try:
        cmd = [matlab_executable, "-batch", f"run('{script_path.as_posix()}')"]
        return subprocess.run(cmd, text=True, capture_output=True, timeout=timeout_sec, check=True)
    except subprocess.CalledProcessError as exc:
        raise RuntimeError(
            "MATLAB EDF conversion failed.\n"
            f"Command: {' '.join(exc.cmd)}\n"
            f"STDOUT:\n{exc.stdout}\nSTDERR:\n{exc.stderr}"
        ) from exc
    finally:
        try:
            script_path.unlink(missing_ok=True)
        except OSError:
            pass


def matlab_bool(value: bool) -> str:
    return "true" if value else "false"
