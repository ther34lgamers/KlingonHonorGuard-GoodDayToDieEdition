#!/usr/bin/env python3
"""Make KHG's Klingons.u loadable by OldUnreal 227k as an art package: only its textures, palettes, meshes and fonts.

  art_package.py <Klingons.u> <out.u> [--report]

Klingons.u (package version 61) holds the game's scripts and, beside them, 156 meshes, 197 textures, 144 palettes and 15
fonts, most of which were imported in UnrealEd and have no #exec line in the source. 227k cannot load the package as it is
(its fixed-length StringProperty objects have no class there), but its loader still reads version 61 art (the
`Ver() <= 61` branches for lazy arrays and spheres). So this keeps every object's bytes where they are and turns each
non-art export (classes, functions, states, properties, enums, text buffers) into an empty Core.Package named
KhgUnused<N>, outside any class, without object flags; nothing refers to those any more once the classes are gone.

The recompiled Klingons package then takes the art in with
    #exec OBJ LOAD FILE=<out.u> PACKAGE=Klingons
so the objects keep their names (Texture'Klingons.X', Mesh'Klingons.Y') and 227k saves them in its own format.

Layout written: the original file up to its import table, then the name table (old names + the placeholder names), the
import table (old imports + Core.Package's class), the export table; header offsets updated. Object data does not move,
so no offset inside an object changes; object references inside the art point at art exports or imports only (checked).
"""
import os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.join(HERE, "..", "..", "..", "tools"), HERE]      # the shared tools; in the flat release repository beside this one
import uepkg

ART = {"Texture", "Palette", "Mesh"}     # fonts: 227k does not read v61 fonts; they come from #exec Font Import
SCRIPT_KINDS = {"Class", "Function", "State", "Struct", "Enum", "Const", "TextBuffer", "ByteProperty", "IntProperty",
                "BoolProperty", "FloatProperty", "ObjectProperty", "ClassProperty", "NameProperty", "StringProperty",
                "StrProperty", "StructProperty", "ArrayProperty", "MapProperty", "FixedArrayProperty"}


def ci(v):
    """Unreal compact index."""
    a = abs(v); out = bytearray([(0x80 if v < 0 else 0) | (a & 0x3F) | (0x40 if a >= 0x40 else 0)]); a >>= 6
    while a:
        out.append((a & 0x7F) | (0x80 if a >= 0x80 else 0)); a >>= 7
    return bytes(out)


def build(src, dst, report=False):
    p = uepkg.Package(src)
    if p.version != 61: raise SystemExit(f"{src}: version {p.version}, expected 61")
    d = p.data
    names = list(p.names)
    # name flags: keep each name's own flags
    r = uepkg.Reader(d, p.name_off); nflags = []
    for _ in range(p.name_count):
        r.p = d.index(b"\0", r.p) + 1; nflags.append(r.u32())
    imports = [dict(x) for x in p.imports]
    # imports the art cannot use (the scripts' properties, functions, states, classes like Core.StringProperty that 227k
    # lacks) would still be resolved, and a missing one stops the editor's loader: each becomes a copy of the import of
    # package Core, so the table keeps its length and no reference inside an object changes
    used_classes = {p.class_name_of(e["cls"]).lower() for e in p.exports if p.class_name_of(e["cls"]) in ART}
    used_classes |= {x["class_name"].lower() for x in p.imports if x["class_name"] not in SCRIPT_KINDS}
    core_import = next(dict(x) for x in p.imports if x["class_name"] == "Package" and x["name"] == "Core" and x["package"] == 0)
    neutral = 0
    for x in imports:
        if x["class_name"] in SCRIPT_KINDS and not (x["class_name"] == "Class" and x["name"].lower() in used_classes):
            x.update(core_import); neutral += 1
    def name_idx(n):
        if n not in names: names.append(n); nflags.append(0x00070010)
        return names.index(n)
    core = next(-i - 1 for i, x in enumerate(imports) if x["class_name"] == "Package" and x["name"] == "Core" and x["package"] == 0)
    imports.append(dict(class_package="Core", class_name="Class", package=core, name="Package"))
    pkg_class = -len(imports)
    art, other = [], 0
    out_exports = []
    for i, e in enumerate(p.exports):
        k = p.class_name_of(e["cls"])
        if k in ART:
            if e["package"] != 0: raise SystemExit(f"art object {e['name']} has an outer; not handled")
            out_exports.append(dict(cls=e["cls"], sup=e["super"], pkg=0, name=names.index(e["name"]), flags=e["flags"],
                                    size=e["size"], off=e["offset"]))
            art.append(i)
        else:
            out_exports.append(dict(cls=pkg_class, sup=0, pkg=0, name=name_idx(f"KhgUnused{i}"), flags=0, size=0, off=0))
            other += 1
    # write: everything before the import table (header, heritage, old names, object data), then the new tables
    cut = min(p.import_off, p.export_off)
    body = bytearray(d[:cut])
    name_off = len(body)
    for n, f in zip(names, nflags):
        body += n.encode("latin-1") + b"\0" + struct.pack("<I", f)
    import_off = len(body)
    for x in imports:
        body += ci(names.index(x["class_package"]) if x["class_package"] in names else name_idx(x["class_package"]))
        body += ci(name_idx(x["class_name"])) + struct.pack("<i", x["package"]) + ci(name_idx(x["name"]))
    # names may have grown while writing imports: rewrite the name and import tables once more if so
    if len(names) != len(nflags) or name_off + sum(len(n) + 5 for n in names) != import_off:
        return build_fixed(src, dst, report)
    export_off = len(body)
    for x in out_exports:
        body += ci(x["cls"]) + ci(x["sup"]) + struct.pack("<i", x["pkg"]) + ci(x["name"]) + struct.pack("<I", x["flags"])
        body += ci(x["size"]) + (ci(x["off"]) if x["size"] > 0 else b"")
    struct.pack_into("<iiiiii", body, 12, len(names), name_off, len(out_exports), export_off, len(imports), import_off)
    open(dst, "wb").write(body)
    if report:
        print(f"{os.path.basename(dst)}: {len(art)} art objects kept, {other} other exports made empty; "
              f"{neutral} script imports neutralised; {len(names)} names, {len(imports)} imports, {len(body)} bytes")
    return art


def build_fixed(src, dst, report):
    raise SystemExit("name table changed size while writing imports (unexpected: all import names exist already)")


if __name__ == "__main__":
    if len(sys.argv) < 3: print(__doc__); sys.exit(2)
    build(sys.argv[1], sys.argv[2], "--report" in sys.argv)
