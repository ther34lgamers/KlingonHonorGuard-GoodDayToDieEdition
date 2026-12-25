#!/usr/bin/env python3
"""Decode the class default-property blocks (what `defaultproperties { }` compiles to) from an
Unreal Engine 1 package (v68/69), without running any game code.

Each Class export ends with a tagged-property list (names + typed values, terminated by `None`)
that holds the *own* defaults of the class: only properties whose default differs from the
super class' default are stored.

  uepkg_defaults.py dump <pkg.u> [Class ...]          # decoded own defaults, one line per property
  uepkg_defaults.py check <pkg.u> <ucc_export_dir>    # compare against UCC's exported defaultproperties

Python use:  defaults(pkg) -> {class_name: [Prop, ...]} where Prop has .name .index .type .value
"""
import os, re, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uepkg

T = {1: "Byte", 2: "Int", 3: "Bool", 4: "Float", 5: "Object", 6: "Name", 7: "StringOld", 8: "Class",
     9: "Array", 10: "Struct", 11: "Vector", 12: "Rotator", 13: "Str", 14: "Map", 15: "FixedArray"}


class Prop:
    __slots__ = ("name", "index", "type", "struct", "raw", "boolval", "value")

    def __repr__(self):
        return f"{self.name}[{self.index}]={self.value!r}"


# property name (lower case) -> the kinds it is declared with anywhere in the packages read so far ("Float", "Object", ...):
# a tag whose type is not one of them comes from a wrong start position (the scan in defaults() tries every byte)
PROP_TYPES = {}
TAG_KINDS = {"Byte": {"Byte"}, "Int": {"Int"}, "Bool": {"Bool"}, "Float": {"Float"}, "Object": {"Object", "Class"},
             "Name": {"Name"}, "String": {"String"}, "Class": {"Class"}, "Array": {"Array"}, "Struct": {"Struct"},
             "Vector": {"Struct"}, "Rotator": {"Struct"}, "Str": {"Str", "String"}, "Map": {"Map"}, "FixedArray": {"FixedArray"},
             "StringOld": {"String", "Str"}}     # Unreal 1 before 220 (v61): fixed-length strings, type 7


def parse_tagged(p, pos, end, names_ok):
    """Parse a tagged-property list starting at pos that must terminate with `None` exactly at `end`.
    Returns (list_of_Prop, endpos) or None."""
    r = uepkg.Reader(p.data, pos)
    out = []
    try:
        while True:
            if r.p >= end: return None
            ni = r.ci()
            if ni < 0 or ni >= len(p.names): return None
            name = p.names[ni]
            if name == "None":
                return (out, r.p) if r.p == end else None
            if name.lower() not in names_ok: return None
            info = r.u8(); typ = info & 0x0F; code = (info >> 4) & 7; arr = bool(info & 0x80)
            if typ < 1 or typ > 15: return None
            known = PROP_TYPES.get(name.lower())
            if known and not (TAG_KINDS.get(T[typ], {T[typ]}) & known): return None
            pr = Prop(); pr.name = name; pr.type = T[typ]; pr.struct = None; pr.index = 0; pr.boolval = None
            if typ == 10:
                si = r.ci()
                if si < 0 or si >= len(p.names): return None
                pr.struct = p.names[si]
            size = {0: 1, 1: 2, 2: 4, 3: 12, 4: 16}.get(code)
            if size is None: size = r.u8() if code == 5 else r.u16() if code == 6 else r.u32()
            if arr and typ != 3:
                b = r.u8()
                if b < 0x80: pr.index = b
                elif b & 0xC0 == 0x80: pr.index = ((b & 0x3F) << 8) | r.u8()
                else: pr.index = ((b & 0x3F) << 24) | (r.u8() << 16) | (r.u8() << 8) | r.u8()
            if typ == 3: size = 0; pr.boolval = arr
            if size < 0 or r.p + size > end: return None
            pr.raw = p.data[r.p:r.p + size]; r.p += size
            out.append(pr)
    except (IndexError, struct.error):
        return None


def ref_name(p, ref):
    if ref == 0: return "None"
    if ref < 0:
        im = p.imports[-ref - 1]
        parts = [im["name"]]; k = im
        while k["package"] != 0:
            k = p.imports[-k["package"] - 1]; parts.append(k["name"])
        return im["class_name"] + "'" + ".".join(reversed(parts)) + "'"
    ex = p.exports[ref - 1]
    outer = p.outer_path(ex)
    # object paths in package-qualified form: <package>.<outer>.<name>
    return p.class_name_of(ex["cls"]) + "'" + (p.pkgname + "." if getattr(p, "pkgname", "") else "") + (outer + "." if outer else "") + ex["name"] + "'"


def decode_value(p, pr):
    d = pr.raw; t = pr.type
    try:
        if t == "Bool": pr.value = "True" if pr.boolval else "False"
        elif t == "Byte": pr.value = d[0]
        elif t == "Int": pr.value = struct.unpack("<i", d)[0]
        elif t == "Float": pr.value = struct.unpack("<f", d)[0]
        elif t in ("Object", "Class"): pr.value = ref_name(p, uepkg.Reader(d).ci())
        elif t == "Name": pr.value = "'" + p.names[uepkg.Reader(d).ci()] + "'"
        elif t == "Str":
            r = uepkg.Reader(d); pr.value = '"' + r.fstring() + '"'
        elif t == "StringOld":                    # v61: the characters, NUL-terminated, within the tag's size
            pr.value = '"' + d.split(b"\0")[0].decode("latin-1") + '"'
        elif t == "Vector": pr.value = ("Vec",) + struct.unpack("<3f", d)
        elif t == "Rotator": pr.value = ("Rot",) + struct.unpack("<3i", d)
        elif t == "Struct": pr.value = ("Struct", pr.struct, bytes(d))
        else: pr.value = ("Raw", t, bytes(d))
    except Exception:
        pr.value = ("Raw", t, bytes(d))


def class_table(path):
    """{class_name_lower: (super_name_lower or None, set(own property names lower))} for one package."""
    q = uepkg.Package(path); tab = {}
    kids = {}
    for e in q.exports:
        o = e["package"]
        cn = q.class_name_of(e["cls"])
        if o > 0 and cn.endswith("Property"):
            kids.setdefault(o - 1, set()).add(e["name"].lower())
            PROP_TYPES.setdefault(e["name"].lower(), set()).add(cn[:-len("Property")])
    for i, e in enumerate(q.exports):
        if q.class_name_of(e["cls"]) != "Class" or e["package"] != 0: continue
        sup = None
        if e["super"] > 0: sup = q.exports[e["super"] - 1]["name"].lower()
        elif e["super"] < 0: sup = q.imports[-e["super"] - 1]["name"].lower()
        tab[e["name"].lower()] = (sup, kids.get(i, set()))
    # properties imported by name (declared in other packages) are attributed lazily via the chain
    return tab


def imported_packages(p):
    """Names of the packages a package imports from (top-level Package imports)."""
    return [i["name"] for i in p.imports if i.get("package", 0) == 0 and i.get("class_name") == "Package"]


def ancestor_tables(path, extra_dirs=None, p=None):
    """class_table of the package itself (it wins), the base packages, and every package it imports from that sits in the
    same directories: a class's ancestors may live in any of them (The Fallen: PAWNAI's pawns derive from Shared's
    CTV_AiPawn; without Shared the chain stopped there and the class's defaults could not be decoded at all)."""
    p = p or uepkg.Package(path)
    deps = ["Core", "Engine", "UWindow", "IpDrv"] + [n for n in imported_packages(p) if n not in ("Core", "Engine", "UWindow", "IpDrv")]
    tab = {}
    for d in (extra_dirs or [os.path.dirname(os.path.abspath(path))]):
        files = {x.lower(): x for x in os.listdir(d)} if os.path.isdir(d) else {}
        for base in deps:
            f = os.path.join(d, files.get(base.lower() + ".u", base + ".u"))
            if os.path.exists(f) and os.path.abspath(f) != os.path.abspath(path):
                for k, v in class_table(f).items(): tab.setdefault(k, v)
    for k, v in class_table(path).items(): tab[k] = v
    return tab


def make_chain(path, extra_dirs=None):
    """chain_names(class) -> set of lower-case property names declared by the class or its ancestors."""
    tab = ancestor_tables(path, extra_dirs)
    def chain_names(cname):
        out, seen, c = set(), set(), cname.lower()
        while c and c in tab and c not in seen:
            seen.add(c); out |= tab[c][1]; c = tab[c][0]
        return out
    return chain_names


def defaults(path, pkgname=None, extra_dirs=None):
    """extra_dirs: directories whose Core/Engine/UWindow .u files describe the inherited classes
    (default: the package's own directory)."""
    p = uepkg.Package(path)
    p.pkgname = pkgname or os.path.splitext(os.path.basename(path))[0]
    tab = ancestor_tables(path, extra_dirs, p)

    def chain_names(cname):
        out, seen, c = set(), set(), cname.lower()
        while c and c in tab and c not in seen:
            seen.add(c); out |= tab[c][1]; c = tab[c][0]
        return out

    out = {}
    for i, ex in enumerate(p.exports):
        if p.class_name_of(ex["cls"]) != "Class" or ex["package"] != 0 or ex["size"] <= 0: continue
        start, end = ex["offset"], ex["offset"] + ex["size"]
        names_ok = chain_names(ex["name"])
        best = None
        for s in range(start + 8, end):
            # the tagged format re-synchronises after a few bytes, so the true start is the one that
            # decodes the MOST properties (ties: earliest); names must belong to the class chain
            res = parse_tagged(p, s, end, names_ok)
            if res is not None and (best is None or len(res[0]) > len(best[1])):
                best = (s, res[0])
        if best is None: out[ex["name"]] = None; continue
        for pr in best[1]: decode_value(p, pr)
        out[ex["name"]] = best[1]
    return out


def fmt(v):
    if isinstance(v, float): return f"{v:.6f}"
    if isinstance(v, tuple):
        if v[0] == "Vec": return "(X=%f,Y=%f,Z=%f)" % v[1:]
        if v[0] == "Rot": return "(Pitch=%d,Yaw=%d,Roll=%d)" % v[1:]
        return f"<{v[0]} {v[1]}>"
    return str(v)


def main(a):
    if len(a) >= 3 and a[1] == "dump":
        d = defaults(a[2])
        for c, props in d.items():
            if len(a) > 3 and c not in a[3:]: continue
            print(f"## {c}" + ("  (block not found)" if props is None else f"  ({len(props)} props)"))
            for pr in props or []:
                print(f"   {pr.name}{'(%d)' % pr.index if pr.index else ''} [{pr.type}] = {fmt(pr.value)}")
    elif len(a) >= 4 and a[1] == "check":
        d = defaults(a[2]); root = a[3]; ok = bad = nf = 0; detail = []
        for c, props in d.items():
            f = None
            for r, _, fs in os.walk(root):
                if c + ".uc" in fs: f = os.path.join(r, c + ".uc"); break
            if f is None: continue
            txt = open(f, encoding="latin-1").read().replace("\r\n", "\n")
            m = re.search(r"^defaultproperties\b.*", txt, re.M | re.S)
            ucc = set()
            if m:
                for l in m.group(0).split("\n")[2:]:
                    l = l.strip()
                    if not l or l == "}": continue
                    ucc.add(re.match(r"([A-Za-z_]\w*(?:\(\d+\))?)=", l).group(1).lower() if re.match(r"([A-Za-z_]\w*(?:\(\d+\))?)=", l) else l)
            if props is None: nf += 1; detail.append((c, "block not found")); continue
            mine = {f"{pr.name}{'(%d)' % pr.index if (pr.index or pr.type) and False else ''}".lower() for pr in props}
            mine = set()
            for pr in props:
                mine.add((pr.name + ("(%d)" % pr.index if pr.index else "")).lower())
            # UCC prints array element 0 as Name(0): normalise
            ucc_n = {re.sub(r"\(0\)$", "", x) for x in ucc}; mine_n = {re.sub(r"\(0\)$", "", x) for x in mine}
            if mine_n == ucc_n: ok += 1
            else: bad += 1; detail.append((c, f"only-mine={sorted(mine_n - ucc_n)[:4]} only-ucc={sorted(ucc_n - mine_n)[:4]}"))
        print(f"classes: names-match={ok} mismatch={bad} block-not-found={nf}")
        for c, why in detail[:15]: print("  ", c, why)
    elif len(a) >= 4 and a[1] == "values":
        d = defaults(a[2]); root = a[3]; same = diff = skip = 0; ex = []
        for c, props in d.items():
            f = next((os.path.join(r, c + ".uc") for r, _, fs in os.walk(root) if c + ".uc" in fs), None)
            if not f or props is None: continue
            txt = open(f, encoding="latin-1").read().replace("\r\n", "\n")
            m = re.search(r"^defaultproperties\b.*", txt, re.M | re.S)
            if not m: continue
            ucc = {}
            for l in m.group(0).split("\n")[2:]:
                mm = re.match(r"\s*([A-Za-z_]\w*)(?:\((\d+)\))?=(.*)$", l)
                if mm: ucc[(mm.group(1).lower(), int(mm.group(2) or 0))] = mm.group(3).strip()
            for pr in props:
                u = ucc.get((pr.name.lower(), pr.index))
                if u is None: skip += 1; continue
                mine = fmt(pr.value)
                if pr.type == "Byte" and not u.lstrip("-").isdigit(): skip += 1; continue    # enum name
                if pr.type == "Struct": skip += 1; continue
                if pr.type == "Float":
                    ok = abs(float(u) - pr.value) < 1e-3 if re.match(r"^-?[\d.]+$", u) else False
                elif pr.type in ("Object", "Class"):
                    ok = u.replace(" ", "") == mine.replace(" ", "")
                elif pr.type == "Name": ok = u.strip('"\'') == mine.strip('"\'')
                else: ok = u == mine or u.strip('"') == mine.strip('"')
                if ok: same += 1
                else: diff += 1; ex.append((c, pr.name, pr.type, u, mine))
        print(f"values: equal={same} different={diff} skipped(enum/struct/missing)={skip}")
        for e in ex[:10]: print("  ", e)
    else:
        print(__doc__)
if __name__ == "__main__":
    main(sys.argv)
