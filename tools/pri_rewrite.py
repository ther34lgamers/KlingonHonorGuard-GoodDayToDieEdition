#!/usr/bin/env python3
"""Unreal 220 moved PlayerName, TeamName, Team and Score from Pawn into its PlayerReplicationInfo. Rewrite KHG's uses:

  pri_rewrite.py <converted Classes dir> <base root> [<base package> ...]      (edits the files in place)

`X.Score` becomes `X.PlayerReplicationInfo.Score` when X's declared type is a Pawn class whose own chain (the game's
classes) does not declare Score itself; a bare `Score` inside such a Pawn class becomes `PlayerReplicationInfo.Score`
unless a local, parameter or the class's own variable of that name is in scope. X may be a local, a parameter, a class
variable (the game's classes and the base packages are searched up the chain), an array element of one, or a cast
`Pawn(...)`. Anything else is left alone and shows as a compile error, to be fixed by hand. defaultproperties, comments
and strings are not touched. This is what Epic did to Unreal's own scripts in 220; in 227k only pawns with bIsPlayer get
a PlayerReplicationInfo, which is where KHG reads these (its monsters check bIsPlayer first).
"""
import os, re, sys

MOVED = {"playername", "teamname", "team", "score"}


def strip_code(t):
    """Same length as t, with comments and string/name literals blanked (so offsets stay valid)."""
    out = list(t); i, n = 0, len(t)
    while i < n:
        c = t[i]
        if t.startswith("//", i):
            j = t.find("\n", i); j = n if j < 0 else j
            for k in range(i, j): out[k] = " "
            i = j
        elif t.startswith("/*", i):
            j = t.find("*/", i + 2); j = n if j < 0 else j + 2
            for k in range(i, j):
                if t[k] != "\n": out[k] = " "
            i = j
        elif c in "\"'":
            j = i + 1
            while j < n and t[j] != c and t[j] != "\n": j += 2 if t[j] == "\\" else 1
            for k in range(i + 1, min(j, n)): out[k] = " "
            i = j + 1
        else: i += 1
    return "".join(out)


VAR = re.compile(r"^\s*var\s*(?:\([^)]*\))?\s*([^;]*);", re.M | re.I)
TYPEWORDS = {"config", "globalconfig", "localized", "const", "editconst", "transient", "native", "private", "travel",
             "input", "export", "noexport", "deprecated", "editinline", "protected", "public", "edfindable", "noimport"}


def decl_names(body):
    """'Pawn A, B[4]' -> type 'pawn', names ['a', 'b']"""
    body = re.sub(r"<[^>]*>", "", body)
    words = body.replace(",", " , ").split()
    words = [w for w in words if w.lower() not in TYPEWORDS]
    if len(words) < 2: return None, []
    typ = words[0].lower(); names = []
    for part in " ".join(words[1:]).split(","):
        w = re.findall(r"[A-Za-z_]\w*", part)
        if w: names.append(w[0].lower())
    return typ, names


def scan_classes(d):
    out = {}
    for f in os.listdir(d):
        if not f.lower().endswith(".uc"): continue
        t = strip_code(open(os.path.join(d, f), encoding="latin-1").read())
        t = re.split(r"\bdefaultproperties\b", t, flags=re.I)[0]
        m = re.search(r"^\s*class\s+(\w+)(?:\s+(?:expands|extends)\s+(\w+))?", t, re.M | re.I)
        if not m: continue
        vars_ = {}
        for v in VAR.finditer(t):
            typ, names = decl_names(v.group(1))
            for nm in names: vars_[nm] = typ
        out[m.group(1).lower()] = ((m.group(2) or "").lower(), vars_, f)
    return out


def main(a):
    if len(a) < 3: print(__doc__); return 2
    game = scan_classes(a[1]); base = {}
    for p in (a[3:] or ["Core", "Engine"]):
        d = os.path.join(a[2], p, "Classes")
        if os.path.isdir(d): base.update(scan_classes(d))
    def chain(c):
        seen = []
        while c and c not in seen:
            seen.append(c); c = (game.get(c) or base.get(c) or ("",))[0]
        return seen
    def is_pawn(c): return "pawn" in chain(c)
    def game_declares(c, member):           # the game's own classes in c's chain declare `member`
        return any(member in game[x][1] for x in chain(c) if x in game)
    def class_var_type(c, name):
        for x in chain(c):
            src = game.get(x) or base.get(x)
            if src and name in src[1]: return src[1][name]
        return None
    total = 0
    for cls, (parent, cvars, f) in sorted(game.items()):
        path = os.path.join(a[1], f); text = open(path, encoding="latin-1", newline="").read()
        code = strip_code(text)
        dp = re.search(r"\bdefaultproperties\b", code, re.I); limit = dp.start() if dp else len(code)
        edits = []          # (offset, insert text)
        # function scopes: header -> locals/params, until the brace depth closes
        scopes = []         # (start, end, {name: type})
        for m in re.finditer(r"\b(?:function|event)\b[^;{(]*?\b(\w+)\s*\(([^)]*)\)[^;{]*\{", code[:limit], re.I):
            start = m.end(); depth = 1; i = start
            while i < limit and depth:
                depth += {"{": 1, "}": -1}.get(code[i], 0); i += 1
            names = {}
            for par in m.group(2).split(","):
                w = [x for x in re.findall(r"[A-Za-z_]\w*", re.sub(r"<[^>]*>", "", par))
                     if x.lower() not in ("optional", "out", "coerce", "skip", "const")]
                if len(w) >= 2: names[w[-1].lower()] = w[0].lower()
            for lv in re.finditer(r"\blocal\s+([^;]*);", code[start:i], re.I):
                typ, nms = decl_names(lv.group(1))
                for nm in nms: names[nm] = typ
            scopes.append((start, i, names))
        def scope_at(pos):
            for s, e, nm in scopes:
                if s <= pos < e: return nm
            return {}
        def type_of(expr, pos):
            expr = expr.strip(); low = expr.lower()
            m = re.fullmatch(r"(\w+)\s*\(.*\)", expr, re.S)                    # cast Class(...)
            if m and (m.group(1).lower() in game or m.group(1).lower() in base): return m.group(1).lower()
            m = re.fullmatch(r"(\w+)\s*\[.*\]", expr, re.S)                     # array element
            if m: low = m.group(1).lower()
            if not re.fullmatch(r"\w+", low): return None
            sc = scope_at(pos)
            if low in sc: return sc[low]
            if low == "self": return cls
            return class_var_type(cls, low)
        for m in re.finditer(r"\b(PlayerName|TeamName|Team|Score)\b", code[:limit], re.I):
            member = m.group(1).lower(); pos = m.start()
            if pos in [e[0] for e in edits]: continue
            before = code[:pos].rstrip()
            if before.endswith("."):
                # find the base expression: identifier, call/cast with balanced parentheses, array index
                j = len(before) - 1; k = j - 1; depth = 0
                while k >= 0:
                    ch = before[k]
                    if ch in ")]": depth += 1
                    elif ch in "([":
                        if depth == 0: break                              # an opening bracket before the base
                        depth -= 1
                    elif depth == 0 and not (ch.isalnum() or ch == "_"): break
                    k -= 1
                expr = before[k + 1:j]
                if "." in expr: continue                                  # a longer chain: leave to the compiler
                t = type_of(expr, pos)
                if t and is_pawn(t) and not game_declares(t, member):
                    edits.append((j + 1, "PlayerReplicationInfo."))
            else:
                # bare name inside a Pawn class, not a declaration, not shadowed
                line_start = code.rfind("\n", 0, pos) + 1; line = code[line_start:pos]
                if re.search(r"\b(var|local)\b", line, re.I): continue
                if re.search(r"\b(function|event)\b", line, re.I): continue      # a parameter in a header
                if not is_pawn(cls) or game_declares(cls, member): continue
                if member in scope_at(pos): continue
                if not scope_at(pos) and not any(s <= pos < e for s, e, _ in scopes): continue   # outside code
                edits.append((pos, "PlayerReplicationInfo."))
        if edits:
            for off, ins in sorted(edits, reverse=True): text = text[:off] + ins + text[off:]
            open(path, "w", encoding="latin-1", newline="").write(text); total += len(edits)
            if "--verbose" in a: print(f"{f}: {len(edits)}")
    print(f"PlayerReplicationInfo: {total} uses of PlayerName/TeamName/Team/Score rewritten")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
