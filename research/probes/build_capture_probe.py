#!/usr/bin/env python3
"""Build the two local P0-01 research bundles without launching them."""

import fcntl
import hashlib
import plistlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path


PROBES = Path(__file__).resolve().parent
OUTPUT = PROBES.parents[1] / "local-results/p0-01"
SOURCES = ("CaptureProbe.swift", "CaptureFixture.swift", "CaptureProbePixels.swift", "CaptureProbeRun.swift",
           "FocusProbe.swift", "FocusProbeWindows.swift", "FocusProbeInput.swift", "FocusProbeDesktopTrial.swift",
           "ScrollEvidenceOutput.swift", "ScrollEvidenceProbe.swift", "ScrollEvidenceVerification.swift",
           "LiveTextEvidenceFixture.swift", "LiveTextEvidenceCanvas.swift", "LiveTextEvidenceProbe.swift",
           "LiveTextEvidenceGesture.swift", "LiveTextEvidenceTiledOCR.swift", "LiveTextEvidenceSelection.swift",
           "ChromeEvidenceProbe.swift", "ChromeEvidenceWindow.swift")
BUNDLES = (("CaptureFixture", "local.snaprill.research.capture-fixture"),
           ("CaptureProbe", "local.snaprill.research.capture"))


def signing_identity(output):
    pin = output / "signing-identity"
    if not pin.is_file():
        raise SystemExit(f"Missing fixed codesigning identity in {pin}")
    identity = pin.read_text(encoding="ascii").strip()
    if re.fullmatch(r"[0-9A-Fa-f]{40}", identity) is None:
        raise SystemExit(f"Expected a codesigning certificate SHA-1 fingerprint in {pin}")
    return identity


def wrap_bundle(binary, name, identifier, identity):
    bundle = binary.parent / f"{name}.app"
    contents = bundle / "Contents"
    executable = contents / "MacOS" / name
    executable.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(binary, executable)
    executable.chmod(0o755)
    info = {"CFBundleExecutable": name, "CFBundleIdentifier": identifier,
            "CFBundleName": name, "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1", "CFBundleShortVersionString": "0.1",
            "LSMinimumSystemVersion": "14.4", "LSUIElement": True}
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["/usr/bin/codesign", "--force", "--timestamp=none", "--sign", identity, str(bundle)],
                   check=True)
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(bundle)], check=True)
    return bundle, hashlib.sha256(executable.read_bytes()).hexdigest()


def compile_binary(binary, cache):
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    flags = ["-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete",
             "-warnings-as-errors", "-default-isolation", "nonisolated", "-disable-upcoming-feature",
             "NonisolatedNonsendingByDefault", "-target", "arm64-apple-macos14.4", "-sdk", sdk,
             "-module-cache-path", str(cache)]
    subprocess.run(["xcrun", "swiftc", *flags, *(str(PROBES / source) for source in SOURCES),
                    "-o", str(binary)], check=True)


def publish_bundles(staged_bundles, output):
    saved = []
    installed = []
    try:
        for staged, _ in staged_bundles:
            destination = output / staged.name
            if destination.exists():
                backup = staged.with_suffix(".previous")
                destination.rename(backup)
                saved.append((backup, destination))
            staged.rename(destination)
            installed.append((destination, staged))
    except (OSError, KeyboardInterrupt):
        for destination, staged in reversed(installed):
            destination.rename(staged)
        for backup, destination in reversed(saved):
            backup.rename(destination)
        raise
    for staged, digest in staged_bundles:
        print(f"{output / staged.name} sha256={digest}")


def build(output):
    identity = signing_identity(output)
    with (output / "build.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        staging = Path(tempfile.mkdtemp(prefix="build-", dir=output))
        try:
            binary = staging / "capture-probe"
            compile_binary(binary, output / "module-cache")
            staged = [wrap_bundle(binary, name, identifier, identity) for name, identifier in BUNDLES]
            publish_bundles(staged, output)
        except BaseException:
            # Keep any backup that could not be restored after an interrupted publication.
            if not any(staging.glob("*.previous")):
                shutil.rmtree(staging)
            raise
        shutil.rmtree(staging)


if __name__ == "__main__":
    build(OUTPUT)
