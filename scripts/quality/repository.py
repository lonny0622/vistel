"""Ensure maintained review/check inputs survive Git-visible imports and commits."""
import subprocess

from .evidence import quality_inputs


def check_repository_inputs(root, paths):
    if not (root / ".git").exists():
        return ["Independent Git repository required for reviewable inputs"]
    listed = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=root
    ).decode().split("\0")
    visible = set(listed) - {""}
    maintained = quality_inputs(root, paths) + [root / ".gitignore", root / "README.md", root / "AGENTS.md"]
    maintained += [p for p in (root / "docs").rglob("*") if p.is_file() and p.suffix in {".md", ".json", ".txt"}]
    expected = {p.relative_to(root).as_posix() for p in maintained if p.is_file()}
    return ["Maintained input is hidden from Git/review: " + name for name in sorted(expected - visible)]
