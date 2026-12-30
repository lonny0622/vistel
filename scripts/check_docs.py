#!/usr/bin/env python3
"""Check project Markdown structure and local references; no network or application execution."""
import argparse
import json
import re
from collections import deque
from datetime import date, datetime
from pathlib import Path
from urllib.parse import unquote, urlsplit
from quality.evidence import fingerprint

ROOT = Path(__file__).resolve().parents[1]
NUMERALS = dict(zip('一二三四五六七八九十', range(1, 11)))
FIXED = {'README.md', 'AGENTS.md', 'docs/README.md'}
DESIGN_HANDOFF = 'design/DESIGN-HANDOFF.md'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--record', action='store_true', help='Update the tracked static-check evidence')
args = parser.parse_args()
files = sorted(p for p in ROOT.rglob('*.md') if not any(x in p.parts for x in ('.git', '.build', 'local-results')))
errors, graph, anchors, references = [], {}, {}, {}
local_count = external_count = 0
local_targets = set()

for p in files:
    relative = p.relative_to(ROOT).as_posix()
    text = p.read_text(encoding='utf-8')
    if relative not in FIXED and relative != DESIGN_HANDOFF:
        if not re.fullmatch(r'\d{8}-[a-z0-9]+(?:-[a-z0-9]+)*\.md', p.name):
            errors.append(relative + ': ordinary topic requires date and kebab-case')
        else:
            try:
                date.fromisoformat(p.name[:4]+'-'+p.name[4:6]+'-'+p.name[6:8])
            except ValueError:
                errors.append(relative + ': invalid creation date')
        if len(p.relative_to(ROOT).parts) < 3 or not re.fullmatch(r'\d{2}-[a-z0-9]+(?:-[a-z0-9]+)*', p.parent.name):
            errors.append(relative + ': topic must have a numbered category')
        if '| 状态 | 对应源码范围 | 创建日期 | 最后更新 |' not in text:
            errors.append(relative + ': missing metadata')
        if '<a id="update-log"></a>' not in text:
            errors.append(relative + ': missing update log')
    # Remove fenced code so example headings and links do not affect checks.
    prose, fence, h1, chapter = [], None, 0, 0
    counters = {}
    for line in text.splitlines():
        match = re.match(r'^\s*(`{3,}|~{3,})', line)
        if match:
            marker = match.group(1)
            if fence is None:
                fence = marker[0], len(marker)
            elif marker[0] == fence[0] and len(marker) >= fence[1]:
                fence = None
            continue
        if fence is not None:
            continue
        prose.append(line)
        heading = re.match(r'^(#{1,6})\s+(.*)', line)
        if not heading:
            continue
        level, title = len(heading.group(1)), heading.group(2)
        if level == 1:
            h1 += 1
        elif relative == DESIGN_HANDOFF:
            continue  # Preserve the export headings, still check its links and single H1.
        elif level == 2:
            n = re.match(r'([一二三四五六七八九十]+)、', title)
            actual = NUMERALS.get(n.group(1)) if n else None
            if actual != chapter + 1:
                errors.append(relative + ': non-sequential Chinese chapter: ' + title)
            chapter += 1
            counters = {2: chapter}
        else:
            n = re.match(r'(\d+(?:\.\d+)+)\s+', title)
            parts = [int(x) for x in n.group(1).split('.')] if n else []
            expected = [counters.get(i, 0) for i in range(2, level)] + [counters.get(level, 0) + 1]
            if parts != expected:
                errors.append(relative + ': subsection numbering mismatch: ' + title)
            counters[level] = expected[-1]
            for key in list(counters):
                if key > level:
                    del counters[key]
    if h1 != 1:
        errors.append(relative + ': requires exactly one H1')
    if fence is not None:
        errors.append(relative + ': unclosed code fence')
    prose = '\n'.join(prose)
    ids = re.findall(r'<a\s+id=[\"\']([^\"\']+)[\"\']\s*>', prose)
    if len(ids) != len(set(ids)):
        errors.append(relative + ': duplicate explicit anchors')
    if any(not re.fullmatch(r'[a-z][a-z0-9-]*', value) for value in ids):
        errors.append(relative + ': nonportable explicit anchor')
    slugs, used = [], {}
    for title in re.findall(r'^#{1,6}\s+(.*)', prose, re.M):
        slug = re.sub(r'[^\w\s-]', '', title.lower()).replace(' ', '-')
        suffix = used.get(slug, 0)
        used[slug] = suffix + 1
        slugs.append(slug + ('-'+str(suffix) if suffix else ''))
    anchors[p] = set(ids + slugs)
    refs = {label.lower(): target for label, target in re.findall(r'^\s*\[([^\]]+)\]:\s*(\S+)', prose, re.M)}
    targets = re.findall(r'!?\[[^\]\n]*\]\(([^)\n]+)\)', prose)
    for label, key in re.findall(r'!?\[([^\]\n]+)\]\[([^\]\n]*)\]', prose):
        key = (key or label).lower()
        if key not in refs:
            errors.append(relative + ': undefined reference ' + key)
        else:
            targets.append(refs[key])
    targets += list(refs.values())
    targets += re.findall(r'(?:href|src)=[\"\']([^\"\']+)[\"\']', prose)
    references[p] = targets
    graph[p] = set()

for p, targets in references.items():
    for raw in targets:
        target = raw.strip().split(' "', 1)[0].strip('<>')
        url = urlsplit(target)
        if url.scheme or url.netloc:
            external_count += 1
            continue
        local_count += 1
        candidate = (p.parent / unquote(url.path)).resolve() if url.path else p
        try:
            candidate.relative_to(ROOT)
        except ValueError:
            errors.append(str(p.relative_to(ROOT)) + ': nonportable link outside project ' + target)
            continue
        local_targets.add(candidate)
        if not candidate.exists():
            errors.append(str(p.relative_to(ROOT)) + ': missing target ' + target)
            continue
        if candidate in graph:
            graph[p].add(candidate)
        if url.fragment and (candidate not in anchors or unquote(url.fragment) not in anchors[candidate]):
            errors.append(str(p.relative_to(ROOT)) + ': missing anchor ' + target)

seen, queue = set(), deque([ROOT / 'README.md'])
while queue:
    p = queue.popleft()
    if p in seen:
        continue
    seen.add(p)
    queue.extend(graph.get(p, set()) - seen)
for p in files:
    if p not in seen:
        errors.append(str(p.relative_to(ROOT)) + ': unreachable from root README')
case_paths = [str(p.relative_to(ROOT)).casefold() for p in files]
if len(case_paths) != len(set(case_paths)):
    errors.append('case-insensitive path collision')
report = {'kind': 'static-document-check', 'markdown_files': len(files),
          'topics': sum(p.relative_to(ROOT).as_posix() not in FIXED | {DESIGN_HANDOFF} for p in files), 'local_references': local_count,
          'external_references_not_network_checked': external_count,
          'explicit_anchors': sum(len(re.findall(r'<a id=', p.read_text())) for p in files),
          'errors': errors, 'application_tested': False, 'diagrams_rendered': False,
          'input_fingerprint': fingerprint(ROOT, files + [Path(__file__), ROOT / 'scripts/quality/evidence.py']),
          'target_states': {str(p.relative_to(ROOT)): p.exists() for p in sorted(local_targets)}}
if args.record:
    report['recorded_at'] = datetime.now().astimezone().isoformat()
    dest = ROOT / 'docs/06-delivery/assets/document-check-result.json'
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
print(json.dumps(report, ensure_ascii=False, indent=2))
raise SystemExit(bool(errors))
