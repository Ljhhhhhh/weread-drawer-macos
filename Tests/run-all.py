#!/usr/bin/env python3
"""Unified test runner for WeReadDrawer macOS (regression + P0/P1/P2)."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

TESTS_DIR = Path(__file__).resolve().parent
ROOT = TESTS_DIR.parent

REGRESSION_SCRIPTS = [
    ("regression_corners", TESTS_DIR / "check-corners.py"),
    ("regression_height", TESTS_DIR / "check-height.py"),
    ("regression_multiscreen", TESTS_DIR / "check-multiscreen.py"),
]

LIVE_SCRIPTS = [
    ("live_catalog", TESTS_DIR / "check-catalog.py"),
]

PHASE_SCRIPTS = {
    "p0": ("phase_p0", TESTS_DIR / "check-p0.py"),
    "p1": ("phase_p1", TESTS_DIR / "check-p1.py"),
    "p2": ("phase_p2", TESTS_DIR / "check-p2.py"),
    "ui": ("phase_ui", TESTS_DIR / "check-ui.py"),
}


def run_script(name: str, path: Path, extra_args: list[str] | None = None, timeout: int = 120) -> dict:
    start = time.monotonic()
    cmd = [sys.executable, str(path), *(extra_args or [])]
    try:
        proc = subprocess.run(cmd, cwd=str(ROOT), capture_output=True, text=True, timeout=timeout)
        elapsed = round(time.monotonic() - start, 2)
        payload = None
        if extra_args and "--json" in extra_args and proc.stdout.strip().startswith("{"):
            try:
                payload = json.loads(proc.stdout)
            except json.JSONDecodeError:
                payload = None
        return {
            "name": name,
            "script": str(path.relative_to(ROOT)),
            "passed": proc.returncode == 0,
            "returncode": proc.returncode,
            "elapsed_sec": elapsed,
            "details": payload,
            "stdout": proc.stdout.strip() if payload is None else "",
            "stderr": proc.stderr.strip(),
        }
    except subprocess.TimeoutExpired:
        return {
            "name": name,
            "script": str(path.relative_to(ROOT)),
            "passed": False,
            "returncode": -1,
            "elapsed_sec": round(time.monotonic() - start, 2),
            "details": None,
            "stdout": "",
            "stderr": f"Timed out after {timeout}s",
        }


def main() -> int:
    parser = argparse.ArgumentParser(description="Run WeReadDrawer automated test suites.")
    parser.add_argument(
        "--phase",
        choices=["regression", "p0", "p1", "p2", "ui", "all"],
        default="all",
        help="Which phase(s) to execute (default: all)",
    )
    parser.add_argument("--include-live", action="store_true", help="Include network-dependent live E2E tests")
    parser.add_argument("--with-build", action="store_true", help="Run full ./build.sh check during P2")
    parser.add_argument("--json", action="store_true", help="Print machine-readable JSON summary")
    args = parser.parse_args()

    results: list[dict] = []

    if args.phase in ("regression", "all"):
        for name, script in REGRESSION_SCRIPTS:
            results.append(run_script(name, script))
        if args.include_live:
            for name, script in LIVE_SCRIPTS:
                results.append(run_script(name, script, timeout=150))

    if args.phase == "all":
        phases_to_run = ["p0", "p1", "p2", "ui"]
    elif args.phase in PHASE_SCRIPTS:
        phases_to_run = [args.phase]
    else:
        phases_to_run = []

    for phase in phases_to_run:
        name, script = PHASE_SCRIPTS[phase]
        extra = ["--json"]
        if phase == "p2" and args.with_build:
            extra.append("--with-build")
        results.append(run_script(name, script, extra_args=extra))

    passed_suites = sum(1 for r in results if r["passed"])
    summary = {
        "phase": args.phase,
        "status": "PASS" if passed_suites == len(results) else "FAIL",
        "passed_suites": passed_suites,
        "total_suites": len(results),
        "suites": results,
    }

    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        print(f"\n================ WeReadDrawer Test Report ({args.phase}) ================")
        for r in results:
            tag = "PASS" if r["passed"] else "FAIL"
            print(f"\n[{tag}] {r['name']} ({r['script']}) - {r['elapsed_sec']}s")
            if r["details"]:
                for c in r["details"].get("cases", []):
                    ctag = "PASS" if c["passed"] else "FAIL"
                    print(f"    [{ctag}] {c['id']}: {c['message']}")
            elif r["stdout"]:
                for line in r["stdout"].splitlines()[:6]:
                    print(f"    {line}")
            if r["stderr"] and not r["passed"]:
                for line in r["stderr"].splitlines()[:6]:
                    print(f"    ERR: {line}")
        print(f"\nSummary: {passed_suites}/{len(results)} suites passed -> {summary['status']}")

    return 0 if passed_suites == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
