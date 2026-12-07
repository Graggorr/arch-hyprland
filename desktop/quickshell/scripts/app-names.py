#!/usr/bin/env python3
import json
import os
import sys

lang = sys.argv[1] if len(sys.argv) > 1 else "uk"
keys = {"Name": "name", "GenericName": "generic", "Comment": "comment"}
wanted = [f"{lang}_UA", lang]

data_home = os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))
data_dirs = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
roots = [data_home] + [d for d in data_dirs if d]

out = {}
for root in reversed(roots):
    base = os.path.join(root, "applications")
    if not os.path.isdir(base):
        continue
    for dirpath, _, files in os.walk(base):
        for f in files:
            if not f.endswith(".desktop"):
                continue
            rel = os.path.relpath(os.path.join(dirpath, f), base)
            eid = rel[:-8].replace(os.sep, "-")
            found = {}
            try:
                with open(os.path.join(dirpath, f), encoding="utf-8", errors="replace") as fh:
                    in_main = False
                    for line in fh:
                        line = line.strip()
                        if line.startswith("["):
                            in_main = line == "[Desktop Entry]"
                            continue
                        if not in_main or "=" not in line:
                            continue
                        k, v = line.split("=", 1)
                        k = k.strip()
                        if "[" not in k:
                            continue
                        base_key, loc = k[:-1].split("[", 1)
                        if base_key in keys and loc in wanted:
                            rank = wanted.index(loc)
                            cur = found.get(keys[base_key])
                            if cur is None or rank < cur[0]:
                                found[keys[base_key]] = (rank, v.strip())
            except OSError:
                continue
            entry = {k: v[1] for k, v in found.items()}
            if entry:
                out[eid] = entry
            else:
                out.pop(eid, None)

json.dump(out, sys.stdout, ensure_ascii=False)
