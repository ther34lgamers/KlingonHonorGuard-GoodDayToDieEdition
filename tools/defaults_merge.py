#!/usr/bin/env python3
"""3-way merge of class default values (compiled `defaultproperties`): NAB (ours) / stock UT436 (base) /
OldUnreal 469e (theirs), decoded from the compiled packages with uepkg_defaults.

Per class and (property, array index), with n=NAB, b=base, t=469 (values or ABSENT = inherited):
   n == b            -> keep 469's (nothing to do)
   n != b, t == b    -> NAB's change wins (set / add / remove the line)
   n != b, t != b    -> NAB wins if n != t (reported as CONFLICT)
NAB-only classes get their whole block.

  defaults_merge.py report  <tree> [Pkg...]            # only report
  defaults_merge.py apply   <tree> [Pkg...]            # edit defaultproperties in <tree>/<Pkg>/Classes

Env: NAB_SYS (default ~/Games/Nerf Arena Blast/System), UT_SYS (default ~/Games/UnrealTournament/System),
     U469_SYS (default third_party/oldunreal-469e/patch-linux-amd64/System)
"""
import os, re, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uepkg_defaults as D

HOME = os.path.expanduser("~")
NAB = os.environ.get("NAB_SYS", f"{HOME}/Games/Nerf Arena Blast/System")
UT = os.environ.get("UT_SYS", f"{HOME}/Games/UnrealTournament/System")
U469 = os.environ.get("U469_SYS", os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                                             "third_party/oldunreal-469e/patch-linux-amd64/System"))
DEFAULT_PKGS = ["Core", "Engine", "Fire", "IpDrv", "UWindow", "UBrowser"]


def canon(pr):
    if pr.type in ("Object", "Class", "Name"): return ("S", pr.value.lower() if isinstance(pr.value, str) else pr.value)     # names are case-insensitive
    if pr.type in ("Str", "StringOld"): return ("S", pr.value)
    if pr.type == "Bool": return ("B", pr.boolval)
    return ("R", pr.type, bytes(pr.raw))


def table(sysdir, pkg):
    f = os.path.join(sysdir, pkg + ".u")
    if not os.path.exists(f): return {}            # package absent there (e.g. NAB-only packages have no 469e/UT version)
    d = D.defaults(f)
    return {c.lower(): (c, {(p.name.lower(), p.index): p for p in (props or [])}) for c, props in d.items()}


def text(pr):
    """defaultproperties value text for a decoded property; None if unsupported."""
    t, v = pr.type, pr.value
    if isinstance(v, tuple) and v[0] == "Raw": return None          # the decoder could not read the value
    if t == "Bool": return v
    if t in ("Int",): return str(v)
    if t == "Byte": return str(v)
    if t == "Float": return "%f" % v
    if t in ("Object", "Class"): return v
    if t == "Name": return '"%s"' % v.strip("'")
    if t in ("Str", "StringOld"): return v
    if t == "Struct" and isinstance(v, tuple) and v[0] == "Struct":
        raw, sn = v[2], (v[1] or "").lower()
        if sn == "vector" and len(raw) == 12: return "(X=%f,Y=%f,Z=%f)" % struct.unpack("<3f", raw)
        if sn == "rotator" and len(raw) == 12: return "(Pitch=%d,Yaw=%d,Roll=%d)" % struct.unpack("<3i", raw)
        if sn == "color" and len(raw) == 4: return "(R=%d,G=%d,B=%d,A=%d)" % (raw[0], raw[1], raw[2], raw[3])
        if sn == "region" and len(raw) == 16: return "(X=%d,Y=%d,W=%d,H=%d)" % struct.unpack("<4i", raw)
        if sn == "plane" and len(raw) == 16: return "(W=%f,X=%f,Y=%f,Z=%f)" % struct.unpack("<4f", raw)
        if sn == "scale" and len(raw) == 16: return "(Scale=(X=%f,Y=%f,Z=%f),SheerRate=%f)" % struct.unpack("<3ff", raw[:16])[:4]
        return None
    if isinstance(v, tuple) and v[0] == "Vec": return "(X=%f,Y=%f,Z=%f)" % v[1:]
    if isinstance(v, tuple) and v[0] == "Rot": return "(Pitch=%d,Yaw=%d,Roll=%d)" % v[1:]
    return None


def key_text(name, idx): return f"{name}({idx})" if idx else name


def localized_names(tree):
    """Names of `localized` variables in the merged sources: their compiled defaults are placeholders
    (the real text comes from the .int language files), so they are never merged."""
    names = set()
    for r, _, fs in os.walk(tree):
        for f in fs:
            if not f.endswith(".uc"): continue
            t = re.sub(r"//[^\n]*", "", open(os.path.join(r, f), encoding="latin-1").read())
            for m in re.finditer(r"\bvar\b[^;{]*\blocalized\b([^;]*);", t):
                body = re.sub(r"<[^>]*>", "", m.group(1))
                for part in body.split(","):
                    toks = re.findall(r"[A-Za-z_]\w*", part.split("[")[0])
                    if toks: names.add(toks[-1].lower())
    return names


def config_names(tree):
    """Names of config/globalconfig variables: UCC's text export prints their *ini* values, not the compiled defaults."""
    names = set()
    for r, _, fs in os.walk(tree):
        for f in fs:
            if not f.endswith(".uc"): continue
            t = re.sub(r"//[^\n]*", "", open(os.path.join(r, f), encoding="latin-1").read())
            for m in re.finditer(r"\bvar\b[^;{]*\b(?:global)?config\b([^;]*);", t):
                body = re.sub(r"<[^>]*>", "", m.group(1))
                for part in body.split(","):
                    toks = re.findall(r"[A-Za-z_]\w*", part.split("[")[0])
                    if toks: names.add(toks[-1].lower())
    return names


def sanitize_config(tree, pkg):
    """Replace ini-contaminated config-variable lines in a class's defaultproperties by the compiled 469e values
    (lines whose compiled default is 'inherited' are removed)."""
    cfg = config_names(tree); t = table(U469, pkg); path = os.path.join(tree, pkg, "Classes"); fixed = removed = 0
    for cl, (cname, props) in t.items():
        f = os.path.join(path, cname + ".uc")
        if not os.path.exists(f): continue
        raw = open(f, encoding="latin-1", newline="").read(); crlf = "\r\n" in raw; txt = raw.replace("\r\n", "\n")
        m = re.search(r"^defaultproperties\b[^\n]*\n\{\n(.*?)\n\}", txt, re.M | re.S)
        if not m: continue
        out = []
        for l in m.group(1).split("\n"):
            mm = re.match(r"\s*([A-Za-z_]\w*)(?:\((\d+)\))?\s*=", l)
            if mm and mm.group(1).lower() in cfg:
                k = (mm.group(1).lower(), int(mm.group(2) or 0)); pr = props.get(k)
                if pr is None: removed += 1; continue
                tx = text(pr)
                if tx is not None and ("      " + key_text(pr.name, k[1]) + "=" + tx) != l: l = "      " + key_text(pr.name, k[1]) + "=" + tx; fixed += 1
            out.append(l)
        txt = txt[:m.start(1)] + "\n".join(out) + txt[m.end(1):]
        open(f, "w", encoding="latin-1", newline="").write(txt.replace("\n", "\r\n") if crlf else txt)
    return fixed, removed


def merge_pkg(pkg, tree, apply):
    localized = localized_names(tree)
    n, b, t = table(NAB, pkg), table(UT, pkg), table(U469, pkg)
    nab_chain = D.make_chain(os.path.join(NAB, pkg + ".u"))       # properties that exist in NAB's own classes
    path = os.path.join(tree, pkg, "Classes")
    stats = dict(classes=0, set=0, add=0, remove=0, conflict=0, unsupported=0, nabonly=0)
    notes = []
    for cl, (cname, nprops) in sorted(n.items()):
        f = os.path.join(path, cname + ".uc")
        if not os.path.exists(f):
            cand = [x for x in os.listdir(path) if x.lower() == cname.lower() + ".uc"] if os.path.isdir(path) else []
            if not cand: continue
            f = os.path.join(path, cand[0])
        in_base, in_469 = cl in b, cl in t
        bprops = b[cl][1] if in_base else {}
        tprops = t[cl][1] if in_469 else {}
        edits = []                                  # (key, newtext or None for remove, kind)
        if not in_469:
            stats["nabonly"] += 1
            for k, pr in nprops.items():            # NAB-only class: its localized text lives in the compiled defaults
                tx = text(pr)
                if tx is None: stats["unsupported"] += 1; notes.append(f"{pkg}/{cname}: unsupported {pr.type} {pr.name}"); continue
                edits.append((k, pr.name, tx, "add"))
        else:
            keys = set(nprops) | set(bprops) | set(tprops)
            for k in keys:
                np_, bp, tp = nprops.get(k), bprops.get(k), tprops.get(k)
                cn = canon(np_) if np_ else None; cb = canon(bp) if bp else None; ct = canon(tp) if tp else None
                if k[0] in localized: continue
                if cn == cb: continue
                if cn == ct: continue
                if np_ is None and k[0] not in nab_chain(cname): continue   # NAB's engine lacks the property: not a revert
                if ct != cb: stats["conflict"] += 1; notes.append(f"{pkg}/{cname}: CONFLICT {k} nab={cn} base={cb} 469={ct} -> NAB")
                if np_ is None:
                    edits.append((k, (tp or bp).name, None, "remove"))
                else:
                    tx = text(np_)
                    if tx is None: stats["unsupported"] += 1; notes.append(f"{pkg}/{cname}: unsupported {np_.type} {np_.name} ({np_.struct})"); continue
                    edits.append((k, np_.name, tx, "set" if tp else "add"))
        if not edits: continue
        stats["classes"] += 1
        for e in edits: stats[e[3]] = stats.get(e[3], 0) + 1
        for k, nm, tx, kind in edits[:6]:
            notes.append(f"{pkg}/{cname}: {kind:6} {key_text(nm, k[1])} = {tx}")
        if len(edits) > 6: notes.append(f"{pkg}/{cname}: ... {len(edits) - 6} more")
        if apply: apply_edits(f, edits, in_469)
    return stats, notes


def apply_edits(fpath, edits, had_block):
    raw = open(fpath, encoding="latin-1", newline="").read(); crlf = "\r\n" in raw; t = raw.replace("\r\n", "\n")
    m = re.search(r"^defaultproperties\b[^\n]*\n\{\n(.*?)\n\}", t, re.M | re.S)
    if m:
        lines = m.group(1).split("\n"); a, e = m.start(1), m.end(1)
    else:
        lines = []; a = e = None
    index = {}
    for i, l in enumerate(lines):
        mm = re.match(r"\s*([A-Za-z_]\w*)(?:\((\d+)\))?\s*=", l)
        if mm: index[(mm.group(1).lower(), int(mm.group(2) or 0))] = i
    drop = set()
    for k, nm, tx, kind in edits:
        line = "      " + key_text(nm, k[1]) + "=" + tx if tx is not None else None
        if k in index:
            if tx is None: drop.add(index[k])
            else: lines[index[k]] = line
        elif tx is not None:
            lines.append(line)
    lines = [l for i, l in enumerate(lines) if i not in drop]
    block = "defaultproperties\n{\n" + "\n".join(lines) + "\n}"
    if m: t = t[:m.start()] + block + t[m.end():]
    else: t = t.rstrip() + "\n\n" + block + "\n"
    open(fpath, "w", encoding="latin-1", newline="").write(t.replace("\n", "\r\n") if crlf else t)


def iszero(c):
    if c is None: return True
    if c[0] == "S": return str(c[1]).lower() in ("none", "'none'", '""', "")      # (canon lowercases object and name values)
    if c[0] == "B": return not c[1]
    if c[0] == "R": return not any(c[2])
    return False


def verify(builtdir, tree, pkgs):
    """Decode defaults from the BUILT packages and check them against the merge rule."""
    localized = localized_names(tree); tot = ok = 0; bad = []
    for pkg in pkgs:
        n, b, t = table(NAB, pkg), table(UT, pkg), table(U469, pkg)
        nab_chain = D.make_chain(os.path.join(NAB, pkg + ".u"))
        m = {c.lower(): (c, {(p.name.lower(), p.index): p for p in (props or [])})
             for c, props in D.defaults(os.path.join(builtdir, pkg + ".u")).items()}
        for cl, (cname, mprops) in m.items():
            nprops = n.get(cl, (None, {}))[1]; bprops = b.get(cl, (None, {}))[1]; tprops = t.get(cl, (None, {}))[1]
            in469 = cl in t
            for k in set(nprops) | set(tprops) | set(mprops):
                if k[0] in localized: continue
                cn = canon(nprops[k]) if k in nprops else None; cb = canon(bprops[k]) if k in bprops else None
                ct = canon(tprops[k]) if k in tprops else None; cm = canon(mprops[k]) if k in mprops else None
                if in469:
                    if cn is None and k[0] not in nab_chain(cname): want = ct
                    elif cn == cb or cn == ct: want = ct
                    else: want = cn
                else:
                    want = cn
                tot += 1
                # an explicit zero/None entry and an absent entry are equivalent for NAB-only vars
                if cm == want or (iszero(cm) and iszero(want)): ok += 1
                else: bad.append((pkg, cname, k, want, cm))
    print(f"verify: properties checked={tot} as-expected={ok} different={len(bad)}")
    by = {}
    for x in bad: by.setdefault((x[0], x[1]), []).append(x)
    for k, v in sorted(by.items(), key=lambda kv: -len(kv[1]))[:int(os.environ.get("NOTES", "12"))]: print("  ", len(v), v[0])


def main():
    a = sys.argv[1:]
    if a and a[0] == "verify":
        verify(a[1], a[2], a[3:] or DEFAULT_PKGS); return 0
    if len(a) < 2 or a[0] not in ("report", "apply"):
        print(__doc__); return 2
    tree, pkgs = a[1], a[2:] or DEFAULT_PKGS
    tot = {}
    if a[0] == "apply":
        for pkg in pkgs:
            fx, rm = sanitize_config(tree, pkg); print(f"== {pkg}: config lines corrected={fx} removed={rm}")
    for pkg in pkgs:
        st, notes = merge_pkg(pkg, tree, a[0] == "apply")
        print(f"== {pkg}: " + ", ".join(f"{k}={v}" for k, v in st.items() if v))
        for n in notes[:int(os.environ.get("NOTES", "25"))]: print("   ", n)
        for k, v in st.items(): tot[k] = tot.get(k, 0) + v
    print("TOTAL:", ", ".join(f"{k}={v}" for k, v in tot.items() if v))


if __name__ == "__main__":
    sys.exit(main())
