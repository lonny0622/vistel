#!/usr/bin/env python3
"""Type-check only; does not execute the Swift probe or change system permissions."""
import argparse
import json
import platform
import subprocess
import tempfile
from pathlib import Path
from quality.evidence import fingerprint

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--record", action="store_true", help="Update tracked research evidence with this run")
args = parser.parse_args()
swift = subprocess.check_output(["xcrun", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
version = subprocess.check_output([swift, "--version"], text=True).strip()
xcode = subprocess.check_output(["xcodebuild", "-version"], text=True).strip()
with tempfile.TemporaryDirectory(prefix="screenpin-sdk-probe-") as cache:
    command = [swift, "-typecheck", "-swift-version", "6", "-strict-concurrency=complete",
               "-warnings-as-errors", "-default-isolation", "nonisolated",
               "-disable-upcoming-feature", "NonisolatedNonsendingByDefault", "-target", "arm64-apple-macos14.4", "-sdk", sdk,
               "-module-cache-path", cache, str(ROOT / "research/probes/AppleSDKProbe.swift")]
    result = subprocess.run(command, text=True, capture_output=True)
report = {"kind": "compile-only", "target": "arm64-apple-macos14.4", "host": platform.mac_ver()[0],
          "swift": version, "xcode": xcode, "sdk": sdk, "exit_code": result.returncode,
          "diagnostics": result.stdout + result.stderr,
          "runtime_executed": False, "screen_capture_executed": False,
          "permissions_requested": False,
          "input_fingerprint": fingerprint(ROOT, [ROOT / "research/probes/AppleSDKProbe.swift", Path(__file__), ROOT / "scripts/quality/evidence.py"])}
if args.record:
    from datetime import datetime
    report["recorded_at"] = datetime.now().astimezone().isoformat()
    destination = ROOT / "docs/04-research/assets/sdk-probe-result.json"
    destination.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(report, ensure_ascii=False, indent=2))
raise SystemExit(result.returncode)
