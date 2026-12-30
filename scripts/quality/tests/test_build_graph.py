"""Verify real graph validators and that an implementation gate cannot omit build/tests."""
import copy
import json
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from quality.build.package_graph import validate_package
from quality.build.release import check_identity, inspect_product
from check_release import validate_distribution
from quality.build.xcode_graph import validate_pbx, check_effective_settings
from quality.build.production import REQUIRED, run_implementation_gate

PROJECT = Path(__file__).resolve().parents[3]
FLAGS = ["-strict-concurrency=complete", "-warnings-as-errors", "-disable-upcoming-feature", "NonisolatedNonsendingByDefault"]


class BuildGraphTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="vistel-build-policy-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        self.layout = json.loads((PROJECT / "config/quality/layout.json").read_text())

    def package(self):
        modules = {m["name"]: m for m in self.layout["modules"] if m["name"] != "VistelApp"}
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
        data["targets"][0]["dependencies"].append({"byName": ["VistelMacPlatform", None]})
        self.assertTrue(validate_package(self.root, self.layout, data))

    def test_package_cannot_hide_sources(self):
        data = self.package();data["targets"][0]["exclude"] = ["Hidden.swift"]
        self.assertTrue(validate_package(self.root, self.layout, data))

    def objects(self):
        source = self.root / "App/Vistel/Composition/VistelApp.swift"
        source.parent.mkdir(parents=True, exist_ok=True);source.write_text("struct Example {}")
        modules = [m["name"] for m in self.layout["modules"] if m["name"] != "VistelApp"]
        objects = {"root": {"isa": "PBXGroup", "children": ["group", "product"]},
            "group": {"isa": "PBXGroup", "path": "Vistel", "children": ["source"]},
            "source": {"isa": "PBXFileReference", "path": "Composition/VistelApp.swift"},
            "product": {"isa": "PBXFileReference", "path": "Vistel.app", "sourceTree": "BUILT_PRODUCTS_DIR"},
            "buildfile": {"isa": "PBXBuildFile", "fileRef": "source"},
            "phase": {"isa": "PBXSourcesBuildPhase", "files": ["buildfile"]},
            "app": {"isa": "PBXNativeTarget", "name": "VistelApp", "buildPhases": ["phase"], "packageProductDependencies": modules}}
        objects.update({name: {"isa": "XCSwiftPackageProductDependency", "productName": name} for name in modules})
        return objects

    def test_explicit_xcode_membership_is_accepted(self):
        self.assertEqual(validate_pbx(self.root, self.layout, self.objects()), [])

    def test_missing_xcode_member_is_rejected(self):
        objects = self.objects();objects["phase"]["files"] = []
        self.assertTrue(validate_pbx(self.root, self.layout, objects))

    def test_one_source_does_not_pass_implementation_gate(self):
        path = self.root / "App/Vistel/Composition/VistelApp.swift"
        path.parent.mkdir(parents=True);path.write_text("struct Example {}")
        errors, calls = run_implementation_gate(self.root, self.layout)
        self.assertTrue(errors);self.assertEqual(calls, [])

    def seed_gate(self):
        paths = REQUIRED + [
            "Packages/VistelKit/Sources/VistelCore/VistelError.swift",
            "Packages/VistelKit/Sources/VistelApplication/Documents/DocumentStore.swift",
            "Packages/VistelKit/Sources/VistelImaging/Raster/ImagePipeline.swift",
            "Packages/VistelKit/Sources/VistelMacPlatform/Capture/ScreenCaptureService.swift"]
        for name in paths:
            path = self.root / name;path.parent.mkdir(parents=True, exist_ok=True);path.write_text("fixture")
        scheme = self.root / "App/Vistel.xcodeproj/xcshareddata/xcschemes/Vistel.xcscheme"
        scheme.write_text('<Scheme><TestAction><Testables><TestableReference skipped="NO"><BuildableReference BlueprintName="VistelAppTests"/></TestableReference></Testables></TestAction></Scheme>')
        for name, owner in self.layout["test_roots"].items():
            if owner == "VistelApp":continue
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
        build_root = self.root.resolve() / "local-results/DerivedData.noindex/Build"
        self.assertIn(f"SYMROOT={build_root / 'Products'}", calls[1])
        self.assertIn(f"OBJROOT={build_root / 'Intermediates.noindex'}", calls[1])

    def test_gate_checks_both_products_before_host_tests(self):
        self.seed_gate()
        def runner(command, **kwargs):
            return subprocess.CompletedProcess(command, 0, "", "")
        with patch("quality.build.production.check_effective_settings", return_value=[]), patch(
                "quality.build.production.inspect_product", return_value=([], {})) as inspected:
            errors, evidence = run_implementation_gate(self.root, self.layout, runner)
        self.assertEqual(errors, [])
        self.assertEqual([call.args[1] for call in inspected.call_args_list], ["Debug", "Release"])
        self.assertEqual([item["command"][-1] for item in evidence[1:]],
                         ["build-for-testing", "build", "test-without-building"])
        self.assertIn("Release", evidence[2]["command"])

    def test_release_cannot_use_debug_identity_or_diagnostics(self):
        settings = {"PRODUCT_BUNDLE_IDENTIFIER": "local.snaprill.screenpin.preview",
                    "ENABLE_HARDENED_RUNTIME": "YES"}
        self.assertEqual(check_identity(settings, "Release", "VistelApp"), [])
        for key, value in [("PRODUCT_BUNDLE_IDENTIFIER", "local.snaprill.screenpin.development"),
                           ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "OTHER VISTEL_DEVELOPMENT"),
                           ("ENABLE_HARDENED_RUNTIME", "NO"), ("ENABLE_TESTABILITY", "YES")]:
            with self.subTest(key=key):
                self.assertTrue(check_identity({**settings, key: value}, "Release", "VistelApp"))

    def test_product_checks_compiled_flags_and_generated_plist(self):
        bundle = self.root / "Vistel.app"
        folder = bundle / "Contents/MacOS"
        folder.mkdir(parents=True)
        binary = folder / "Vistel"
        plist = folder.parent / "Info.plist"
        info = {"CFBundleIdentifier": "local.snaprill.screenpin.preview", "CFBundleExecutable": "Vistel",
                "CFBundleName": "Vistel", "CFBundleDisplayName": "Vistel", "CFBundleIconFile": "AppIcon",
                "CFBundlePackageType": "APPL", "LSUIElement": True, "LSMinimumSystemVersion": "14.4",
                "CFBundleVersion": "1", "CFBundleShortVersionString": "0.1.0"}
        self.assertTrue(inspect_product(bundle, "Release")[0])
        plist.write_bytes(plistlib.dumps(info))
        binary.write_bytes(b"clean")
        self.assertEqual(inspect_product(bundle, "Release")[0], [])
        for key in ("CFBundleName", "CFBundleDisplayName", "CFBundleIconFile"):
            plist.write_bytes(plistlib.dumps({**info, key: "Wrong"}))
            self.assertIn("Release: incorrect " + key, inspect_product(bundle, "Release")[0])
        plist.write_bytes(plistlib.dumps(info))
        for leak in (b"--check-screen-recording", b"--check-scroll-access", b"local.snaprill.screenpin.development"):
            binary.write_bytes(leak)
            self.assertTrue(inspect_product(bundle, "Release")[0])
        binary.write_bytes(b"clean")
        info["CFBundleIdentifier"] = "local.snaprill.screenpin.development"
        plist.write_bytes(plistlib.dumps(info))
        self.assertTrue(inspect_product(bundle, "Release")[0])
        self.assertTrue(inspect_product(bundle, "Debug")[0])
        (folder / "Vistel.debug.dylib").write_bytes(b"--check-screen-recording --check-scroll-access")
        self.assertEqual(inspect_product(bundle, "Debug")[0], [])

    def test_distribution_rejects_local_identity_missing_ticket_or_wrong_team(self):
        bundle = self.root / "Vistel.app"
        team = "TESTTEAM01"
        identifier = "org.example.fixture"
        details = ("Identifier=" + identifier + "\nTeamIdentifier=" + team
                   + "\nAuthority=Developer ID Application: fixture\nCodeDirectory flags=0x10000(runtime)\nTimestamp=test")
        calls = []
        def run(command, **kwargs):
            calls.append(command)
            return subprocess.CompletedProcess(command, int("stapler" in command), "", details)
        with patch("check_release.inspect_product", return_value=([], {})):
            for local in ("local.snaprill.screenpin.development", "local.snaprill.screenpin.preview"):
                self.assertTrue(validate_distribution(bundle, local, team, run)[0])
            self.assertFalse(calls)
            issues, _ = validate_distribution(bundle, identifier, "BADTEAM000", run)
            self.assertIn("identity", issues[0])
            issues, _ = validate_distribution(bundle, identifier, team, run)
            self.assertIn("ticket", issues[0])
            self.assertFalse(any("spctl" in call[0] for call in calls))
            for deny in (True, False):
                def assess(command, **kwargs):
                    calls.append(command)
                    return subprocess.CompletedProcess(command, int(deny and "--assess" in command), "", details)
                issues, _ = validate_distribution(bundle, identifier, team, assess)
                self.assertIn("--assess", calls[-1])
                self.assertEqual(issues, ["Failed distribution check: assessment"] if deny else [])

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
