#!/usr/bin/env python3
"""Writes server/deployments.blood: the named sets of services that `lab` has in its program."""
import json, pathlib, re, sys, tomllib
root = pathlib.Path(__file__).resolve().parent.parent
source = root.parent / 'hero_lab/crates/hero_lab_lib/src/service/config/deploy'
def text(x): return json.dumps(x, ensure_ascii=False).replace('$', '$$')
def texts(x): return '[' + ', '.join(text(y) for y in x) + ']'
out = ['/// The named sets of services that `lab` has in its program. Made by scripts/deployments.py: do not change it by hand.', 'namespace router.servicedir', '',
       'priv fn written() -> Vec<Deployment> {', '    [']
files = sorted(source.glob('*.toml'))
if not files: sys.exit(f'no deployments in {source}')
for f in files:
    d = tomllib.loads(f.read_text())
    out.append(f'        Deployment {{ name: {text(re.sub("[^a-z0-9]+", "_", f.stem.lower()))}, extends: {text(d.get("extends", "").strip())}, services: [')
    for s in d.get('services', []):
        out.append(f'            Part {{ name: {text(s["name"])}, repo: {text(s.get("repo", ""))}, tag: {text(s.get("tag", ""))}, dependencies: {texts(s.get("dependencies", []))} }},')
    out.append('        ] },')
out += ['    ]', '}', '']
(root / 'server/deployments.blood').write_text('\n'.join(out))
