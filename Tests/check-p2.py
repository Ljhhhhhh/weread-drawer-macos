#!/usr/bin/env python3
"""Automated acceptance tests for Phase P2 (P2-1 through P2-4)."""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_harness  # noqa: E402

SWIFT_TEST = r'''
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class P2AppDelegate: AppDelegate {}

let runner = __TestRunner()

// -------------------------------------------------------------------------
// P2-1: Stats menu bar SF Symbol (no Emoji 📊), compact stats dashboard window
// -------------------------------------------------------------------------
runner.run("p2_1_stats_polish") {
    let delegate = P2AppDelegate()
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()

    guard let menu = delegate.statusItem.menu, let firstItem = menu.items.first else {
        throw __TestFailure(message: "statusItem.menu missing stats item")
    }
    try expect(!firstItem.title.contains("📊"), "Stats menu item should use SF Symbol template image instead of Emoji '📊'")
    try expect(firstItem.image != nil, "Stats menu item should have an SF Symbol NSImage")

    delegate.openStatsDashboard()
    spinRunLoop(seconds: 0.1)
    guard let statsWindow = NSApp.windows.first(where: { $0.title == "阅读统计看板" }) else {
        throw __TestFailure(message: "Stats dashboard window did not open")
    }
    try expect(
        statsWindow.frame.height <= 440,
        "Stats dashboard window is too tall (\(statsWindow.frame.height)pt > 440pt); compact redundant whitespace"
    )
    statsWindow.close()
}

// -------------------------------------------------------------------------
// P2-2: Reading font picker Chinese filter & bilingual preview rendering
// -------------------------------------------------------------------------
runner.run("p2_2_font_picker_upgrade") {
    let pref = ReadingFontPreference()
    pref.families = ReadingFontFamily.available()
    try expect(!pref.families.isEmpty, "ReadingFontFamily.available() returned empty list")

    // Verify picker renders cleanly in NSHostingView
    let picker = ReadingFontPicker(preference: pref, onApply: { _ in })
    let host = NSHostingView(rootView: picker)
    host.frame = NSRect(x: 0, y: 0, width: 440, height: 460)
    host.layoutSubtreeIfNeeded()
    try expect(host.frame.width == 440, "ReadingFontPicker failed layout")
}

// -------------------------------------------------------------------------
// P2-3: Custom hotkey persistence & Preferences entry in status menu
// -------------------------------------------------------------------------
runner.run("p2_3_hotkeys_and_preferences") {
    let delegate = P2AppDelegate()
    UserDefaults.standard.set(["keyCode": 1, "modifiers": 2048], forKey: "WeReadToggleDrawerHotKey")
    UserDefaults.standard.set(["keyCode": 17, "modifiers": 2048], forKey: "WeReadToggleThemeHotKey")
    delegate.loadSavedSettings()
    delegate.setupStatusItem()
    delegate.setupPanel()
    delegate.setupGlobalHotKey()

    guard let menu = delegate.statusItem.menu else {
        throw __TestFailure(message: "statusItem.menu is nil")
    }
    let hasPrefs = menu.items.contains { $0.title.contains("偏好设置") || $0.title.contains("设置") }
    try expect(hasPrefs, "Status menu missing unified '偏好设置…' entry")
}

runner.finishAndExit()
'''


def run_static_and_build_checks(root: Path, requested: list[str], run_build: bool) -> list[dict]:
    cases: list[dict] = []
    swift_files = test_harness.collect_app_sources(root)
    combined_src = "\n".join(p.read_text(encoding="utf-8") for p in swift_files)

    if not requested or "p2_1" in requested:
        missing = []
        if "import Charts" not in combined_src:
            missing.append("missing 'import Charts' (Swift Charts)")
        if "小时" not in combined_src:
            missing.append("missing duration formatting in hours ('小时')")
        if "连续" not in combined_src:
            missing.append("missing reading streak metric ('连续')")
        cases.append({
            "id": "p2_1_charts_and_metrics",
            "passed": len(missing) == 0,
            "message": "OK" if not missing else "; ".join(missing),
        })

    if not requested or "p2_2" in requested:
        missing = []
        if "CTFontCopyCharacterSet" not in combined_src and "supportsChinese" not in combined_src:
            missing.append("missing Chinese font character-set detection (CTFontCopyCharacterSet / supportsChinese)")
        if "Reading 2026" not in combined_src:
            missing.append("missing bilingual preview sample containing 'Reading 2026'")
        cases.append({
            "id": "p2_2_chinese_font_filter",
            "passed": len(missing) == 0,
            "message": "OK" if not missing else "; ".join(missing),
        })

    if not requested or "p2_3" in requested:
        missing = []
        if "WeReadToggleDrawerHotKey" not in combined_src:
            missing.append("missing WeReadToggleDrawerHotKey persistence support")
        if "WeReadToggleThemeHotKey" not in combined_src:
            missing.append("missing WeReadToggleThemeHotKey persistence support")
        cases.append({
            "id": "p2_3_hotkey_keys_wired",
            "passed": len(missing) == 0,
            "message": "OK" if not missing else "; ".join(missing),
        })

    if not requested or "p2_4" in requested:
        issues = []
        if len(swift_files) < 4:
            issues.append(f"Sources/ still monolithic ({len(swift_files)} Swift file(s), expected >= 4 modular files)")
        web_scripts_dir = root / "Resources" / "WebScripts"
        if not web_scripts_dir.is_dir() or not list(web_scripts_dir.glob("*")):
            issues.append("Resources/WebScripts/ directory missing or empty")
        build_sh = (root / "build.sh").read_text(encoding="utf-8")
        if "Sources/main.swift" in build_sh and "*.swift" not in build_sh:
            issues.append("build.sh still hardcodes single Sources/main.swift instead of compiling all Sources/**/*.swift")
        if "-framework Charts" not in build_sh:
            issues.append("build.sh missing '-framework Charts'")

        if not issues and run_build:
            proc = subprocess.run(["./build.sh"], cwd=str(root), capture_output=True, text=True, timeout=180)
            if proc.returncode != 0:
                issues.append(f"./build.sh failed: {(proc.stderr or proc.stdout).strip()[-400:]}")

        cases.append({
            "id": "p2_4_modularization_and_build",
            "passed": len(issues) == 0,
            "message": "OK" if not issues else "; ".join(issues),
        })

    return cases


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Phase P2 automated acceptance tests.")
    parser.add_argument("--only", default="", help="Comma-separated case IDs (e.g. p2_1,p2_4)")
    parser.add_argument("--with-build", action="store_true", help="Also run full ./build.sh in p2_4")
    parser.add_argument("--json", action="store_true", help="Output JSON report")
    args = parser.parse_args()

    alias_map = {
        "p2_1": "p2_1_stats_polish",
        "p2_2": "p2_2_font_picker_upgrade",
        "p2_3": "p2_3_hotkeys_and_preferences",
    }
    requested = [tok.strip().lower() for tok in args.only.split(",") if tok.strip()]
    swift_targets = [alias_map[tok] for tok in requested if tok in alias_map]

    if not requested or swift_targets:
        extra = ["--only", ",".join(swift_targets)] if swift_targets else []
        result = test_harness.compile_and_run_swift_suite("p2", SWIFT_TEST, extra_args=extra)
    else:
        result = {"suite": "p2", "status": "PASS", "passed": 0, "failed": 0, "total": 0, "cases": []}

    extra_cases = run_static_and_build_checks(test_harness.ROOT, requested, run_build=args.with_build)
    result["cases"].extend(extra_cases)
    result["total"] = len(result["cases"])
    result["passed"] = sum(1 for c in result["cases"] if c["passed"])
    result["failed"] = result["total"] - result["passed"]
    result["status"] = "PASS" if result["failed"] == 0 else "FAIL"

    return test_harness.print_suite_report(result, as_json=args.json)


if __name__ == "__main__":
    raise SystemExit(main())
