#!/usr/bin/env python3
"""Check structure, SwiftSyntax safety, formatting and optional implementation builds/tests."""
import argparse
import json
from pathlib import Path
from quality.runner import run_checks, self_test, write_result

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ["write-generated", "fix-format", "record", "require-production", "self-test"]:
        parser.add_argument("--" + option, action="store_true")
    args = parser.parse_args()
    if args.self_test:
        report = self_test(ROOT)
        name = "quality-self-test-result.json"
        failed = bool(report["failures"] or report["errors"])
    else:
        report = run_checks(ROOT, args)
        name = "quality-check-result.json"
        failed = bool(report["errors"])
    print(json.dumps(write_result(ROOT, name, report, args.record), ensure_ascii=False, indent=2))
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
