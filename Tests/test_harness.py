#!/usr/bin/env python3
"""Shared Swift compile & execution harness for WeReadDrawer automated tests.

Supports both the current single-file layout (Sources/main.swift) and future
multi-file modular layouts (Sources/**/*.swift + Sources/AppEntry.swift).
Automatically snapshots and restores WeRead* UserDefaults keys around each run.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from typing import Iterable

ROOT = Path(__file__).resolve().parents[1]
SPARKLE_DIR = ROOT / ".dependencies" / "Sparkle"

APP_ENTRY_MARKER = "let app = NSApplication.shared"

USER_DEFAULTS_GUARD_SWIFT = r'''
final class __TestDefaultsGuard {
    private let keys: [String] = [
        "WeReadReadingFontFamily",
        "WeReadReadingLayout",
        "WeReadRecentBooks",
        "WeReadDrawerWidth",
        "WeReadMaxHeightRatio",
        "WeReadVerticalAlignment",
        "WeReadDrawerLeft",
        "WeReadTotalReadSeconds",
        "WeReadTotalOpenCount",
        "WeReadDailyReadSeconds",
        "WeReadDailyOpenCounts",
        "WeReadThemeMode",
        "WeReadWheelPageTurnEnabled",
        "WeReadHoverToOpenEnabled",
        "WeReadHandleVerticalMode",
        "WeReadHandleCustomYRatio",
        "WeReadWebViewReleaseMinutes",
        "WeReadShowPageTurnHUD",
        "WeReadToggleDrawerHotKey",
        "WeReadToggleThemeHotKey",
        "WeReadDailyGoalMinutes",
        "WeReadGoalToastEnabled",
        "WeReadGoalCelebratedDay",
    ]
    private var snapshot: [String: Any] = [:]

    init() {
        let ud = UserDefaults.standard
        for key in keys {
            if let val = ud.object(forKey: key) {
                snapshot[key] = val
            }
        }
    }

    func restore() {
        let ud = UserDefaults.standard
        for key in keys {
            if let val = snapshot[key] {
                ud.set(val, forKey: key)
            } else {
                ud.removeObject(forKey: key)
            }
        }
        ud.synchronize()
    }
}

struct __TestCaseResult {
    let id: String
    let passed: Bool
    let message: String
}

final class __TestRunner {
    private(set) var results: [__TestCaseResult] = []
    private let filter: Set<String>

    init(arguments: [String] = CommandLine.arguments) {
        var f = Set<String>()
        for (idx, arg) in arguments.enumerated() {
            if arg == "--only", idx + 1 < arguments.count {
                for item in arguments[idx + 1].split(separator: ",") {
                    f.insert(String(item).lowercased())
                }
            }
        }
        self.filter = f
    }

    func shouldRun(_ id: String) -> Bool {
        filter.isEmpty || filter.contains(id.lowercased())
    }

    func run(_ id: String, _ block: () throws -> Void) {
        guard shouldRun(id) else { return }
        let guardDefaults = __TestDefaultsGuard()
        defer { guardDefaults.restore() }
        do {
            try block()
            results.append(__TestCaseResult(id: id, passed: true, message: "OK"))
        } catch let err as __TestFailure {
            results.append(__TestCaseResult(id: id, passed: false, message: err.message))
        } catch {
            results.append(__TestCaseResult(id: id, passed: false, message: "Unexpected error: \(error)"))
        }
    }

    func finishAndExit() -> Never {
        let payload: [[String: Any]] = results.map {
            ["id": $0.id, "passed": $0.passed, "message": $0.message]
        }
        let passedCount = results.filter { $0.passed }.count
        let summary: [String: Any] = [
            "passed": passedCount,
            "failed": results.count - passedCount,
            "total": results.count,
            "cases": payload,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            print("__TEST_RESULT_START__")
            print(text)
            print("__TEST_RESULT_END__")
        }
        exit(passedCount == results.count ? 0 : 1)
    }
}

struct __TestFailure: Error {
    let message: String
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw __TestFailure(message: message)
    }
}

func spinRunLoop(seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.015))
    }
}

func waitUntil(timeout: TimeInterval = 5.0, poll: TimeInterval = 0.02, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(poll))
    }
    return condition()
}

func findView(in root: NSView?, identifier: String) -> NSView? {
    guard let root else { return nil }
    if root.accessibilityIdentifier() == identifier { return root }
    for sub in root.subviews {
        if let found = findView(in: sub, identifier: identifier) {
            return found
        }
    }
    return nil
}

func allSubviews(of root: NSView?) -> [NSView] {
    guard let root else { return [] }
    var list: [NSView] = [root]
    for sub in root.subviews {
        list.append(contentsOf: allSubviews(of: sub))
    }
    return list
}
'''


def collect_app_sources(root: Path = ROOT) -> list[Path]:
    """Return Swift source files under Sources/, sorted deterministically."""
    sources_dir = root / "Sources"
    return sorted(sources_dir.rglob("*.swift"))


def strip_app_entry(source_text: str) -> str:
    """Strip top-level NSApplication.shared launch code from a Swift source file."""
    if APP_ENTRY_MARKER in source_text:
        return source_text.split(APP_ENTRY_MARKER)[0]
    return source_text


def prepare_source_files(temp_dir: Path, test_swift_code: str, root: Path = ROOT) -> list[Path]:
    """Copy app sources (minus app entry point) into temp_dir and add test driver."""
    app_files = collect_app_sources(root)
    if not app_files:
        raise FileNotFoundError(f"No Swift sources found under {root / 'Sources'}")

    compiled_files: list[Path] = []
    # Single-file mode: concatenate into main.swift so fileprivate/private behave identically
    # Multi-file mode: copy each non-entry file and place test driver in main.swift
    if len(app_files) == 1:
        base_source = strip_app_entry(app_files[0].read_text(encoding="utf-8"))
        combined = base_source + "\n" + USER_DEFAULTS_GUARD_SWIFT + "\n" + test_swift_code
        main_swift = temp_dir / "main.swift"
        main_swift.write_text(combined, encoding="utf-8")
        compiled_files.append(main_swift)
    else:
        for idx, src in enumerate(app_files):
            if src.name == "AppEntry.swift":
                continue
            text = strip_app_entry(src.read_text(encoding="utf-8"))
            if not text.strip():
                continue
            # Avoid naming collision with our generated main.swift
            dst_name = f"src_{idx:02d}_{src.name}"
            if dst_name.endswith("_main.swift"):
                dst_name = f"src_{idx:02d}_app_main_stripped.swift"
            dst = temp_dir / dst_name
            dst.write_text(text, encoding="utf-8")
            compiled_files.append(dst)
        driver = temp_dir / "main.swift"
        driver.write_text(
            "import Cocoa\nimport WebKit\nimport Carbon\nimport CoreText\nimport SwiftUI\nimport Sparkle\n\n"
            + USER_DEFAULTS_GUARD_SWIFT
            + "\n"
            + test_swift_code,
            encoding="utf-8",
        )
        compiled_files.append(driver)

    return compiled_files


def _swiftc_command(swift_files: list[Path], binary: Path, extra_frameworks: Iterable[str], root: Path) -> list[str]:
    cmd = [
        "swiftc",
        *[str(f) for f in swift_files],
        "-o",
        str(binary),
        "-framework",
        "Cocoa",
        "-framework",
        "WebKit",
        "-framework",
        "Carbon",
        "-framework",
        "SwiftUI",
        "-framework",
        "Charts",
        "-F",
        str(root / ".dependencies" / "Sparkle"),
        "-framework",
        "Sparkle",
        "-Xlinker",
        "-rpath",
        "-Xlinker",
        str(root / ".dependencies" / "Sparkle"),
    ]
    for fw in extra_frameworks:
        cmd.extend(["-framework", fw])
    return cmd


def _ensure_sparkle(root: Path) -> None:
    if not (root / ".dependencies" / "Sparkle" / "Sparkle.framework").exists():
        raise RuntimeError(
            "Sparkle.framework not found at .dependencies/Sparkle. Run ./scripts/fetch-sparkle.sh first."
        )


def _test_env(root: Path) -> dict:
    env = os.environ.copy()
    env["WEREAD_REPO_ROOT"] = str(root)
    return env


def compile_and_run_swift_suite(
    suite_name: str,
    test_swift_code: str,
    extra_args: Iterable[str] = (),
    extra_frameworks: Iterable[str] = (),
    timeout: int = 90,
    root: Path = ROOT,
) -> dict:
    """Compile and execute a Swift test suite, returning structured JSON results."""
    _ensure_sparkle(root)

    with tempfile.TemporaryDirectory(prefix=f"weread-{suite_name}-") as tmp:
        tmp_path = Path(tmp)
        swift_files = prepare_source_files(tmp_path, test_swift_code, root=root)
        binary = tmp_path / f"test_{suite_name}"

        cmd = _swiftc_command(swift_files, binary, extra_frameworks, root)
        build_proc = subprocess.run(cmd, capture_output=True, text=True)
        if build_proc.returncode != 0:
            return {
                "suite": suite_name,
                "status": "COMPILE_ERROR",
                "passed": 0,
                "failed": 1,
                "total": 1,
                "cases": [
                    {
                        "id": f"{suite_name}_compile",
                        "passed": False,
                        "message": (build_proc.stderr or build_proc.stdout).strip(),
                    }
                ],
            }

        run_cmd = [str(binary), *list(extra_args)]
        run_proc = subprocess.run(
            run_cmd, capture_output=True, text=True, timeout=timeout, env=_test_env(root)
        )

        stdout = run_proc.stdout
        if "__TEST_RESULT_START__\n" in stdout and "\n__TEST_RESULT_END__" in stdout:
            raw = stdout.split("__TEST_RESULT_START__\n", 1)[1].split("\n__TEST_RESULT_END__", 1)[0]
            data = json.loads(raw)
            data["suite"] = suite_name
            data["status"] = "PASS" if data.get("failed", 1) == 0 else "FAIL"
            return data

        return {
            "suite": suite_name,
            "status": "CRASH",
            "passed": 0,
            "failed": 1,
            "total": 1,
            "cases": [
                {
                    "id": f"{suite_name}_runtime",
                    "passed": False,
                    "message": f"Exit code {run_proc.returncode}\nSTDOUT:\n{stdout}\nSTDERR:\n{run_proc.stderr}".strip(),
                }
            ],
        }


def compile_and_run_swift_script(
    name: str,
    test_swift_code: str,
    extra_args: Iterable[str] = (),
    timeout: int = 90,
    capture_output: bool = False,
    root: Path = ROOT,
) -> subprocess.CompletedProcess:
    """Compile app sources (single- or multi-file) with an assert-style driver and run it.

    Raises subprocess.CalledProcessError when compilation or the driver fails, matching the
    behaviour of the original regression scripts that used ``subprocess.run(..., check=True)``.
    """
    _ensure_sparkle(root)
    with tempfile.TemporaryDirectory(prefix=f"weread-{name}-") as tmp:
        tmp_path = Path(tmp)
        swift_files = prepare_source_files(tmp_path, test_swift_code, root=root)
        binary = tmp_path / f"{name}-{tmp_path.name}"
        subprocess.run(_swiftc_command(swift_files, binary, (), root), check=True)
        return subprocess.run(
            [str(binary), *list(extra_args)],
            check=not capture_output,
            capture_output=capture_output,
            text=True,
            timeout=timeout,
            env=_test_env(root),
        )


def print_suite_report(result: dict, as_json: bool = False) -> int:
    """Pretty-print suite results and return process exit code."""
    if as_json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
    else:
        suite = result.get("suite", "unknown")
        status = result.get("status", "FAIL")
        passed = result.get("passed", 0)
        total = result.get("total", 0)
        print(f"=== [{suite}] {status} ({passed}/{total}) ===")
        for case in result.get("cases", []):
            mark = "PASS" if case.get("passed") else "FAIL"
            print(f"  [{mark}] {case['id']}: {case['message']}")
    return 0 if result.get("status") == "PASS" else 1
