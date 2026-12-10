"""Validate real SwiftPM target paths, dependencies and concurrency settings."""
import json
import subprocess
from pathlib import Path


def target_dependencies(target):
    names = set()
    for item in target.get("dependencies", []):
        if "byName" in item:names.add(item["byName"][0])
        elif "target" in item:names.add(item["target"][0])
        else:names.add("<external product>")
    return names


def validate_package(root, layout, data):
    errors = []
    if data.get("dependencies") or data.get("swiftLanguageVersions") != ["6"]:
        errors.append("Package must have no external dependencies and use Swift 6")
    modules = {m["name"]: m for m in layout["modules"] if m["name"] != "ScreenPinApp"}
    products = data.get("products", [])
    expected_products = {name: [name] for name in modules}
    if len(products) != len(modules) or {p.get("name"): p.get("targets") for p in products} != expected_products or any("library" not in p.get("type", {}) for p in products):
        errors.append("Package must expose exactly the four registered libraries")
    seen = set()
    for target in data.get("targets", []):
        name = target["name"];seen.add(name)
        module = modules.get(name)
        if module:
            expected = set(module["allowed_imports"]) & set(modules)
            relative = module["root"]
        else:
            owner = next((m for m in modules if name == m + "Tests"), None)
            if not owner:errors.append("Unregistered package target " + name);continue
            expected = {owner}
            relative = "Packages/ScreenPinKit/Tests/" + name
        if target.get("type") != ("regular" if module else "test"):
            errors.append("Incorrect package target kind: " + name)
        if target.get("pluginUsages"):
            errors.append("Build plugins require an explicit reviewed policy change: " + name)
        actual_dependencies = target_dependencies(target)
        if module and actual_dependencies != expected:errors.append("Package dependencies differ from catalog: " + name)
        if not module and (not expected <= actual_dependencies or actual_dependencies - expected - (set(modules[owner]["allowed_imports"]) & set(modules))):errors.append("Test dependencies differ from catalog: " + name)
        default = ("Tests/" if target.get("type") == "test" else "Sources/") + name
        actual = root / "Packages/ScreenPinKit" / target.get("path", default)
        if actual.resolve() != (root / relative).resolve():errors.append("Package path differs from catalog: " + name)
        if target.get("exclude"):errors.append("Target source exclusions require a reviewed policy change: " + name)
        sources = target.get("sources")
        if sources is not None:
            listed = {str((actual / p).resolve()) for p in sources}
            real = {str(p.resolve()) for p in actual.rglob("*.swift")}
            if listed != real:errors.append("Explicit sources omit or add files: " + name)
        swift_settings = [s for s in target.get("settings", []) if s.get("tool") == "swift"]
        if len(swift_settings) != 2 or any(s.get("condition") is not None for s in swift_settings):
            errors.append("Swift settings must be exact and unconditional: " + name)
        kinds = [s["kind"] for s in swift_settings]
        if {"defaultIsolation": {"_0": "nonisolated"}} not in kinds:errors.append("Explicit nonisolated default required: " + name)
        flags = [flag for k in kinds for flag in k.get("unsafeFlags", {}).get("_0", [])]
        if flags != ["-strict-concurrency=complete", "-warnings-as-errors", "-disable-upcoming-feature", "NonisolatedNonsendingByDefault"]:errors.append("Unexpected Swift flags: " + name)
        if any(k for k in kinds if set(k) - {"defaultIsolation", "unsafeFlags"}):errors.append("Unreviewed Swift settings: " + name)
    if set(modules) - seen:errors.append("Package missing product targets")
    return errors


def check_package(root, layout):
    path = root / "Packages/ScreenPinKit/Package.swift"
    if not path.exists():return []
    # The project manifest is code: reviewed local input only. No dependency resolution/build occurs here.
    result = subprocess.run(["xcrun", "swift", "package", "--package-path", str(path.parent), "dump-package"],
                            capture_output=True, text=True)
    if result.returncode:return ["Cannot evaluate package: " + result.stderr.strip()]
    return validate_package(root, layout, json.loads(result.stdout))
