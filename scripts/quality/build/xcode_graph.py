"""Check explicit Xcode source membership and local package dependencies."""
import json
import subprocess
from pathlib import Path
from .release import check_identity

EXPECTED_SETTINGS = {"SWIFT_VERSION": "6.0", "SWIFT_STRICT_CONCURRENCY": "complete",
                     "SWIFT_TREAT_WARNINGS_AS_ERRORS": "YES", "SWIFT_DEFAULT_ACTOR_ISOLATION": "nonisolated",
                     "SWIFT_APPROACHABLE_CONCURRENCY": "NO",
                     "SWIFT_UPCOMING_FEATURE_NONISOLATED_NONSENDING_BY_DEFAULT": "NO", "MACOSX_DEPLOYMENT_TARGET": "14.4"}


def source_paths(objects, project_root):
    parents = {}
    for key, value in objects.items():
        for child in value.get("children", []):parents[child] = key
    memo = {}
    def locate(key):
        if key in memo:return memo[key]
        item = objects[key]
        tree = item.get("sourceTree", "<group>")
        if tree not in {"<group>", "SOURCE_ROOT"}:raise ValueError("Unsupported sourceTree")
        parent = locate(parents[key]) if tree == "<group>" and key in parents else project_root
        memo[key] = parent / item.get("path", "")
        return memo[key]
    return {key: locate(key).resolve() for key, value in objects.items() if value.get("isa") == "PBXFileReference" and value.get("path", "").endswith(".swift")}


def validate_pbx(root, layout, objects):
    errors = []
    if any(x.get("isa") in {"PBXFileSystemSynchronizedRootGroup", "XCRemoteSwiftPackageReference"} for x in objects.values()):
        errors.append("Use explicit source membership and local packages only")
    for item in objects.values():
        if item.get("isa") == "XCLocalSwiftPackageReference" and (root / "App" / item.get("relativePath", "")).resolve() != (root / "Packages/ScreenPinKit").resolve():
            errors.append("Unregistered local package reference")
    paths = source_paths(objects, root / "App")
    app = next(m for m in layout["modules"] if m["name"] == "ScreenPinApp")
    targets = {"ScreenPinApp": app["root"], **{Path(p).name: p for p, owner in layout["test_roots"].items() if owner == "ScreenPinApp"}}
    actual_targets = set()
    for item in objects.values():
        if item.get("isa") != "PBXNativeTarget":continue
        name = item["name"];actual_targets.add(name)
        if name not in targets:errors.append("Unknown Xcode target: " + name);continue
        members = set()
        for phase in item.get("buildPhases", []):
            group = objects[phase]
            if group.get("isa") == "PBXSourcesBuildPhase":
                members.update(paths[objects[file]["fileRef"]] for file in group.get("files", []))
        expected = {p.resolve() for p in (root / targets[name]).rglob("*.swift")}
        if members != expected:errors.append("Xcode source membership differs: " + name)
        products = {objects[x].get("productName") for x in item.get("packageProductDependencies", [])}
        required = set(app["allowed_imports"]) & {m["name"] for m in layout["modules"]}
        if name == "ScreenPinApp" and products != required:errors.append("Xcode app package dependencies differ")
    if "ScreenPinApp" not in actual_targets:errors.append("Missing ScreenPinApp native target")
    if any((root / p).exists() for name, p in targets.items() if name == "ScreenPinAppTests") and "ScreenPinAppTests" not in actual_targets:errors.append("App tests are not a native target")
    return errors


def check_xcode(root, layout):
    path = root / "App/ScreenPin.xcodeproj/project.pbxproj"
    if not path.exists():return []
    result = subprocess.run(["/usr/bin/plutil", "-convert", "json", "-o", "-", str(path)],capture_output=True,text=True)
    if result.returncode:return ["Cannot parse Xcode project: " + result.stderr.strip()]
    return validate_pbx(root, layout, json.loads(result.stdout)["objects"])


def check_effective_settings(root):
    errors = []
    targets = ["ScreenPinApp"]
    if (root / "App/Tests/ScreenPinAppTests").exists():targets.append("ScreenPinAppTests")
    for configuration in ["Debug", "Release"]:
        for name in targets:
            result = subprocess.run(["xcodebuild", "-project", str(root / "App/ScreenPin.xcodeproj"), "-target", name,
                                     "-configuration", configuration, "-showBuildSettings", "-json"],capture_output=True,text=True)
            if result.returncode:errors.append("Cannot inspect effective build settings: " + name);continue
            entries = [t for t in json.loads(result.stdout) if t.get("target") == name]
            if len(entries) != 1:errors.append("Missing effective target settings: " + name);continue
            errors.extend(check_identity(entries[0]["buildSettings"], configuration, name))
            for key, value in EXPECTED_SETTINGS.items():
                if entries[0]["buildSettings"].get(key) != value:errors.append(configuration + "/" + name + ": incorrect " + key)
    return errors
