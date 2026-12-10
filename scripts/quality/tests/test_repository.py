"""Reproduce source omission caused by broad artifact ignore patterns."""
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from quality.repository import check_repository_inputs


class RepositoryTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="screenpin-git-visibility-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        subprocess.run(["git", "init", "-b", "main", "--quiet"], cwd=self.root, check=True)
        self.source = self.root / "scripts/quality/build/production.py"
        self.source.parent.mkdir(parents=True)
        self.source.write_text("# maintained check fixture\n")

    def check_visibility(self):
        with patch("quality.repository.quality_inputs", return_value=[self.source]):
            return check_repository_inputs(self.root, [])

    def test_untracked_maintained_source_is_visible(self):
        self.assertEqual(self.check_visibility(), [])

    def test_nested_build_ignore_is_rejected(self):
        (self.root / ".gitignore").write_text("build/\n")
        self.assertTrue(self.check_visibility())

    def test_root_build_ignore_preserves_check_source(self):
        (self.root / ".gitignore").write_text("/build/\n")
        self.assertEqual(self.check_visibility(), [])
