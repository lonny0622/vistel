"""Validate the finite source catalog before trusting its module or SDK allowlists."""
import re
from pathlib import PurePosixPath

NAME = re.compile(r"[A-Z][A-Za-z0-9]*")
FILE = re.compile(r"[A-Z][A-Za-z0-9]*(?:\+[A-Z][A-Za-z0-9]*)?\.swift")


def safe_relative(value):
    return isinstance(value, str) and value != "" and not PurePosixPath(value).is_absolute() and ".." not in PurePosixPath(value).parts


def _validate_schema(layout):
    errors = []
    required = {"schema_version", "modules", "test_roots", "research_roots", "tool_roots", "directory_limits",
                "artifact_roots", "sdk_modules", "allowed_source_extensions", "tool_files"}
    if not isinstance(layout, dict) or set(layout) != required or layout.get("schema_version") != 1:
        return ["layout.json: invalid schema or unknown keys"]
    modules = layout["modules"]
    if not isinstance(modules, list) or not modules:
        return ["layout.json: modules must be a nonempty array"]
    names = [m.get("name") for m in modules if isinstance(m, dict)]
    if len(names) != len(modules) or any(not isinstance(x, str) or not NAME.fullmatch(x) for x in names) or len(set(names)) != len(names):
        return ["layout.json: invalid or duplicate module names"]
    roots = []
    for module in modules:
        errors.extend(validate_module(module, names, layout))
        roots.append(module.get("root", ""))
    for field in ["test_roots", "tool_roots"]:
        if not isinstance(layout[field], dict):
            errors.append("layout.json: " + field + " must be a map")
            continue
        roots.extend(layout[field])
        for path, value in layout[field].items():
            if not safe_relative(path):errors.append("Invalid root: " + str(path))
            if field == "test_roots" and value not in names:errors.append("Unknown test target: " + str(value))
            if field == "tool_roots" and (not isinstance(value, list) or set(value) - set(layout["sdk_modules"])):errors.append("Invalid tool imports")
    for field in ["research_roots", "artifact_roots"]:
        if not isinstance(layout[field], list) or any(not safe_relative(p) for p in layout[field]):errors.append("Invalid " + field)
    for index, one in enumerate(roots):
        for two in roots[index + 1:]:
            if PurePosixPath(one).is_relative_to(two) or PurePosixPath(two).is_relative_to(one):errors.append("Overlapping source roots")
    for source in roots:
        if any(PurePosixPath(source).is_relative_to(a) or PurePosixPath(a).is_relative_to(source) for a in layout["artifact_roots"]):errors.append("Artifact exclusion overlaps a source root")
    if layout["allowed_source_extensions"] != [".swift"]:errors.append("Only Swift product sources are supported")
    return errors


def validate_module(module, names, layout):
    if set(module) != {"name", "root", "allowed_imports", "directories"}:
        return ["Invalid module fields"]
    errors, known, directories = [], set(), set()
    if not safe_relative(module["root"]):errors.append("Invalid module root")
    allowed = module["allowed_imports"]
    if not isinstance(allowed, list) or len(set(allowed)) != len(allowed) or any(x not in names + layout["sdk_modules"] for x in allowed):errors.append("Unknown import in " + module["name"])
    for folder in module["directories"]:
        path = folder.get("path")
        if set(folder) != {"path", "files"} or not safe_relative(path) or path in directories:
            errors.append("Invalid or duplicate catalog directory");continue
        if path.casefold() in {x.casefold() for x in directories}:errors.append("Case-insensitive catalog directory collision")
        directories.add(path)
        if path != "." and any(not NAME.fullmatch(p) for p in PurePosixPath(path).parts):errors.append("Invalid source directory name: " + path)
        if len(PurePosixPath(path).parts) > layout["directory_limits"]["relative_depth_error"]:errors.append("Catalog path too deep")
        for name, purpose in folder["files"].items():
            key = str(PurePosixPath(path) / name).casefold()
            if not FILE.fullmatch(name) or not isinstance(purpose, str) or not purpose.strip() or key in known:errors.append("Invalid/duplicate catalog file: " + name)
            known.add(key)
        if not folder["files"]:errors.append("Empty catalog directory")
        if len(folder["files"]) > layout["directory_limits"]["swift_files_warning"]:errors.append("Catalog leaf exceeds organizing threshold: " + path)
    children = {}
    for path in directories:
        parts = PurePosixPath(path).parts
        for index in range(len(parts)):
            children.setdefault(parts[:index], set()).add(parts[index])
    if any(len(x) > layout["directory_limits"]["child_directories_warning"] for x in children.values()):errors.append("Catalog has too many direct subdirectories")
    return errors


def validate_schema(layout):
    try:
        errors = _validate_schema(layout)
        if type(layout.get("schema_version")) is not int:errors.append("Invalid schema version type")
        for key in ["sdk_modules", "research_roots", "artifact_roots"]:
            values = layout[key]
            if not isinstance(values, list) or any(not isinstance(x, str) for x in values) or len(set(values)) != len(values):errors.append("Invalid list: " + key)
        expected = {"swift_files_warning", "swift_files_error", "child_directories_warning", "child_directories_error", "relative_depth_error"}
        limits = layout["directory_limits"]
        if set(limits) != expected or any(type(x) is not int or x < 1 for x in limits.values()):errors.append("Invalid directory limits")
        if limits["swift_files_warning"] >= limits["swift_files_error"] or limits["child_directories_warning"] >= limits["child_directories_error"]:errors.append("Invalid threshold order")
        if set(layout["tool_files"]) != set(layout["tool_roots"]):errors.append("Tool catalog roots differ")
        for files in layout["tool_files"].values():
            if not isinstance(files, dict) or any(not FILE.fullmatch(k) or not v for k, v in files.items()):errors.append("Invalid tool catalog")
        roots = [m["root"] for m in layout["modules"]] + list(layout["test_roots"]) + list(layout["tool_roots"])
        if len({x.casefold() for x in roots}) != len(roots):errors.append("Case-insensitive root collision")
        return errors
    except (KeyError, TypeError, ValueError, AttributeError):
        return ["layout.json: malformed schema (types/fields)"]
