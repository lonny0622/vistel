"""Run version-pinned format/lint tools without installing or accessing the network."""
import json
import os
import shutil
import subprocess


def run(command, root):
    return subprocess.run(command, cwd=root, capture_output=True, text=True)


def resolve_tools(root, policy):
    cached = root / "local-results/tools/swiftlint" / policy["swiftlint_version"] / "swiftlint"
    lint = os.environ.get("SWIFTLINT_BIN") or (str(cached) if cached.is_file() else shutil.which("swiftlint"))
    errors, versions = [], {}
    formatter = run(["xcrun", "swift-format", "--version"], root)
    versions["swift_format"] = formatter.stdout.strip()
    if formatter.returncode or versions["swift_format"] != policy["swift_format_version"]:
        errors.append("Expected swift-format " + policy["swift_format_version"] + "; got " + versions["swift_format"])
    if not lint:
        errors.append("SwiftLint missing: run python3 scripts/bootstrap_quality.py or set SWIFTLINT_BIN")
        return None, versions, errors
    try:
        result = run([lint, "version"], root)
        versions["swiftlint"] = result.stdout.strip()
        if result.returncode or versions["swiftlint"] != policy["swiftlint_version"]:
            errors.append("Expected SwiftLint " + policy["swiftlint_version"] + "; got " + versions["swiftlint"])
    except OSError as error:
        errors.append("Cannot execute SwiftLint: " + str(error))
    return lint, versions, errors


def check_swift(root, paths, lint, fix_format=False):
    errors, warnings = [], []
    if not paths:
        return errors, warnings
    mode = ["format", "--in-place"] if fix_format else ["lint", "--strict"]
    command = ["xcrun", "swift-format"] + mode + ["--configuration", str(root / ".swift-format")]
    formatter = run(command + [str(x) for x in paths], root)
    if formatter.returncode:
        errors.append("swift-format: " + (formatter.stderr + formatter.stdout).strip())
    result = run([lint, "lint", "--quiet", "--no-cache", "--reporter", "json", "--config",
                  str(root / ".swiftlint.yml")] + [str(x) for x in paths], root)
    try:
        diagnostics = json.loads(result.stdout)
    except ValueError:
        diagnostics = []
        errors.append("SwiftLint did not return JSON: " + result.stderr.strip())
    for item in diagnostics:
        message = "%s:%s %s: %s" % (item.get("file"), item.get("line"), item.get("rule_id"), item.get("reason"))
        (errors if item.get("severity") == "Error" else warnings).append(message)
    # Configuration warnings must not be silently ignored by a successful tool exit.
    if result.stderr.strip():
        errors.append("SwiftLint configuration/tool diagnostics: " + result.stderr.strip())
    if result.returncode and not errors:
        errors.append("SwiftLint exited " + str(result.returncode))
    return errors, warnings
