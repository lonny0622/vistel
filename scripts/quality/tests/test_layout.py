"""Exercise real structural failures using isolated source trees, without touching product files."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from quality.structure.layout import check_directories, check_graph, check_imports, check_membership

PROJECT = Path(__file__).resolve().parents[3]


class LayoutTests(unittest.TestCase):
    def setUp(self):
        self.sandbox = tempfile.TemporaryDirectory(prefix="screenpin-layout-tests-")
        self.addCleanup(self.sandbox.cleanup)
        self.root = Path(self.sandbox.name).resolve()
        self.layout = json.loads((PROJECT / "config/quality/layout.json").read_text())
        self.module = self.layout["modules"][1]

    def make_source(self, relative, source="struct Placeholder {}\n"):
        path = self.root / self.module["root"] / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source)
        return path

    def test_core_cannot_import_appkit(self):
        path = self.make_source("Geometry/PixelGeometry.swift", "import AppKit\n")
        self.assertTrue(any("forbidden import AppKit" in x for x in check_imports(self.root, [path], self.layout)))

    def test_comments_and_strings_do_not_create_fake_imports(self):
        path = self.make_source("Geometry/PixelGeometry.swift", 'import Foundation\n// import AppKit\nlet text = "import AppKit"\n')
        self.assertEqual(check_imports(self.root, [path], self.layout), [])

    def test_multiline_import_does_not_bypass_layer_check(self):
        path = self.make_source("Geometry/PixelGeometry.swift", "import\nAppKit\n")
        self.assertTrue(any("AppKit" in x for x in check_imports(self.root, [path], self.layout)))

    def test_unregistered_files_are_rejected(self):
        path = self.make_source("Geometry/Utils.swift")
        errors, _ = check_membership(self.root, [path], self.layout)
        self.assertTrue(any("unregistered" in x for x in errors))

    def test_module_cycles_are_rejected(self):
        self.module["allowed_imports"].append("ScreenPinApplication")
        self.assertTrue(any("cycle" in x for x in check_graph(self.layout)))

    def test_leaf_capacity_is_enforced(self):
        paths = [self.make_source("Documents/Item%d.swift" % index) for index in range(13)]
        errors, _ = check_directories(self.root, paths, self.layout)
        self.assertTrue(any("swift_files=13" in x for x in errors))

    def test_deep_paths_are_rejected(self):
        path = self.make_source("One/Two/Three/Four/Five/Example.swift")
        errors, _ = check_directories(self.root, [path], self.layout)
        self.assertTrue(any("too deep" in x for x in errors))

    def test_design_sources_cannot_pass_production_gate(self):
        # Keep this valid after real product sources are implemented: test an isolated empty repo.
        subprocess.run(["git", "init", "-b", "main", "--quiet"], cwd=self.root, check=True)
        shutil.copytree(PROJECT / "scripts", self.root / "scripts", ignore=shutil.ignore_patterns("__pycache__"))
        shutil.copytree(PROJECT / "config", self.root / "config")
        for relative in [".swift-format", ".swiftlint.yml",
                         "docs/01-architecture/20261210-source-layout.md",
                         "docs/05-governance/20261210-coding-standards.md"]:
            destination = self.root / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(PROJECT / relative, destination)
        from quality.swift.tools import resolve_tools
        policy = json.loads((PROJECT / "config/quality/policy.json").read_text())
        lint, _, errors = resolve_tools(PROJECT, policy)
        self.assertEqual(errors, [])
        # Rebuild the catalog for this source-free fixture before testing the production gate.
        from quality.configuration import check_generated
        check_generated(self.root, policy, self.layout, write=True)
        self.assertEqual(check_generated(self.root, policy, self.layout), [])
        environment = dict(os.environ, SWIFTLINT_BIN=lint)
        result = subprocess.run([sys.executable, str(self.root / "scripts/check_quality.py"),
                                 "--require-production"], capture_output=True, text=True, env=environment)
        report = json.loads(result.stdout)
        self.assertEqual(report["production_swift_files"], 0)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(any("Implementation gate missing" in error for error in report["errors"]))

    def test_inactive_debug_import_cannot_bypass_layering(self):
        path = self.make_source("Geometry/PixelGeometry.swift", "#if DEBUG\nimport AppKit\n#else\nimport Foundation\n#endif\n")
        self.assertTrue(any("AppKit" in x for x in check_imports(self.root, [path], self.layout)))

    def test_nested_build_folder_is_still_scanned(self):
        from quality.structure.layout import swift_files
        path = self.make_source("build/Hidden.swift")
        self.assertIn(path, swift_files(self.root, self.layout))

    def test_non_swift_source_is_rejected(self):
        path = self.root / "App/ScreenPin/Hidden.m"
        path.parent.mkdir(parents=True)
        path.write_text("void hidden(void) {}")
        errors, _ = check_membership(self.root, [], self.layout)
        self.assertTrue(any("non-Swift" in error for error in errors))
