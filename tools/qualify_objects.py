#!/usr/bin/env python3
"""Qualify unqualified object literals (Texture'Name', Sound'Name', ...) in UnrealScript sources.

NAB's own build resolved `Texture'ButtonOff'` because the texture package happened to be loaded; the 469e UCC
only finds objects of packages it has loaded. The compiled package records where every object came from, so
this rewrites `Class'Name'` to `Class'Package.Group.Name'` using that package's import table.

  qualify_objects.py <compiled.u> <ClassesDir> [--apply] [--own]
  --own: the package's own objects too (Klingon Honor Guard: Mesh'PawnDisGuy' names a mesh of Klingons.u itself, which
         Unreal 219's compiler found without the package name and 227's does not)
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uepkg

LIT = re.compile(r"\b(Texture|Sound|Music|LodMesh|Mesh|Class|Font|Palette|Skeleton)'([A-Za-z_][A-Za-z0-9_]*)'", re.I)
CANON = {c.lower(): c for c in ("Texture", "Sound", "Music", "LodMesh", "Mesh", "Class", "Font", "Palette", "Skeleton")}


def import_paths(path, own=False):
    p = uepkg.Package(path); table = {}
    if own:
        pkg = os.path.splitext(os.path.basename(path))[0]
        for e in p.exports:
            k = p.class_name_of(e["cls"])
            if k in ("Texture", "Sound", "Music", "LodMesh", "Mesh", "Font", "Palette") and e["package"] == 0:
                table.setdefault((k, e["name"].lower()), set()).add(pkg + "." + e["name"])
    def full(i):
        parts = []
        while True:
            im = p.imports[i]; parts.append(im["name"])
            o = im["package"]
            if o >= 0: break
            i = -o - 1
        return ".".join(reversed(parts))
    for i, im in enumerate(p.imports):
        if im["class_name"] in ("Texture", "Sound", "Music", "LodMesh", "Mesh", "Font", "Palette", "Class"):
            table.setdefault((im["class_name"], im["name"].lower()), set()).add(full(i))
    return table


def main(a):
    if len(a) < 2: print(__doc__); return 2
    table = import_paths(a[0], "--own" in a); apply = "--apply" in a; changed = ambiguous = missing = 0
    for f in sorted(os.listdir(a[1])):
        if not f.endswith(".uc"): continue
        path = os.path.join(a[1], f)
        raw = open(path, encoding="latin-1", newline="").read(); out = []
        def sub(m):
            nonlocal changed, ambiguous, missing
            paths = table.get((CANON[m.group(1).lower()], m.group(2).lower()))
            if not paths: missing += 1; return m.group(0)
            if len(paths) > 1: ambiguous += 1; print(f"  ambiguous {m.group(0)} in {f}: {sorted(paths)}"); return m.group(0)
            changed += 1; return f"{m.group(1)}'{next(iter(paths))}'"
        new = LIT.sub(sub, raw)
        if apply and new != raw: open(path, "w", encoding="latin-1", newline="").write(new)
    print(f"qualified {changed}, ambiguous {ambiguous}, not in import table {missing}" + ("" if apply else "  (dry run)"))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
