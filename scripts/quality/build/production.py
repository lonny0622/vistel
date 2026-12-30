"""Implementation gates require phase artifacts AND real builds/tests, never only a source count."""
import subprocess
import xml.etree.ElementTree as ET
from .package_graph import check_package
from .release import inspect_product
from .xcode_graph import check_xcode, check_effective_settings

REQUIRED = ["App/ScreenPin.xcodeproj/project.pbxproj", "App/ScreenPin.xcodeproj/xcshareddata/xcschemes/ScreenPin.xcscheme",
            "App/Configuration/Base.xcconfig", "Packages/ScreenPinKit/Package.swift",
            "App/ScreenPin/Composition/ScreenPinApp.swift", "App/Tests/ScreenPinAppTests/Lifecycle/WindowCleanupTests.swift"]


def check_projects(root, layout):
    return check_package(root, layout) + check_xcode(root, layout)


def run_implementation_gate(root, layout, runner=subprocess.run):
    expected = REQUIRED + [
        "Packages/ScreenPinKit/Sources/ScreenPinCore/ScreenPinError.swift",
        "Packages/ScreenPinKit/Sources/ScreenPinApplication/Documents/DocumentStore.swift",
        "Packages/ScreenPinKit/Sources/ScreenPinImaging/Raster/ImagePipeline.swift",
        "Packages/ScreenPinKit/Sources/ScreenPinMacPlatform/Capture/ScreenCaptureService.swift",
    ]
    errors = ["Implementation gate missing: " + p for p in expected if not (root / p).is_file()]
    for name in [m["name"] for m in layout["modules"] if m["name"] != "ScreenPinApp"]:
        if not list((root / ("Packages/ScreenPinKit/Tests/" + name + "Tests")).rglob("*Tests.swift")):
            errors.append("Implementation gate requires tests for " + name)
    if errors:return errors, []
    scheme = root / "App/ScreenPin.xcodeproj/xcshareddata/xcschemes/ScreenPin.xcscheme"
    tree = ET.parse(scheme)
    testables = {b.get("BlueprintName") for t in tree.findall(".//TestableReference") if t.get("skipped") != "YES" for b in t.findall("BuildableReference")}
    if "ScreenPinAppTests" not in testables:return ["Scheme must execute ScreenPinAppTests"], []
    errors.extend(check_effective_settings(root))
    if errors:return errors, []
    derived_data = root.resolve() / "local-results/DerivedData"
    xcode = [
        "xcodebuild", "-project", "App/ScreenPin.xcodeproj", "-scheme", "ScreenPin", "-configuration", "Debug",
        "-destination", "platform=macOS", "-derivedDataPath", str(derived_data), "CODE_SIGNING_ALLOWED=NO",
        # Xcode's custom Locations preferences can override the DerivedData products and intermediates.
        f"SYMROOT={derived_data / 'Build/Products'}", f"OBJROOT={derived_data / 'Build/Intermediates.noindex'}",
    ]
    release = [*xcode]
    release[release.index("-configuration") + 1] = "Release"
    commands = [
        ["xcrun", "swift", "test", "--package-path", "Packages/ScreenPinKit", "--scratch-path", "local-results/SwiftPM"],
        [*xcode, "build-for-testing"],
        [*release, "build"],
        [*xcode, "-only-testing:ScreenPinAppTests", "test-without-building"],
    ]
    evidence = []
    for command in commands:
        result = runner(command, cwd=root, capture_output=True, text=True)
        evidence.append({"command": command, "exit_code": result.returncode, "output": (result.stdout + result.stderr)[-8000:]})
        if result.returncode:
            errors.append("Implementation build/test failed: " + command[0]);break
        if command[-1] in ("build-for-testing", "build"):
            configuration = command[command.index("-configuration") + 1]
            bundle = derived_data / "Build/Products" / configuration / "Snaprill.app"
            issues, metadata = inspect_product(bundle, configuration)
            evidence[-1]["product"] = metadata
            errors.extend(issues)
            if errors:
                break
    return errors, evidence
