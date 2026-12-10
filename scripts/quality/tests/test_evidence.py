"""A reported result must become stale when its actual checked inputs change."""
import tempfile
import unittest
from pathlib import Path
from quality.evidence import fingerprint


class EvidenceTests(unittest.TestCase):
    def test_content_change_changes_digest(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            path = root / "Input.txt"
            path.write_text("before")
            first = fingerprint(root, [path])
            path.write_text("after")
            self.assertNotEqual(first["digest"], fingerprint(root, [path])["digest"])

    def test_input_order_does_not_change_digest(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            one, two = root / "One", root / "Two"
            one.write_text("one");two.write_text("two")
            self.assertEqual(fingerprint(root, [one, two]), fingerprint(root, [two, one]))
