"""Quality command orchestration; checks remain owned by their small domain modules."""
import json
import subprocess
import unittest
from datetime import datetime

from .build.production import check_projects, run_implementation_gate
from .configuration import check_generated
from .repository import check_repository_inputs
from .evidence import fingerprint, quality_inputs, source_context
from .structure.layout import swift_files, validate_layout, check_membership
from .structure.schema import validate_schema
from .swift.audit import collect_audits, check_safety
from .swift.tools import check_swift, resolve_tools


def self_test(root):
    suite = unittest.defaultTestLoader.discover(str(root / "scripts/quality/tests"))
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    return {"tests_run": result.testsRun, "failures": len(result.failures), "errors": len(result.errors),
            "application_executed": False, "scope": "isolated negative cases and real lint/parser checks",
            "input_fingerprint": fingerprint(root, quality_inputs(root, swift_files(root)), source_context(root, json.loads((root / "config/quality/layout.json").read_text())))}


def run_checks(root, options):
    report = {"kind": "engineering-policy-check", "errors": [], "warnings": [], "versions": {},
              "production_swift_files": 0, "application_executed": False, "build_test_commands": []}
    try:
        layout = json.loads((root / "config/quality/layout.json").read_text())
        policy = json.loads((root / "config/quality/policy.json").read_text())
        exceptions = json.loads((root / "config/quality/exceptions.json").read_text())
        report["errors"].extend(validate_schema(layout))
        if report["errors"]:return report
        paths = swift_files(root, layout)
        membership_errors, _ = check_membership(root, paths, layout)
        report["errors"].extend(membership_errors)
        if membership_errors:return report
        report["errors"].extend(check_repository_inputs(root, paths))
        if report["errors"]:return report
        lint, versions, errors = resolve_tools(root, policy)
        report["versions"] = versions;report["errors"].extend(errors)
        if not errors:
            report["errors"].extend(check_generated(root, policy, layout, options.write_generated))
        if not report["errors"]:
            errors, warnings = check_swift(root, paths, lint, options.fix_format)
            report["errors"].extend(errors);report["warnings"].extend(warnings)
        audits = collect_audits(root, paths)
        structure = validate_layout(root, paths, layout, audits)
        report["production_swift_files"] = structure["production_swift_files"]
        report["swift_files"] = len(paths)
        report["errors"].extend(structure["errors"] + check_safety(root, audits, exceptions))
        report["warnings"].extend(structure["warnings"])
        if not report["errors"]:report["errors"].extend(check_projects(root, layout))
        if options.require_production and not report["errors"]:
            errors, commands = run_implementation_gate(root, layout)
            report["errors"].extend(errors);report["build_test_commands"] = commands
            if commands:report["application_executed"] = None
        report["input_fingerprint"] = fingerprint(root, quality_inputs(root, paths), source_context(root, layout))
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError) as error:
        detail = getattr(error, "stderr", "") or ""
        if isinstance(detail, bytes):detail = detail.decode(errors="replace")
        report["errors"].append("Quality check failed: " + str(error) + " " + detail[:3000])
    finally:
        try:report["input_fingerprint"] = fingerprint(root, quality_inputs(root, swift_files(root)), source_context(root, json.loads((root / "config/quality/layout.json").read_text())))
        except (OSError, ValueError, TypeError, KeyError) as error:report["errors"].append(str(error))
    return report


def write_result(root, name, report, record):
    report["recorded_at"] = datetime.now().astimezone().isoformat()
    if record:
        path = root / "docs/06-delivery/assets" / name
        path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    return report
