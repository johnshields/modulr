"""Stdout protocol consumed by Swift PythonRunner streaming mode.
PROGRESS i/n filename, DONE, ERROR x — see Modulr/Audio/Analysis/PythonRunner.swift onLine.
"""
import json


def log(msg: str) -> None:
    print(msg, flush=True)


def log_progress(idx: int, total: int, name: str) -> None:
    log(f"PROGRESS: {idx}/{total} {name}")


def log_error(msg: str) -> None:
    log(f"ERROR: {msg}")


def log_done() -> None:
    log("DONE")


def log_batch(paths, handler, **kwargs) -> None:
    """TOTAL, then handler(path, idx=i, total=n, **kwargs) per path, then DONE."""
    log(f"TOTAL: {len(paths)}")
    for i, path in enumerate(paths, 1):
        handler(path, idx=i, total=len(paths), **kwargs)
    log_done()


def emit(marker: str, payload) -> None:
    log(marker + json.dumps(payload))


def load_request(path: str, marker: str):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError) as exc:
        emit(marker, {"error": f"bad request file: {exc}"})
        return None
