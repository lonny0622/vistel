"""Content-addressed evidence with no dependency on a commit or on the output report itself."""
import hashlib
import json
from pathlib import Path


def fingerprint(root, paths, context=None):
    entries = {}
    for path in sorted(set(Path(p) for p in paths)):
        if not path.resolve().is_relative_to(root.resolve()):
            raise ValueError("Fingerprint input escapes project")
        if path.is_file():
            entries[path.relative_to(root).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    digest = hashlib.sha256(json.dumps({"files": entries, "context": context or {}}, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    return {"algorithm": "sha256", "digest": digest, "files": entries, "context": context or {}}


def quality_inputs(root, paths):
    fixed = [root / name for name in [".swift-format", ".swiftlint.yml", ".editorconfig", ".gitignore"]]
    generated_docs = [root / ("docs/" + name) for name in [
        "01-architecture/20261210-source-layout.md", "05-governance/20261210-coding-standards.md"]]
    controls = list((root / "config/quality").glob("*.json"))
    scripts = list((root / "scripts").rglob("*.py"))
    layout = json.loads((root / "config/quality/layout.json").read_text())
    artifacts = layout.get("artifact_roots", [])
    projects = [p for name in ["App", "Packages/ScreenPinKit"] for p in (root / name).rglob("*")
                if p.is_file() and p.name != ".DS_Store" and not any(p.relative_to(root).is_relative_to(a) for a in artifacts)]
    return paths + fixed + generated_docs + controls + scripts + projects


def source_context(root, layout):
    roots = [m["root"] for m in layout["modules"]] + list(layout["test_roots"]) + list(layout["tool_roots"])
    directories = sorted({str(p.relative_to(root)) for name in roots for p in (root / name).rglob("*") if p.is_dir()})
    return {"source_directories": directories}
