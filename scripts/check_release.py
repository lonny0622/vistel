"""Read-only checks for a locally supplied Developer ID build. Never signs or submits."""
import argparse
import json
import re
import subprocess
from pathlib import Path

from quality.build.release import DEVELOPMENT_ID, PREVIEW_ID, inspect_product


def validate_distribution(bundle, identifier, team, runner=subprocess.run):
    if (identifier in (DEVELOPMENT_ID, PREVIEW_ID) or identifier.startswith("local.")
            or not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", identifier)):
        return ["An approved distribution bundle ID is required"], {}
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        return ["A ten-character signing team ID is required"], {}
    errors, product = inspect_product(bundle, "Release", distribution_id=identifier)
    if errors:
        return errors, product
    if (bundle / "Contents/PlugIns/ScreenPinAppTests.xctest").exists():
        return ["Distribution includes a test bundle"], product
    checks = [
        ("signature", ["/usr/bin/codesign", "--verify", "--deep", "--strict"]),
        ("identity", ["/usr/bin/codesign", "--display", "--verbose=4"]),
        ("ticket", ["/usr/bin/xcrun", "stapler", "validate"]),
        ("assessment", ["/usr/sbin/spctl", "--assess", "--type", "execute"]),
    ]
    for name, command in checks:
        result = runner([*command, str(bundle.resolve())], capture_output=True, text=True)
        if result.returncode:
            return ["Failed distribution check: " + name], product
        if name == "identity":
            details = result.stderr.splitlines()
            if ("Identifier=" + identifier not in details or "TeamIdentifier=" + team not in details
                    or not any(line.startswith("Authority=Developer ID Application:") for line in details)
                    or not any(line.startswith("CodeDirectory ") and "(runtime)" in line for line in details)
                    or not any(line.startswith("Timestamp=") for line in details)):
                return ["Signing identity, timestamp or hardened runtime mismatch"], product
    return [], product


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--bundle-id", required=True)
    parser.add_argument("--team-id", required=True)
    options = parser.parse_args()
    errors, product = validate_distribution(options.bundle, options.bundle_id, options.team_id)
    print(json.dumps({"product": product, "errors": errors}, indent=2))
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
