"""Verify real graph validators and that an implementation gate cannot omit build/tests."""
import copy
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from quality.build.package_graph import validate_package
from quality.build.xcode_graph import validate_pbx, check_effective_settings
from quality.build.production import REQUIRED, run_implementation_gate

PROJECT = Path(__file__).resolve().parents[3]
FLAGS = ["-strict-concurrency=complete", "-warnings-as-errors", "-disable-upcoming-feature", "NonisolatedNonsendingByDefault"]


class BuildGraphTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="screenpin-build-policy-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        self.layout = json.loads((PROJECT / "config/quality/layout.json").read_text())

    def package(self):
        modules = {m["name"]: m for m in self.layout["modules"] if m["name"] != "ScreenPinApp"}
        return {"dependencies": [], "swiftLanguageVersions": ["6"], "products": [{"name": name, "targets": [name], "type": {"library": ["automatic"]}} for name in modules], "targets": [
            {"name": name, "type": "regular", "exclude": [],
             "dependencies": [{"byName": [n, None]} for n in module["allowed_imports"] if n in modules],
             "settings": [{"tool": "swift", "kind": {"defaultIsolation": {"_0": "nonisolated"}}},
                          {"tool": "swift", "kind": {"unsafeFlags": {"_0": FLAGS}}}]}
            for name, module in modules.items()]}

    def test_correct_package_graph_is_accepted(self):
        self.assertEqual(validate_package(self.root, self.layout, self.package()), [])

    def test_forbidden_real_package_edge_is_rejected(self):
        data = self.package()
        data["targets"][0]["dependencies"].append({"byName": ["ScreenPinMacPlatform", None]})
        self.assertTrue(validate_package(self.root, self.layout, data))

    def test_package_cannot_hide_sources(self):
        data = self.package();data["targets"][0]["exclude"] = ["Hidden.swift"]
        self.assertTrue(validate_package(self.root, self.layout, data))

    def objects(self):
        source = self.root / "App/ScreenPin/Composition/ScreenPinApp.swift"
        source.parent.mkdir(parents=True, exist_ok=True);source.write_text("struct Example {}")
        modules = [m["name"] for m in self.layout["modules"] if m["name"] != "ScreenPinApp"]
        objects = {"root": {"isa": "PBXGroup", "children": ["group", "product"]},
            "group": {"isa": "PBXGroup", "path": "ScreenPin", "children": ["source"]},
            "source": {"isa": "PBXFileReference", "path": "Composition/ScreenPinApp.swift"},
            "product": {"isa": "PBXFileReference", "path": "ScreenPin.app", "sourceTree": "BUILT_PRODUCTS_DIR"},
            "buildfile": {"isa": "PBXBuildFile", "fileRef": "source"},
            "phase": {"isa": "PBXSourcesBuildPhase", "files": ["buildfile"]},
            "app": {"isa": "PBXNativeTarget", "name": "ScreenPinApp", "buildPhases": ["phase"], "packageProductDependencies": modules}}
        objects.update({name: {"isa": "XCSwiftPackageProductDependency", "productName": name} for name in modules})
        return objects

    def test_explicit_xcode_membership_is_accepted(self):
        self.assertEqual(validate_pbx(self.root, self.layout, self.objects()), [])

    def test_missing_xcode_member_is_rejected(self):
        objects = self.objects();objects["phase"]["files"] = []
        self.assertTrue(validate_pbx(self.root, self.layout, objects))

    def test_one_source_does_not_pass_implementation_gate(self):
        path = self.root / "App/ScreenPin/Composition/ScreenPinApp.swift"
        path.parent.mkdir(parents=True);path.write_text("struct Example {}")
        errors, calls = run_implementation_gate(self.root, self.layout)
        self.assertTrue(errors);self.assertEqual(calls, [])

    def seed_gate(self):
        paths = REQUIRED + [
            "Packages/ScreenPinKit/Sources/ScreenPinCore/ScreenPinError.swift",
            "Packages/ScreenPinKit/Sources/ScreenPinApplication/Documents/DocumentStore.swift",
            "Packages/ScreenPinKit/Sources/ScreenPinImaging/Raster/ImagePipeline.swift",
            "Packages/ScreenPinKit/Sources/ScreenPinMacPlatform/Capture/ScreenCaptureService.swift"]
        for name in paths:
            path = self.root / name;path.parent.mkdir(parents=True, exist_ok=True);path.write_text("fixture")
        scheme = self.root / "App/ScreenPin.xcodeproj/xcshareddata/xcschemes/ScreenPin.xcscheme"
        scheme.write_text('<Scheme><TestAction><Testables><TestableReference skipped="NO"><BuildableReference BlueprintName="ScreenPinAppTests"/></TestableReference></Testables></TestAction></Scheme>')
        for name, owner in self.layout["test_roots"].items():
            if owner == "ScreenPinApp":continue
            path = self.root / name / "ExampleTests.swift";path.parent.mkdir(parents=True);path.write_text("fixture")

    def test_gate_runs_real_command_sequence_and_propagates_failure(self):
        self.seed_gate();calls = []
        def runner(command, **kwargs):
            calls.append(command)
            return subprocess.CompletedProcess(command, 1 if len(calls) == 2 else 0, "fixture", "")
        with patch("quality.build.production.check_effective_settings", return_value=[]):
            errors, evidence = run_implementation_gate(self.root, self.layout, runner)
        self.assertTrue(errors);self.assertEqual(len(evidence), 2)
        self.assertIn("test", calls[0]);self.assertIn("build-for-testing", calls[1])
        build_root = self.root.resolve() / "local-results/DerivedData/Build"
        self.assertIn(f"SYMROOT={build_root / 'Products'}", calls[1])
        self.assertIn(f"OBJROOT={build_root / 'Intermediates.noindex'}", calls[1])

    def test_conditional_build_settings_cannot_hide_release_drift(self):
        data = self.package()
        data["targets"][0]["settings"][0]["condition"] = {"config": "debug"}
        self.assertTrue(validate_package(self.root, self.layout, data))

    def test_duplicate_isolation_override_is_rejected(self):
        data = self.package()
        data["targets"][0]["settings"].append({"tool": "swift", "kind": {"defaultIsolation": {"_0": "MainActor"}}})
        self.assertTrue(validate_package(self.root, self.layout, data))

    def test_missing_package_product_is_rejected(self):
        data = self.package();data["products"].pop()
        self.assertTrue(validate_package(self.root, self.layout, data))

    def test_empty_xcode_settings_output_cannot_pass(self):
        result = subprocess.CompletedProcess([], 0, "[]", "")
        with patch("quality.build.xcode_graph.subprocess.run", return_value=result):
            self.assertTrue(check_effective_settings(self.root))
