import gi, json, os, sys
gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gio, GLib

T = GLib.VariantType.new("a(aussasasu)")
TONE = 0x1F3FB


def load(path, resource=None):
    data = resource.lookup_data(path, 0) if resource else Gio.resources_lookup_data(path, 0)
    return GLib.Variant.new_from_bytes(T, data, True).unpack()


def text(codes):
    return "".join(chr(c) for c in codes if c != TONE)


en = load("/org/gtk/libgtk/emoji/en.data")
extra = {}
for lang in ("uk",):
    f = f"/usr/share/gtk-4.0/emoji/{lang}.gresource"
    if os.path.exists(f):
        for codes, _, local, _, kw, _ in load(f"/org/gtk/libgtk/emoji/{lang}.data", Gio.Resource.load(f)):
            extra.setdefault(text(codes), []).extend([local] + kw)

out = []
for codes, name, _, kw, _, group in en:
    if group == 2:
        continue
    e = text(codes)
    words = [name] + kw + extra.get(e, [])
    out.append({"e": e, "g": group if group < 2 else group - 1, "n": name,
                "k": " ".join(dict.fromkeys(w.lower() for w in words))})

dest = sys.argv[1]
os.makedirs(os.path.dirname(dest), exist_ok=True)
tmp = dest + ".tmp"
with open(tmp, "w") as fh:
    json.dump(out, fh, ensure_ascii=False, separators=(",", ":"))
os.replace(tmp, dest)
print(len(out))
