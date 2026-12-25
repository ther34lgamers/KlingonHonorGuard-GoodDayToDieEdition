#!/usr/bin/env python3
"""Copy Klingon Honor Guard's maps (and other packages) for OldUnreal 227k, with their imports from WinDrv pointed at KhgAVI.

  convert_map.py <in package> <out package> [--report]
  convert_map.py --dir <in folder> <out folder> [--report]       every .unr in the folder

The game kept its video triggers (AVITrigger, AVITeleporter) in its own WinDrv.u; 21 maps place them. In 227k WinDrv is
the Windows viewport package (and Linux has none), so the port compiles those two classes as package KhgAVI. The two
names have the same length, so renaming the name table entry "WinDrv" in a copy of the map moves no byte: every import
that named WinDrv now names KhgAVI. Nothing else in the file changes. A map without the name is copied unchanged.
"""
import os, shutil, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.join(HERE, "..", "..", "..", "tools"), HERE]      # the shared tools; in the flat release repository beside this one
import uepkg

OLD, NEW = b"WinDrv", b"KhgAVI"


def convert(src, dst):
    p = uepkg.Package(src)
    if p.version >= 64: raise SystemExit(f"{src}: version {p.version}; written for KHG's version 61 name table")
    data = bytearray(p.data); r = uepkg.Reader(data, p.name_off); hits = 0
    for _ in range(p.name_count):
        end = data.index(b"\0", r.p)
        if bytes(data[r.p:end]).lower() == OLD.lower():
            data[r.p:end] = NEW; hits += 1
        r.p = end + 1 + 4
    if hits: open(dst, "wb").write(data)
    else: shutil.copyfile(src, dst)
    return hits


def main(a):
    rep = "--report" in a; a = [x for x in a if x != "--report"]
    if len(a) >= 4 and a[1] == "--dir":
        os.makedirs(a[3], exist_ok=True); n = changed = 0
        for f in sorted(os.listdir(a[2])):
            if not f.lower().endswith(".unr"): continue
            n += 1; changed += bool(convert(os.path.join(a[2], f), os.path.join(a[3], f)))
        if rep: print(f"maps: {n} copied, {changed} with WinDrv imports pointed at KhgAVI")
        return 0
    if len(a) >= 3:
        h = convert(a[1], a[2])
        if rep: print(f"{os.path.basename(a[1])}: {'WinDrv -> KhgAVI' if h else 'unchanged'}")
        return 0
    print(__doc__); return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
