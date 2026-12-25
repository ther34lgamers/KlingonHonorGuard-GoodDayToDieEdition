#!/usr/bin/env python3
"""Mechanical conversion of Klingon Honor Guard's UnrealScript (Unreal 219) for OldUnreal 227k's compiler.

  convert_source.py <original Classes dir> <out Classes dir> [--art <path for OBJ LOAD>] [--edits <edits.py>] [--report]

What changes, in every class:
  * fixed-length strings: `string[N]` (variables, locals, parameters, return types) -> `string`. 227k has only dynamic
    strings; the old string intrinsics are bound by name when compiling, so the calls need no change.
  * `#exec` lines that import art from the developers' files (MESH ..., MESHMAP ..., TEXTURE IMPORT, AUDIO IMPORT) are
    commented out: the objects come whole from the art package (tools/art_package.py), loaded with
        #exec OBJ LOAD FILE=<art> PACKAGE=Klingons
    which is added to the first class. `#exec Font Import` stays (the PCX files are rebuilt by tools/uepkg_assets.py
    fonts: 227k does not load the v61 fonts). `OBJ LOAD` of the menu texture file that is not on the discs
    (textures\\menugr.utx into UnrealI) is commented out: nothing in the game uses it.
  * `ConsoleCommandResult(` -> `ConsoleCommand(`: the same native in 227k, which returns the result.
  * `Canvas.StrLen(Text, NumChars, StartIndex, XL, YL)` (219: int sizes of a part of the text) ->
    `class'KhgUtil'.static.StrLen(Canvas, ...)`, which measures with 227k's StrLen (src/scripts/klingons-on-227k).
  * `#alwaysexec` art lines are treated like `#exec` ones.
  * 219 functions 227k changed, called the 219 way: GetNextSkin (returned the name) and PlayerPawn.ChangeNetSpeed go through
    KhgUtil; UpdateURL("Key=Value") -> UpdateURL("Key", Value, true).
  * object literals written with a space (`texture 'X'`) are joined (`texture'X'`) so tools/qualify_objects.py sees them.
  * `localized` in a class declaration is removed (227 rejects the keyword there; every class may have localized text).
Hand edits for 227k's API: --edits <edits.py> (src/scripts/klingons-on-227k/edits.py), anchored replacements applied to
the converted text; every anchor must match as often as stated, and every edit must be used.
"""
import os, re, sys

ART_EXEC = re.compile(r"^(\s*)(#(?:always)?exec\s+(?:mesh\s|meshmap\s|texture\s+import|audio\s+import)|#exec\s+obj\s+load\s+file=textures\\menugr)",
                      re.I)
STRING_N = re.compile(r"\bstring\s*\[\s*\d+\s*\]", re.I)


def convert(text):
    n = dict(strings=0, execs=0, calls=0, localized=0, destroys=0)
    out = []
    for line in text.split("\n"):
        if ART_EXEC.match(line):
            out.append(ART_EXEC.sub(r"\1// KHG-on-227k (art package): \2", line, count=1)); n["execs"] += 1; continue
        line, k = STRING_N.subn("string", line); n["strings"] += k
        line, k = re.subn(r"\bConsoleCommandResult\s*\(", "ConsoleCommand(", line); n["calls"] += k
        line, k = re.subn(r"\b(\w+)\.StrLen\s*\(", r"class'KhgUtil'.static.StrLen(\1, ", line); n["calls"] += k
        line, k = re.subn(r"(?<![.\w])(?<!function )GetNextSkin\s*\(", "class'KhgUtil'.static.GetNextSkin(", line); n["calls"] += k
        line, k = re.subn(r"\b(\w+)\.ChangeNetSpeed\s*\(", r"class'KhgUtil'.static.ChangeNetSpeed(\1, ", line); n["calls"] += k
        # 219: UpdateURL("Key=Value"); 227k: UpdateURL(Key, Value, bSaveDefault) (saved, as 219 did)
        line, k = re.subn(r'UpdateURL\(\s*"(\w+)=(\w*)"\s*\)', r'UpdateURL("\1", "\2", true)', line); n["calls"] += k
        line, k = re.subn(r'UpdateURL\(\s*"(\w+)="\s*\$\s*([^;]*?)\)\s*;', r'UpdateURL("\1", \2, true);', line); n["calls"] += k
        # the disc check: WinDrv.dll answered the console command `prsq` with "mpgameplay" when the gameplay disc (Disc 2,
        # the videos) was in the drive. The port plays the videos from the install, so the disc is always there.
        line, k = re.subn(r'\b\w+\.ConsoleCommand\(\s*"prsq"\s*\)', '"mpgameplay"', line, flags=re.I); n["calls"] += k
        # GameInfo.bShareWare (219): there is no shareware KHG, and 227k has no flag
        line, k = re.subn(r"class\s*'(?:Engine\.)?GameInfo'\.Default\.bShareWare\b", "false", line, flags=re.I); n["calls"] += k
        # object literals written with a space (texture 'X'): 227 reads them, the literal qualifier does not
        line = re.sub(r"\b(Texture|Sound|Mesh|LodMesh|Music|Font|Palette)\s+'(?=\w)", r"\1'", line, flags=re.I)
        out.append(line)
    text = "\n".join(out)
    # an actor that destroys itself in a begin-play event or in its initial state's BeginState crashes 227k (its
    # ULevel::InitializeLevel flags Actors[i] after the event without a null check; Unreal 219 did not mind). While the
    # level starts (Level.bBegunPlay not yet set) the actor goes on its first tick instead; afterwards as before.
    def defer(m):
        body = m.group(2)
        new, k = re.subn(r"(?<![.\w])Destroy\s*\(\s*\)\s*;", "class'KhgUtil'.static.DestroySoon(self);", body)
        n["destroys"] += k
        return m.group(1) + new
    text = re.sub(r"(\b(?:simulated\s+)?(?:event|function)\s+(?:BeginState|PreBeginPlay|BeginPlay|PostBeginPlay)\s*\(\s*\)\s*\{)"
                  r"((?:[^{}]|\{(?:[^{}]|\{(?:[^{}]|\{[^{}]*\})*\})*\})*)", defer, text, flags=re.I)
    # `localized` in the class declaration (Unreal 1: the class has localized text): 227 rejects it, all classes may
    m = re.search(r"^\s*class\s[^;]*;", text, re.M | re.I | re.S)
    if m and re.search(r"\blocalized\b", m.group(0), re.I):
        text = text[:m.start()] + re.sub(r"\s*\blocalized\b", "", m.group(0), flags=re.I) + text[m.end():]; n["localized"] = 1
    return text, n


def load_edits(path):
    """edits.py: EDITS = [(class, old, new, why) or (class, old, new, why, count)]; each old must occur exactly `count`
    times (default 1) in the converted class, so a change in the sources or the converter fails loudly."""
    ns = {}; exec(compile(open(path, encoding="utf-8").read(), path, "exec"), ns)
    out = {}
    for i, e in enumerate(ns["EDITS"]):
        cls, old, new, why = e[:4]; count = e[4] if len(e) > 4 else 1
        out.setdefault(cls.lower() + ".uc", []).append((i, (old, new, count, why)))
    return out


def main(a):
    if len(a) < 3: print(__doc__); return 2
    src, dst = a[1], a[2]
    art = a[a.index("--art") + 1] if "--art" in a else None
    edits = load_edits(a[a.index("--edits") + 1]) if "--edits" in a else {}
    used = set()
    os.makedirs(dst, exist_ok=True)
    tot = dict(strings=0, execs=0, calls=0, localized=0, destroys=0); files = sorted(f for f in os.listdir(src) if f.lower().endswith(".uc"))
    for i, f in enumerate(files):
        text = open(os.path.join(src, f), encoding="latin-1", newline="").read()
        text, n = convert(text)
        if art and i == 0:
            # after the class declaration: #exec lines run when the class text is imported, before anything is compiled
            m = re.search(r"^\s*class\s[^;]*;[^\n]*\n", text, re.M | re.I | re.S)
            line = f"#exec OBJ LOAD FILE={art} PACKAGE=Klingons\n"
            text = text[:m.end()] + line + text[m.end():] if m else line + text
        for i_e, (old_t, new_t, count, why) in edits.get(f.lower(), []):
            found = text.count(old_t)
            if found != count: raise SystemExit(f"edit {i_e} ({f}): expected {count} match(es) of {old_t[:60]!r}, found {found}")
            text = text.replace(old_t, new_t); used.add(i_e)
        for k in tot: tot[k] += n[k]
        open(os.path.join(dst, f), "w", encoding="latin-1", newline="").write(text)
    unused = sorted({i for v in edits.values() for i, _ in v} - used)
    if unused: raise SystemExit(f"edits for classes that do not exist: {unused}")
    if "--report" in a and edits: print(f"hand edits applied: {len(used)}")
    if "--report" in a:
        print(f"{len(files)} classes: {tot['strings']} fixed-length strings, {tot['execs']} art #exec lines, "
              f"{tot['calls']} ConsoleCommandResult calls, {tot['localized']} localized class declarations, {tot['destroys']} start-up self-destroys converted" + (f"; art from {art} (in {files[0]})" if art else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
