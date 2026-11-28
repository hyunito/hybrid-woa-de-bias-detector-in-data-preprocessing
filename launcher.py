import ctypes
import os
import subprocess
import sys
from pathlib import Path


def show_error(message):
    ctypes.windll.user32.MessageBoxW(None, message, "PROBA", 0x10)


def main():
    if getattr(sys, "frozen", False):
        app_root = Path(sys.executable).resolve().parent
    else:
        app_root = Path(__file__).resolve().parent

    python_exe = app_root / "runtime" / "python.exe"
    run_script = app_root / "run.py"
    if not python_exe.is_file() or not run_script.is_file():
        show_error("The PROBA runtime files are missing. Rebuild or re-extract the portable folder.")
        return 1

    local_app_data = Path(os.environ.get("LOCALAPPDATA", Path.home()))
    log_dir = local_app_data / "PROBA" / "logs"
    try:
        log_dir.mkdir(parents=True, exist_ok=True)
        with (log_dir / "proba.log").open("a", encoding="utf-8") as log_file:
            process = subprocess.Popen(
                [str(python_exe), str(run_script)],
                cwd=str(app_root),
                env=os.environ.copy(),
                stdout=log_file,
                stderr=subprocess.STDOUT,
                creationflags=subprocess.CREATE_NO_WINDOW,
            )
            return_code = process.wait()
    except OSError as exc:
        show_error(f"Could not start PROBA:\n{exc}")
        return 1

    if return_code != 0:
        show_error(
            "PROBA stopped unexpectedly. See the log file at:\n"
            f"{log_dir / 'proba.log'}"
        )
    return return_code


if __name__ == "__main__":
    raise SystemExit(main())
