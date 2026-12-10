"""Prove pinned lint/format tools reject deliberately invalid samples. Never execute Swift."""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from quality.swift.tools import resolve_tools

PROJECT = Path(__file__).resolve().parents[3]


class SwiftRuleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        policy = json.loads((PROJECT / "config/quality/policy.json").read_text())
        cls.lint, _, errors = resolve_tools(PROJECT, policy)
        if errors:
            raise RuntimeError(str(errors))

    def assert_rule_rejects(self, source, rule):
        with tempfile.TemporaryDirectory(prefix="screenpin-rule-tests-") as folder:
            path = Path(folder) / "Violation.swift"
            path.write_text(source)
            result = subprocess.run([self.lint, "lint", "--quiet", "--no-cache", "--reporter", "json",
                                     "--config", str(PROJECT / ".swiftlint.yml"), str(path)],
                                    capture_output=True, text=True)
        diagnostics = json.loads(result.stdout)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(any(x["rule_id"] == rule and x["severity"] == "Error" for x in diagnostics), diagnostics)

    def test_force_unwrap_is_error(self):
        self.assert_rule_rejects("let candidate: Int? = nil\nlet value = candidate!\n", "force_unwrapping")

    def test_long_function_is_error(self):
        statements = "\n".join("    let sample%d = %d" % (x, x) for x in range(70))
        self.assert_rule_rejects("func transform() {\n" + statements + "\n}\n", "function_body_length")

    def test_large_type_is_error(self):
        properties = "\n".join("    var property%d = 0" % x for x in range(360))
        self.assert_rule_rejects("struct Oversized {\n" + properties + "\n}\n", "type_body_length")

    def test_long_file_is_error_even_if_only_comments(self):
        self.assert_rule_rejects("// fixture comment\n" * 510, "file_length")

    def test_many_parameters_are_error(self):
        params = ", ".join("argument%d: Int" % x for x in range(7))
        self.assert_rule_rejects("func compute(" + params + ") {}\n", "function_parameter_count")

    def test_complex_branching_is_error(self):
        branches = "\n".join("    if value == %d { print(value) }" % x for x in range(15))
        self.assert_rule_rejects("func branch(value: Int) {\n" + branches + "\n}\n", "cyclomatic_complexity")

    def test_deep_type_nesting_is_error(self):
        self.assert_rule_rejects("struct LevelOne { struct LevelTwo { struct LevelThree { struct LevelFour { struct LevelFive {} } } } }", "nesting")

    def test_formatter_rejects_unformatted_source(self):
        result = subprocess.run(["xcrun", "swift-format", "lint", "--strict", "--configuration",
                                 str(PROJECT / ".swift-format")], input="struct Example{let value=1}\n",
                                capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
