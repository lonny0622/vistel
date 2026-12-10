"""Exercise malformed catalog inputs before any source or build tools run."""
import copy
import json
import unittest
from pathlib import Path
from quality.structure.schema import validate_schema

PROJECT = Path(__file__).resolve().parents[3]


class CatalogTests(unittest.TestCase):
    def setUp(self):
        self.layout = json.loads((PROJECT / "config/quality/layout.json").read_text())

    def test_current_catalog_is_valid(self):
        self.assertEqual(validate_schema(self.layout), [])

    def test_typo_in_project_import_is_rejected(self):
        self.layout["modules"][2]["allowed_imports"].append("ScreenPinImagni")
        self.assertTrue(validate_schema(self.layout))

    def test_invalid_types_fail_closed(self):
        for field in ["modules", "test_roots", "sdk_modules", "directory_limits"]:
            with self.subTest(field=field):
                candidate = copy.deepcopy(self.layout)
                candidate[field] = None
                self.assertTrue(validate_schema(candidate))

    def test_bad_filename_is_rejected(self):
        self.layout["modules"][0]["directories"][0]["files"]["bad-file.swift"] = "bad fixture"
        self.assertTrue(validate_schema(self.layout))

    def test_catalog_overcapacity_is_rejected(self):
        folder = self.layout["modules"][0]["directories"][0]
        folder["files"] = {"Item%d.swift" % index: "fixture" for index in range(9)}
        self.assertTrue(validate_schema(self.layout))

    def test_source_cannot_be_hidden_by_artifact_root(self):
        self.layout["artifact_roots"].append(self.layout["modules"][0]["root"])
        self.assertTrue(validate_schema(self.layout))
