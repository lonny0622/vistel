"""Generate formatting rules and human-readable catalogs from machine authorities."""
import json
import re


def yaml_lines(value, depth=0):
    lines = []
    for key, child in value.items():
        head = " " * depth + key + ":"
        if isinstance(child, dict):
            lines.append(head)
            lines.extend(yaml_lines(child, depth + 2))
        else:
            lines.append(head + " " + json.dumps(child, ensure_ascii=False))
    return lines


def swiftlint_configuration(policy):
    rules = {"only_rules": list(policy["metrics"]) + policy["rules"]}
    rules.update(policy["metrics"])
    for rule in policy["error_rules"]:
        rules[rule] = {"severity": "error"}
    rules["identifier_name"] = {"min_length": 3, "max_length": {"warning": 40, "error": 50},
                                "excluded": ["id", "x", "y", "dx", "dy", "pid", "url", "i", "j"]}
    rules["type_name"] = {"min_length": 3, "max_length": {"warning": 40, "error": 50}}
    return "# Generated from config/quality/policy.json; use --write-generated.\n" + "\n".join(yaml_lines(rules)) + "\n"


def render_tree(node, prefix=""):
    lines = []
    items = list(node.items())
    for index, (name, child) in enumerate(items):
        last = index == len(items) - 1
        connector = "└── " if last else "├── "
        if isinstance(child, dict):
            lines.append(prefix + connector + name + "/")
            lines.extend(render_tree(child, prefix + ("    " if last else "│   ")))
        else:
            lines.append(prefix + connector + name + "  # " + child)
    return lines


def layout_section(root, layout):
    sections = []
    for index, module in enumerate(layout["modules"], 1):
        tree = {}
        for folder in module["directories"]:
            node = tree
            for part in folder["path"].split("/"):
                if part != ".":
                    node = node.setdefault(part, {})
            for name, purpose in folder["files"].items():
                exists = (root / module["root"] / folder["path"] / name).is_file()
                node[name] = purpose if exists else "【规划】" + purpose
        sections.append("### 4.%d %s\n\n`%s/`\n\n```text\n%s\n```" % (
            index, module["name"], module["root"], "\n".join(render_tree(tree))))
    for folder, files in layout["tool_files"].items():
        sections.append("### 4.%d SourceAudit 工程工具\n\n`%s/`\n\n```text\n%s\n```" % (
            len(sections) + 1, folder, "\n".join(render_tree(files))))
    return "\n\n".join(sections)


def metrics_section(policy):
    labels = {"file_length": "文件物理行数", "function_body_length": "函数有效行数",
              "type_body_length": "类型有效行数", "cyclomatic_complexity": "函数圈复杂度",
              "function_parameter_count": "函数参数数量"}
    lines = ["| 检查项 | 警告 | 阻断 |", "| --- | --- | --- |"]
    for name, label in labels.items():
        item = policy["metrics"][name]
        lines.append("| %s | %s | %s |" % (label, item["warning"], item["error"]))
    for name, label in [("type_level", "类型嵌套"), ("function_level", "函数嵌套")]:
        item = policy["metrics"]["nesting"][name]
        lines.append("| %s | %s | %s |" % (label, item["warning"], item["error"]))
    return "\n".join(lines)


def replace_section(text, name, body):
    pattern = r"(<!-- " + name + r":start -->).*?(<!-- " + name + r":end -->)"
    result, count = re.subn(pattern, lambda m: m[1] + "\n" + body + "\n" + m[2], text, flags=re.S)
    if count != 1:
        raise ValueError("Expected exactly one generated section: " + name)
    return result


def generated_files(root, policy, layout):
    layout_doc = root / "docs/01-architecture/20261210-source-layout.md"
    coding_doc = root / "docs/05-governance/20261210-coding-standards.md"
    return {
        root / ".swift-format": json.dumps(policy["swift_format_configuration"], indent=2) + "\n",
        root / ".swiftlint.yml": swiftlint_configuration(policy),
        layout_doc: replace_section(layout_doc.read_text(), "layout", layout_section(root, layout)),
        coding_doc: replace_section(coding_doc.read_text(), "metrics", metrics_section(policy)),
    }


def check_generated(root, policy, layout, write=False):
    errors = []
    for path, expected in generated_files(root, policy, layout).items():
        if not path.exists() or path.read_text() != expected:
            if write:
                path.write_text(expected)
            else:
                errors.append("Generated file out of date: " + str(path.relative_to(root)))
    return errors
