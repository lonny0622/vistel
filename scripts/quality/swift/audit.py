"""Build the toolchain-matched SwiftSyntax helper and apply narrowly registered exceptions."""
import hashlib
import json
import re
import subprocess
from datetime import date
from pathlib import Path

from ..evidence import fingerprint

RULES = {"uncheckedSendable", "preconcurrency", "unsafeIsolation", "optionalTry", "emptyCatch",
         "fatalError", "assumeIsolated", "detachedTask", "initializerParameters", "lintSuppression", "formatSuppression"}


def audit_binary(root):
    compiler = Path(subprocess.check_output(["xcrun", "--find", "swiftc"], text=True).strip())
    host = compiler.parent.parent / "lib/swift/host"
    sources = sorted((root / "tools/SourceAudit").glob("*.swift"))
    version = subprocess.check_output([str(compiler), "--version"], text=True, stderr=subprocess.PIPE)
    key = hashlib.sha256((fingerprint(root, sources)["digest"] + version).encode()).hexdigest()
    folder = root / "local-results/source-audit" / key
    binary = folder / "source-audit"
    if not binary.exists():
        folder.mkdir(parents=True, exist_ok=True)
        command = [str(compiler), "-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete",
                   "-warnings-as-errors", "-default-isolation", "nonisolated", "-I", str(host),
                   "-L", str(host), "-Xlinker", "-rpath", "-Xlinker", str(host)]
        subprocess.run(command + [str(p) for p in sources] + ["-o", str(binary)], check=True, capture_output=True)
    return binary


def collect_audits(root, paths):
    if not paths:
        return []
    project = Path(__file__).resolve().parents[3]
    policy = json.loads((project / "config/quality/policy.json").read_text())
    request = {"paths": [str(p) for p in paths], "maximumParameters": policy["metrics"]["function_parameter_count"]["error"]}
    result = subprocess.run([str(audit_binary(project))], input=json.dumps(request),
                            text=True, capture_output=True, check=True)
    return json.loads(result.stdout)


def validate_exceptions(root, data):
    errors, identifiers, locations = [], set(), set()
    if not isinstance(data, dict) or set(data) != {"schema_version", "exceptions"} or data.get("schema_version") != 1 or not isinstance(data.get("exceptions"), list):
        return ["Invalid exception registry schema"]
    for item in data.get("exceptions", []):
        try:
            required = {"id", "path", "rule", "line", "line_sha256", "file_sha256", "reason", "evidence", "expires_on", "cleanup_trigger"}
            if set(item) != required or not re.fullmatch(r"SP-EXC-\d{4}", item["id"]):
                raise ValueError("invalid fields or ID")
            path = Path(item["path"])
            if path.is_absolute() or ".." in path.parts or not (root / path).resolve().is_relative_to(root.resolve()) or not (root / path).is_file():
                raise ValueError("invalid path")
            key = item["path"], item["rule"], item["line"]
            if item["id"] in identifiers or key in locations or item["rule"] not in RULES:
                raise ValueError("duplicate or unknown rule")
            if date.fromisoformat(item["expires_on"]) < date.today():
                raise ValueError("expired")
            if hashlib.sha256((root / path).read_bytes()).hexdigest() != item["file_sha256"]:raise ValueError("file fingerprint mismatch")
            lines = (root / path).read_text().splitlines()
            if type(item["line"]) is not int or item["line"] < 1:raise ValueError("invalid line")
            text = lines[item["line"] - 1]
            if item["line"] < 1 or hashlib.sha256(text.encode()).hexdigest() != item["line_sha256"]:
                raise ValueError("line fingerprint mismatch")
            if min(len(item["reason"]), len(item["cleanup_trigger"])) < 10 or not item["evidence"]:
                raise ValueError("reason, evidence and cleanup trigger required")
            if any(not (root / p).is_file() or Path(p).is_absolute() or ".." in Path(p).parts for p in item["evidence"]):
                raise ValueError("evidence is not a project file")
            identifiers.add(item["id"]); locations.add(key)
        except (ValueError, KeyError, TypeError, IndexError) as error:
            errors.append("Invalid exception: " + str(error))
    return errors


def check_safety(root, audits, exceptions):
    errors, used = validate_exceptions(root, exceptions), set()
    records = exceptions.get("exceptions", [])
    for audit in audits:
        path = Path(audit["path"])
        relative = path.relative_to(root).as_posix()
        lines = path.read_text().splitlines()
        for issue in audit["issues"]:
            line, rule = issue["line"], issue["rule"]
            text = lines[line - 1] if 0 < line <= len(lines) else ""
            match = next((x for x in records if (x.get("path"), x.get("line"), x.get("rule")) == (relative, line, rule)), None)
            if rule == "lintSuppression" and not re.fullmatch(r"\s*//\s*swiftlint:disable:next\s+\w+\s*", text):
                match = None
            if rule == "formatSuppression" and not re.fullmatch(r"\s*//\s*swift-format-ignore\s*", text):
                match = None
            if rule in {"formatSuppression", "lintSuppression"} and match:
                previous = lines[line - 2] if line > 1 else ""
                if match["id"] not in previous:match = None
            if match and (match["id"] in text or rule in {"formatSuppression", "lintSuppression"}):
                used.add(match["id"])
            elif match and rule not in {"lintSuppression", "formatSuppression"}:
                used.add(match["id"])
            else:
                errors.append(f"{relative}:{line}: forbidden {rule}; exact registered exception required")
    for item in records:
        if item.get("id") not in used:
            errors.append("Unused exception: " + str(item.get("id")))
    return errors
