"""Check AST facts across conditions and verify exceptions cannot silently survive edits."""
import hashlib
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

from quality.swift.audit import collect_audits, check_safety
from quality.swift.tools import resolve_tools

PROJECT = Path(__file__).resolve().parents[3]


class SafetyTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="screenpin-ast-tests-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        self.path = self.root / "Example.swift"

    def inspect(self, source):
        self.path.write_text(source)
        return collect_audits(self.root, [self.path])

    def test_prohibited_syntax_in_all_branches(self):
        examples = {
            "uncheckedSendable": "final class Example: @unchecked Sendable {}",
            "preconcurrency": "@preconcurrency import Foundation",
            "unsafeIsolation": "nonisolated(unsafe) var state = 0",
            "optionalTry": "func load() { _ = try? missing() }",
            "emptyCatch": "func load() { do { try missing() } catch { /* reason */ } }",
            "detachedTask": "func load() { Task.detached {} }",
            "assumeIsolated": "func load() { MainActor.assumeIsolated {} }",
            "fatalError": "func load() { Swift.fatalError(\"fixture\") }",
        }
        for rule, source in examples.items():
            with self.subTest(rule=rule):
                audits = self.inspect("#if DEBUG\n" + source + "\n#endif\n")
                self.assertIn(rule, {issue["rule"] for issue in audits[0]["issues"]})
                self.assertTrue(check_safety(self.root, audits, {"schema_version": 1, "exceptions": []}))

    def test_comment_and_string_examples_are_not_unsafe_code(self):
        audits = self.inspect('// @unchecked Sendable; try?; Task.detached\nlet text = "fatalError()"\n')
        self.assertEqual(audits[0]["issues"], [])

    def test_unregistered_suppressions_are_rejected(self):
        audits = self.inspect('// swiftlint:disable:next force_unwrapping\nlet value = source!\n')
        self.assertTrue(check_safety(self.root, audits, {"schema_version": 1, "exceptions": []}))

    def exception(self, rule, line=1):
        (self.root / "Evidence.txt").write_text("isolated fixture evidence")
        source = self.path.read_text()
        return {"schema_version": 1, "exceptions": [{"id": "SP-EXC-0001", "path": "Example.swift", "rule": rule,
            "line": line, "line_sha256": hashlib.sha256(source.splitlines()[line - 1].encode()).hexdigest(),
            "file_sha256": hashlib.sha256(source.encode()).hexdigest(), "reason": "SDK boundary fixture only",
            "evidence": ["Evidence.txt"], "expires_on": "2070-01-01", "cleanup_trigger": "Remove when the SDK fixture changes"}]}

    def test_exact_registered_safety_exception_is_accepted(self):
        audits = self.inspect("func load() { _ = try? missing() } // SP-EXC-0001\n")
        self.assertEqual(check_safety(self.root, audits, self.exception("optionalTry")), [])

    def test_safety_exception_requires_exact_inline_id(self):
        for suffix in ("", " // SP-EXC-00010", " // SP-EXC-0002"):
            audits = self.inspect("func load() { _ = try? missing() }" + suffix + "\n")
            self.assertTrue(check_safety(self.root, audits, self.exception("optionalTry")))

    def test_edit_invalidates_existing_exception(self):
        self.inspect("func load() { _ = try? missing() } // SP-EXC-0001\n")
        exception = self.exception("optionalTry")
        audits = self.inspect("func load() { _ = try? missing() } // SP-EXC-0001\nlet changed = true\n")
        self.assertTrue(check_safety(self.root, audits, exception))

    def test_blanket_suppression_cannot_be_waived(self):
        audits = self.inspect("// swiftlint:disable all // SP-EXC-0001\n")
        self.assertTrue(check_safety(self.root, audits, self.exception("lintSuppression")))

    def test_registered_next_suppression_is_accepted(self):
        audits = self.inspect("// SP-EXC-0001\n// swiftlint:disable:next force_unwrapping\nlet value = source!\n")
        self.assertEqual(check_safety(self.root, audits, self.exception("lintSuppression", line=2)), [])

    def test_initializer_parameter_limit_is_actually_enforced(self):
        parameters = ", ".join("argument%d: Int" % index for index in range(7))
        audits = self.inspect("struct Example { init(" + parameters + ") {} }\n")
        self.assertIn("initializerParameters", {issue["rule"] for issue in audits[0]["issues"]})

    def test_registered_formatter_suppression_is_accepted(self):
        audits = self.inspect("// SP-EXC-0001\n// swift-format-ignore\nlet   value=1\n")
        self.assertEqual(check_safety(self.root, audits, self.exception("formatSuppression", line=2)), [])

    def test_explanatory_comments_are_not_suppression_directives(self):
        audits = self.inspect("// Do not use swiftlint:disable without a reason.\n// Never use swift-format-ignore-file.\nlet value = 1\n")
        self.assertEqual(audits[0]["issues"], [])

    def test_registered_suppression_is_accepted_by_real_pinned_swiftlint(self):
        policy = json.loads((PROJECT / "config/quality/policy.json").read_text())
        lint, _, errors = resolve_tools(PROJECT, policy)
        self.assertEqual(errors, [])
        command = [lint, "lint", "--quiet", "--no-cache", "--reporter", "json", "--config", str(PROJECT / ".swiftlint.yml"), str(self.path)]
        self.path.write_text('let value: Int = Int("1")!\n')
        baseline = subprocess.run(command, capture_output=True, text=True)
        self.assertIn("force_unwrapping", {x["rule_id"] for x in json.loads(baseline.stdout)})
        self.path.write_text('// SP-EXC-0001\n// swiftlint:disable:next force_unwrapping\nlet value: Int = Int("1")!\n')
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stderr, "")
        self.assertEqual(json.loads(result.stdout), [])

    def test_trailing_id_lint_suppression_is_rejected(self):
        audits = self.inspect("// swiftlint:disable:next force_unwrapping // SP-EXC-0001\nlet value = source!\n")
        self.assertTrue(check_safety(self.root, audits, self.exception("lintSuppression")))
