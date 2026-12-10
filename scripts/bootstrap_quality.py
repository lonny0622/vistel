#!/usr/bin/env python3
"""Explicitly fetch the pinned SwiftLint release to ignored local-results; never changes system tools."""
import hashlib
import io
import json
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def install(policy):
    asset = policy["swiftlint_asset"]
    with urllib.request.urlopen(asset["url"], timeout=45) as response:
        data = response.read(32 * 1024 * 1024 + 1)
    if len(data) > 32 * 1024 * 1024:
        raise RuntimeError("Unexpected asset size")
    if hashlib.sha256(data).hexdigest() != asset["sha256"]:
        raise RuntimeError("SwiftLint archive SHA256 mismatch")
    destination = ROOT / "local-results/tools/swiftlint" / policy["swiftlint_version"]
    destination.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for member in archive.infolist():
            path = destination / member.filename
            if not path.resolve().is_relative_to(destination.resolve()):
                raise RuntimeError("Unexpected archive path")
            if member.is_dir():
                path.mkdir(parents=True, exist_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(archive.read(member))
    executable = destination / "swiftlint"
    if not executable.is_file():
        raise RuntimeError("Pinned archive does not contain swiftlint")
    executable.chmod(0o755)
    return executable


def main():
    policy = json.loads((ROOT / "config/quality/policy.json").read_text())
    print(install(policy))


if __name__ == "__main__":
    main()
