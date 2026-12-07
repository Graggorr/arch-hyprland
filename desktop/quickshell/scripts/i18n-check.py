#!/usr/bin/env python3
import glob
import json
import os
import re
import sys

shell = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
dict_path = os.path.join(shell, "i18n", "uk.json")

call = re.compile(r'I18n\.(t|n)\(\s*(?:"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\')\s*[,)]')

files = sys.argv[1:] or sorted(glob.glob(os.path.join(shell, "*.qml")))
used = {}
for f in files:
    with open(f, encoding="utf-8") as fh:
        src = fh.read()
    for m in call.finditer(src):
        raw = m.group(2) if m.group(2) is not None else m.group(3)
        raw = re.sub(r'\\u\{([0-9a-fA-F]+)\}', lambda u: chr(int(u.group(1), 16)), raw)
        key = json.loads('"' + raw.replace('\\\'', "'") + '"') if m.group(2) is not None else raw.replace("\\'", "'")
        used.setdefault(key, set()).add(os.path.basename(f))

try:
    with open(dict_path, encoding="utf-8") as fh:
        known = json.load(fh)
except FileNotFoundError:
    known = {}

missing = {k: sorted(v) for k, v in used.items() if k not in known}
unused = [k for k in known if k not in used] if not sys.argv[1:] else []

for k, where in sorted(missing.items()):
    print(f"MISSING  {json.dumps(k, ensure_ascii=False)}  ({', '.join(where)})")
for k in unused:
    print(f"UNUSED   {json.dumps(k, ensure_ascii=False)}")
print(f"{len(used)} keys used, {len(missing)} missing, {len(unused)} unused", file=sys.stderr)
sys.exit(1 if missing else 0)
