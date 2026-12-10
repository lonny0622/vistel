"""Apply source membership/capacity rules; source contents are audited by SwiftSyntax."""
from pathlib import Path

from .schema import validate_schema
from ..swift.audit import collect_audits

# Exact repository-root artifact paths, never directory names at arbitrary depth.
DEFAULT_ARTIFACTS = [".git", "local-results", "build", "dist", "DerivedData", "Packages/ScreenPinKit/.build", ".multi-model-dev", "private"]
OTHER_LANGUAGES = {".m", ".mm", ".c", ".cc", ".cpp", ".h", ".metal"}


def excluded(path, root, artifacts):
    relative = path.relative_to(root)
    return any(relative.is_relative_to(Path(p)) for p in artifacts)


def swift_files(root, layout=None):
    artifacts = layout["artifact_roots"] if layout else DEFAULT_ARTIFACTS
    return sorted(p for p in root.rglob("*.swift") if not excluded(p, root, artifacts))


def module_for(path, layout):
    for module in layout["modules"]:
        if path.is_relative_to(Path(module["root"])):return module, False
    for folder, name in layout["test_roots"].items():
        if path.is_relative_to(Path(folder)):return next(m for m in layout["modules"] if m["name"] == name), True
    return None, False


def known_paths(module):
    return {Path(folder["path"]) / name for folder in module["directories"] for name in folder["files"]}


def check_membership(root, paths, layout):
    from .schema import FILE
    errors, production = [], 0
    for path in paths:
        rel = path.relative_to(root)
        if path.is_symlink() or not path.resolve().is_relative_to(root.resolve()):
            errors.append(str(rel) + ": Swift sources must not be symlinks");continue
        module, is_test = module_for(rel, layout)
        if module and not is_test:
            production += 1
            if rel.relative_to(module["root"]) not in known_paths(module):errors.append(str(rel) + ": unregistered production file")
        elif not module and rel != Path("Packages/ScreenPinKit/Package.swift"):
            for folder, files in layout["tool_files"].items():
                if rel.is_relative_to(folder) and str(rel.relative_to(folder)) not in files:errors.append(str(rel) + ": unregistered tool source")
            if not any(rel.is_relative_to(Path(x)) for x in list(layout["research_roots"]) + list(layout["tool_roots"])):errors.append(str(rel) + ": Swift file outside declared roots")
        if path.name != "Package.swift" and not FILE.fullmatch(path.name):errors.append(str(rel) + ": Swift file must use TypeName[+Protocol].swift")
    for path in root.rglob("*"):
        if path.suffix in OTHER_LANGUAGES and not excluded(path, root, layout["artifact_roots"]):errors.append(str(path.relative_to(root)) + ": non-Swift source is not registered for this project")
    return errors, production


def check_graph(layout):
    graph = {m["name"]: set(m["allowed_imports"]) for m in layout["modules"]}
    visiting, visited, errors = set(), set(), []
    def visit(name):
        if name in visiting:errors.append("Module dependency cycle at " + name);return
        if name in visited:return
        visiting.add(name)
        for child in graph[name] & graph.keys():visit(child)
        visiting.remove(name);visited.add(name)
    for name in graph:visit(name)
    return errors


def check_directories(root, paths, layout):
    errors, warnings, limits = [], [], layout["directory_limits"]
    roots = [m["root"] for m in layout["modules"]] + list(layout["test_roots"])
    for relative in roots:
        base = root / relative
        owned = [p for p in paths if p.is_relative_to(base)]
        folders = {p.parent for p in owned}
        for path in owned:
            if len(path.parent.relative_to(base).parts) > limits["relative_depth_error"]:errors.append(str(path.relative_to(root)) + ": source directory too deep")
            folders.update(x for x in path.parents if x.is_relative_to(base))
        for folder in folders:
            for name, count in [("swift_files", sum(p.parent == folder for p in owned)), ("child_directories", sum(p.is_dir() for p in folder.iterdir()))]:
                message = str(folder.relative_to(root)) + ": " + name + "=" + str(count)
                if count > limits[name + "_error"]:errors.append(message)
                elif count > limits[name + "_warning"]:warnings.append(message)
    return errors, warnings


def check_imports(root, paths, layout, audits=None):
    errors = []
    for audit in audits if audits is not None else collect_audits(root, paths):
        path = Path(audit["path"]);module, is_test = module_for(path.relative_to(root), layout)
        allowed = set(module["allowed_imports"]) if module else None
        if is_test:allowed.update([module["name"], "XCTest", "Testing"])
        if path.name == "Package.swift":allowed = {"PackageDescription"}
        for folder, imports in layout["tool_roots"].items():
            if path.is_relative_to(root / folder):allowed = set(imports)
        if allowed is None:continue
        for forbidden in set(audit["imports"]) - allowed:errors.append(str(path.relative_to(root)) + ": forbidden import " + forbidden)
    return errors


def validate_layout(root, paths, layout, audits=None):
    errors = validate_schema(layout)
    if errors:return {"production_swift_files": 0, "swift_files": len(paths), "errors": errors, "warnings": []}
    more, count = check_membership(root, paths, layout);errors.extend(more);errors.extend(check_graph(layout))
    more, warnings = check_directories(root, paths, layout);errors.extend(more)
    errors.extend(check_imports(root, paths, layout, audits))
    return {"production_swift_files": count, "swift_files": len(paths), "errors": errors, "warnings": warnings}
