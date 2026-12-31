#!/usr/bin/env python3
"""Make Klingon Honor Guard's part of a game folder from the player's own install, with OldUnreal 227k's own ucc.

  make_game_data.py --install <KHG install> --engine <227k engine folder> [--out <game folder>] [steps]

The release zips, the AppImages and the Android data folder carry no game file: this makes them on the player's PC at the
first start (the launchers run it), and it is also the development build (scripts/build-scripts.sh, scripts/setup-runtime.sh).
It needs Python 3, the engine (its ucc) and, for the videos, ffmpeg.

  --install DIR    the game installed (System/Klingons.u, Maps, Textures, Sounds, Avi; extract-discs.sh makes one from the CDs)
  --engine DIR     a 227k folder with the engine for this machine: System64 (Linux amd64), SystemARM64 (Linux arm64) or
                   System/UCC.exe (Windows), System's packages and ini templates; --engine-bin picks the engine folder
  --out DIR        the game folder to fill (default: --engine): System/ gets Klingons.u, KhgAVI.u, Klingons.int, the inis;
                   Maps/, Textures/, Sounds/, Videos/, Music/
  --work DIR       the build folder (default <out>/KhgBuild; removed afterwards unless --keep-work)
  steps: --scripts (the packages), --maps, --content (textures, sounds), --videos, --music, --materials (normal maps: needs
         NumPy, Pillow, SciPy), --ini; none given: all of them
  --music-from DIR  the CD's music, ripped by the player (the game played it from the CD's audio tracks 2 to 8): files named
                   by their track number (Track02.ogg, "02 - ....ogg", "02.flac", ...); Ogg files are copied, others
                   converted with ffmpeg. Default: KHG_MUSIC_DIR, else the install's Music folder; none: no music
  --video-module FILE   also compile KhgVideo.u (development: needs the native module beside ucc)
  --ucc-windows    run System/UCC.exe under Wine (development; Linux's ucc is patched by tools/patch_ucc_none.py otherwise)

What the scripts step does: the original Klingons.u's art as a package 227k loads (art_package.py), the game's sources
converted for 227k (convert_source.py, the hand edits in src/scripts/klingons-on-227k/edits.py, KhgUtil.uc), Pawn members
moved to PlayerReplicationInfo (pri_rewrite.py), object literals qualified, the fonts rebuilt for #exec Font Import, the
default properties decoded from the original packages; KhgAVI from the game's WinDrv.u the same way; then `ucc make`.
"""
import argparse, os, platform, re, shutil, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
GAME_FOLDER = os.path.dirname(HERE)
REPO = os.path.dirname(os.path.dirname(GAME_FOLDER)) if os.path.isfile(
    os.path.join(GAME_FOLDER, "..", "..", "tools", "uepkg.py")) else GAME_FOLDER
TOOLS = os.path.join(REPO, "tools")
PY = sys.executable or "python3"
# the child scripts' interpreter options: -I, and -B when this one has it (the macOS app: no bytecode written into the signed app)
PYI = [PY, "-I"] + (["-B"] if sys.flags.dont_write_bytecode else [])
WINDOWS = os.name == "nt"
# macOS: --engine is the app ("Klingon Honor Guard.app": 227k's app, scripts/package-macos.sh). Its UCC changes into
# the app's own Contents/Resources/System and compiles the sources beside that folder, so ucc make runs a copy of it in an
# app-shaped work folder (KhgBuild/Kit.app: its System holds links to the app's files); it reads its ini files from, and saves
# the packages into, its preference folder (HOME/Library/Application Support/<its folder>/System). Its None constants need
# no patch (tools/patch_ucc_none.py is for the Linux ucc).
MAC = sys.platform == "darwin"


def step(msg):
    print("== " + msg, flush=True)


def run(args, quiet=False, env=None, cwd=None):
    r = subprocess.run(args, capture_output=True, text=True, env=env, cwd=cwd, encoding="latin-1")
    if r.returncode != 0:
        sys.stdout.write(r.stdout); sys.stderr.write(r.stderr)
        raise SystemExit(f"failed: {' '.join(map(str, args))[:300]}")
    if not quiet and r.stdout.strip(): print(r.stdout.rstrip())
    return r.stdout


def tool(script, *args, game_tool=False, quiet=False, env=None):
    return run([*PYI, os.path.join(HERE if game_tool else TOOLS, script), *map(str, args)], quiet=quiet, env=env)


def find_ci(folder, name):
    """A file or folder inside `folder` by name, any case (installs from CDs vary)."""
    if not os.path.isdir(folder): return None
    for f in os.listdir(folder):
        if f.lower() == name.lower(): return os.path.join(folder, f)
    return None


def link_or_copy(src, dst):
    if os.path.lexists(dst): os.remove(dst)
    if WINDOWS: shutil.copy2(src, dst)
    else: os.symlink(os.path.realpath(src), dst)


def engine_bin(engine, choice=None):
    """(engine folder, ucc command, ini template, user ini template) for this machine."""
    if MAC:
        ucc = os.path.join(engine, "Contents", "MacOS", "UCC")
        if not os.path.isfile(ucc): raise SystemExit(f"no 227k app at {engine} (no Contents/MacOS/UCC)")
        return os.path.join(engine, "Contents", "Resources", "System"), "UCC", "DefaultOSX.ini", "DefUser.ini"
    if choice: cand = [choice]
    elif WINDOWS: cand = ["System64", "System"] if platform.machine().endswith("64") else ["System"]
    else: cand = {"x86_64": ["System64"], "amd64": ["System64"], "aarch64": ["SystemARM64"], "arm64": ["SystemARM64"]}.get(
        platform.machine().lower(), ["System"])
    for c in cand:
        d = os.path.join(engine, c)
        for exe in ("UCC.exe", "ucc-bin-amd64", "ucc-bin-arm64", "ucc-bin-x86", "ucc-bin"):
            if os.path.isfile(os.path.join(d, exe)):
                tmpl = "Default.ini" if exe == "UCC.exe" else "DefaultLinux.ini"
                return d, exe, tmpl, "DefUser.ini"
    raise SystemExit(f"no 227k engine for this machine in {engine} (looked in {', '.join(cand)})")


def read_ini(p):
    """An ini file's text: 227k's macOS templates are UTF-16 (with a byte order mark), the others Latin-1."""
    raw = open(p, "rb").read()
    return raw.decode("utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else raw.decode("latin-1")


def mac_kit(a, work, bindir):
    """macOS: the app-shaped work folder for ucc make (see MAC above). -> (its Resources folder: the work folder of the step;
    its System; the UCC command; the environment; the preference folder's System, where Make.ini goes and the packages come)."""
    kit = os.path.join(work, "Kit.app", "Contents"); res = os.path.join(kit, "Resources"); wbin = os.path.join(res, "System")
    os.makedirs(os.path.join(kit, "MacOS")); os.makedirs(wbin)
    shutil.copy2(os.path.join(a.engine, "Contents", "MacOS", "UCC"), os.path.join(kit, "MacOS", "UCC"))
    os.symlink(os.path.join(a.engine, "Contents", "Frameworks"), os.path.join(kit, "Frameworks"))
    for f in os.listdir(bindir): os.symlink(os.path.join(bindir, f), os.path.join(wbin, f))
    loc = os.path.join(a.engine, "Contents", "Resources", "SystemLocalized")
    if os.path.isdir(loc): os.symlink(loc, os.path.join(res, "SystemLocalized"))
    home = os.path.join(work, "home"); os.makedirs(home)
    env = dict(os.environ, HOME=home); cmd = [os.path.join(kit, "MacOS", "UCC")]
    subprocess.run(cmd + ["help"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=600)   # (makes the folder)
    sup = os.path.join(home, "Library", "Application Support")
    prefs = [os.path.join(sup, d, "System") for d in (os.listdir(sup) if os.path.isdir(sup) else []) if os.path.isdir(os.path.join(sup, d, "System"))]
    if len(prefs) != 1: raise SystemExit(f"UCC made no preference folder in {sup}")
    return res, wbin, cmd, env, prefs[0]


def template(engine, bindir, name):
    """An ini template of the engine folder, else System's (227k's SystemARM64 carries none: its engine uses System's)."""
    for d in (bindir, os.path.join(engine, "System")):
        p = os.path.join(d, name)
        if os.path.isfile(p): return p
    raise SystemExit(f"no {name} in {bindir} or {os.path.join(engine, 'System')}")


# ---------------------------------------------------------------------------------------------------------------- scripts

def build_scripts(a, out_system):
    src_orig = os.path.join(GAME_FOLDER, "src", "scripts", "original")
    ours = os.path.join(GAME_FOLDER, "src", "scripts", "klingons-on-227k")
    game_sys = find_ci(a.install, "System")
    kl = find_ci(game_sys, "Klingons.u"); windrv = find_ci(game_sys, "WinDrv.u")
    if not kl or not windrv: raise SystemExit(f"no Klingons.u / WinDrv.u in {game_sys}")
    work = a.work
    bindir, exe, tmpl, utmpl = engine_bin(a.engine, a.engine_bin)
    binname = os.path.basename(bindir)
    if a.ucc_windows:
        bindir = os.path.join(a.engine, "System"); exe, tmpl, binname = "UCC.exe", "Default.ini", "System"
    step(f"the game's packages ({exe} in {binname})")
    if os.path.isdir(work): shutil.rmtree(work)
    os.makedirs(work)
    prefs = None
    if MAC:
        work, wbin, mac_cmd, mac_env, prefs = mac_kit(a, work, bindir)
        sysdir = bindir
    else:
        wbin = os.path.join(work, binname)
        shutil.copytree(bindir, wbin, symlinks=False)
        sysdir = os.path.join(a.engine, "System")
    for t in (tmpl, utmpl):                       # 227k's SystemARM64 has no ini templates: System's serve
        if not os.path.exists(os.path.join(wbin, t)): shutil.copy2(template(a.engine, bindir, t), os.path.join(wbin, t))
    if binname != "System":                       # 227's ucc make wants the packages beside itself
        for f in os.listdir(sysdir):
            if f.lower().endswith(".u") and not os.path.exists(os.path.join(wbin, f)): link_or_copy(os.path.join(sysdir, f), os.path.join(wbin, f))
    for pkg in ("Klingons.u", "KhgAVI.u"):
        p = os.path.join(wbin, pkg)
        if os.path.exists(p): os.remove(p)
    if exe not in ("UCC.exe", "UCC"):
        tool("patch_ucc_none.py", os.path.join(wbin, "Editor.so"), quiet=True)
    loc = os.path.join(a.engine, "SystemLocalized")
    if os.path.isdir(loc) and not MAC:
        if WINDOWS: shutil.copytree(loc, os.path.join(work, "SystemLocalized"))
        else: os.symlink(os.path.realpath(loc), os.path.join(work, "SystemLocalized"))
    for d in ("Textures", "Sounds"):              # the game's (and 227k's own beside them)
        os.makedirs(os.path.join(work, d))
        for base in (os.path.join(os.path.dirname(bindir) if MAC else a.engine, d), find_ci(a.install, d)):
            if base and os.path.isdir(base):
                for f in os.listdir(base): link_or_copy(os.path.join(base, f), os.path.join(work, d, f))
    # the game's own sources: the repository's export, or (a release's Kit, which carries none) exported from the install
    if not os.path.isdir(os.path.join(src_orig, "Klingons", "Classes")):
        src_orig = os.path.join(work, "original")
        tool("uepkg.py", "export-scripts", kl, src_orig, quiet=True)
        tool("uepkg.py", "export-scripts", windrv, src_orig, quiet=True)
    # the art package
    os.makedirs(os.path.join(work, "Art"))
    tool("art_package.py", kl, os.path.join(work, "Art", "KlingonsArt.u"), "--report", game_tool=True)
    # sources
    kc = os.path.join(work, "Klingons", "Classes")
    tool("convert_source.py", os.path.join(src_orig, "Klingons", "Classes"), kc, "--art", "..\\Art\\KlingonsArt.u",
         "--edits", os.path.join(ours, "edits.py"), "--report", game_tool=True)
    for f in os.listdir(os.path.join(ours, "Klingons", "Classes")):
        shutil.copy2(os.path.join(ours, "Klingons", "Classes", f), kc)
    base = os.path.join(work, "base227k")
    for p in ("Core", "Engine"):
        tool("uepkg.py", "export-scripts", os.path.join(sysdir, p + ".u"), base, quiet=True)
    tool("pri_rewrite.py", kc, base, "Core", "Engine", game_tool=True)
    tool("qualify_objects.py", kl, kc, "--apply", "--own")
    tool("convert_source.py", os.path.join(src_orig, "WinDrv", "Classes"), os.path.join(work, "KhgAVI", "Classes"), game_tool=True)
    tool("qualify_objects.py", windrv, os.path.join(work, "KhgAVI", "Classes"), "--apply", quiet=True)
    pkgs = ["Klingons", "KhgAVI"]
    if a.video_module:
        shutil.copytree(os.path.join(ours, "KhgVideo"), os.path.join(work, "KhgVideo"))
        os.makedirs(os.path.join(work, "KhgVideo", "Inc"), exist_ok=True)
        shutil.copy2(a.video_module, wbin)
        vu = os.path.join(wbin, "KhgVideo.u")
        if os.path.exists(vu): os.remove(vu)
        pkgs.append("KhgVideo")
    # fonts for #exec Font Import
    fonts = os.path.join(work, "fonts")
    tool("uepkg_assets.py", "fonts", kl, fonts, quiet=True)
    for f in os.listdir(kc):
        t = open(os.path.join(kc, f), encoding="latin-1").read()
        for m in re.finditer(r"(?im)^\s*#exec\s+font\s+import\b.*$", t):
            file = re.search(r"(?i)\bfile=(\S+)", m.group(0)).group(1).replace("\\", "/")
            name = re.search(r"(?i)\bname=(\S+)", m.group(0)).group(1)
            dst = os.path.join(work, "Klingons", file)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(os.path.join(fonts, name + ".pcx"), dst)
    # default properties from the original packages (KhgAVI's are WinDrv's)
    dsys = os.path.join(work, "defaults-src"); os.makedirs(dsys)
    for f in os.listdir(game_sys):
        if f.lower().endswith(".u"): link_or_copy(os.path.join(game_sys, f), os.path.join(dsys, f))
    link_or_copy(windrv, os.path.join(dsys, "KhgAVI.u"))
    env = dict(os.environ, NAB_SYS=dsys, UT_SYS=os.path.join(work, "none"), U469_SYS=os.path.join(work, "none"))
    tool("defaults_merge.py", "apply", work, "Klingons", "KhgAVI", env=env, quiet=True)
    # ucc make, one package per run: building a second new package in the same run makes 227's ucc parse every base class
    # again (from the text in the packages), and that fails (the Unreal Gold port met the same)
    t = read_ini(os.path.join(wbin, tmpl)); nl = "\r\n" if "\r\n" in t else "\n"
    def write_ini(upto):
        L = t.split(nl); first = min(i for i, l in enumerate(L) if l.startswith("EditPackages="))
        L = [l for l in L if not l.startswith("EditPackages=")]
        L[first:first] = ["EditPackages=" + k for k in ["Core", "Engine", "Editor", "IpDrv"] + upto]
        # the packages beside ucc (System's linked in): System's template, which SystemARM64 uses, does not search there
        own = f"Paths=../{binname}/*.u"
        if own not in L:
            p = min(i for i, l in enumerate(L) if l.startswith("Paths="))
            L[p:p] = [own]
        open(os.path.join(prefs or wbin, "Make.ini"), "w", encoding="latin-1").write(nl.join(L))
    home = os.path.join(work, "home"); os.makedirs(home, exist_ok=True)
    log = os.path.join(work, "make.log")
    if MAC:
        shutil.copy2(os.path.join(wbin, utmpl), os.path.join(prefs, "MakeUser.ini"))
        cmd = mac_cmd + ["make", "ini=Make.ini", "userini=MakeUser.ini", "-silent"]; env = mac_env
    elif exe == "UCC.exe" and not WINDOWS:
        cmd = ["wine", "UCC.exe", "make", "ini=Make.ini", "-silent"]
        env = dict(os.environ, WINEPREFIX=a.wineprefix or os.path.join(work, "wineprefix"), WINEDEBUG="-all")
    elif exe == "UCC.exe":
        cmd = [os.path.join(wbin, "UCC.exe"), "make", "ini=Make.ini", "-silent"]; env = dict(os.environ)
    else:
        shutil.copy2(os.path.join(wbin, utmpl), os.path.join(wbin, "MakeUser.ini"))
        cmd = ["./" + exe, "make", "ini=Make.ini", "userini=MakeUser.ini", "-silent"]
        env = dict(os.environ, HOME=home)
        if a.ucc_preload: env["LD_PRELOAD"] = a.ucc_preload
    t0 = time.time()
    built = prefs or wbin                 # (macOS: ucc saves into its preference folder)
    for i, p in enumerate(pkgs):
        write_ini(pkgs[:i + 1])
        for attempt in range(3):          # 227's ucc has crashed while saving now and then
            with open(log, "ab") as lf:
                subprocess.run(cmd, cwd=wbin, stdout=lf, stderr=subprocess.STDOUT, env=env, timeout=1800)
            if os.path.exists(os.path.join(built, p + ".u")): break
            if re.search(rb"Compilation failed|: Error", open(log, "rb").read()): break
        if not os.path.exists(os.path.join(built, p + ".u")): break
    text = open(log, "rb").read().decode("latin-1").replace("\r", "\n")
    open(log + ".txt", "w", encoding="latin-1").write(text)
    errors = [l for l in text.split("\n") if re.search(r"\.uc\(\d+\) : Error|Error,|Critical|Failure", l) and "Parent class" not in l]
    missing = [p for p in pkgs if not os.path.exists(os.path.join(built, p + ".u"))]
    for l in errors[:20]: print(l.strip()[:240])
    if missing: raise SystemExit(f"not built: {', '.join(missing)} (log: {log}.txt)")
    os.makedirs(out_system, exist_ok=True)
    for p in pkgs: shutil.copy2(os.path.join(built, p + ".u"), out_system)
    print(f"packages: {', '.join(p + '.u' for p in pkgs)} in {time.time() - t0:.0f} s -> {out_system}")
    for f in ("Klingons.int",):
        s = find_ci(game_sys, f)
        if s: shutil.copy2(s, os.path.join(out_system, "Klingons.int"))


# ----------------------------------------------------------------------------------------------------------- the other parts

def make_maps(a):
    step("the maps (WinDrv imports pointed at KhgAVI)")
    out = os.path.join(a.out, "Maps")
    tool("convert_map.py", "--dir", find_ci(a.install, "Maps"), out, "--report", game_tool=True)


def make_content(a):
    step("textures and sounds")
    for d in ("Textures", "Sounds"):
        src = find_ci(a.install, d); dst = os.path.join(a.out, d); os.makedirs(dst, exist_ok=True)
        n = 0
        for f in os.listdir(src):
            t = os.path.join(dst, f)
            if not os.path.exists(t) or os.path.getmtime(t) < os.path.getmtime(os.path.join(src, f)):
                shutil.copy2(os.path.join(src, f), t); n += 1
        print(f"{d}: {n} copied")


# The conversion's settings (scripts/convert-videos.sh uses the same; Videos/KHGVideos.txt records them, and a change converts
# every clip again). MPEG-1 at quantiser 1: near lossless against ffmpeg's decode of the Indeo 5 originals (f_d7x: 55 dB PSNR;
# 4:2:0 keeps all of the source's 4:1:0 colour), about the size of the AVIs. 30 fps: pl_mpeg knows MPEG-1's standard rates only,
# the 15 fps frames are shown twice. The sound: Vorbis at quality 6 from the 22 kHz ADPCM.
VIDEO_ARGS = ["-an", "-c:v", "mpeg1video", "-q:v", "1", "-qmin", "1", "-r", "30", "-bf", "2"]
AUDIO_ARGS = ["-vn", "-c:a", "libvorbis", "-q:a", "6"]


def make_videos(a):
    step("the videos (MPEG-1 and Ogg Vorbis for the port's player)")
    ff = shutil.which("ffmpeg")
    if not ff:
        print("no ffmpeg: the briefings and cutscenes are skipped in the game (install ffmpeg and run this again with --videos)")
        return
    avi = find_ci(a.install, "Avi")
    if not avi: print(f"no Avi folder in {a.install}: no videos"); return
    out = os.path.join(a.out, "Videos"); os.makedirs(out, exist_ok=True); n = kept = 0
    stamp_file = os.path.join(out, "KHGVideos.txt"); stamp = " ".join(VIDEO_ARGS + ["|"] + AUDIO_ARGS)
    fresh = not os.path.exists(stamp_file) or open(stamp_file).read().strip() != stamp     # other settings: convert all
    for f in sorted(os.listdir(avi)):
        if not f.lower().endswith(".avi"): continue
        src = os.path.join(avi, f); b = os.path.splitext(f)[0].lower()
        mpg, ogg = os.path.join(out, b + ".mpg"), os.path.join(out, b + ".ogg")
        if not fresh and os.path.exists(mpg) and os.path.getmtime(mpg) >= os.path.getmtime(src) and os.path.exists(ogg): kept += 1; continue
        subprocess.run([ff, "-nostdin", "-v", "error", "-y", "-i", src] + VIDEO_ARGS + [mpg + ".part.mpg"], check=True)
        os.replace(mpg + ".part.mpg", mpg)
        probe = shutil.which("ffprobe")
        has_audio = not probe or "audio" in subprocess.run([probe, "-v", "error", "-select_streams", "a", "-show_entries",
                                                             "stream=codec_type", "-of", "csv=p=0", src], capture_output=True, text=True).stdout
        r = subprocess.run([ff, "-nostdin", "-v", "error", "-y", "-i", src] + AUDIO_ARGS + [ogg + ".part.ogg"]) \
            if has_audio else None
        if r is not None and r.returncode == 0 and os.path.exists(ogg + ".part.ogg"): os.replace(ogg + ".part.ogg", ogg)
        else:
            open(ogg, "wb").close()          # no sound in this clip (buffer.avi): the player skips an empty file
            if os.path.exists(ogg + ".part.ogg"): os.remove(ogg + ".part.ogg")
        n += 1
    open(stamp_file, "w").write(stamp + "\n")
    # the transparent area of the comm screen's briefings (tools/video_key.py), a few clips at a time
    keys = [os.path.join(avi, f) for f in sorted(os.listdir(avi)) if f.lower().endswith(".avi")]
    keys = [s for s in keys if fresh or not os.path.exists(os.path.join(out, os.path.splitext(os.path.basename(s))[0].lower() + ".key"))
            or os.path.getmtime(os.path.join(out, os.path.splitext(os.path.basename(s))[0].lower() + ".key")) < os.path.getmtime(s)]
    probe = shutil.which("ffprobe"); nk = 0
    if keys and not probe: print("no ffprobe: the briefings play without the communicator screen around them")
    elif keys:
        tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "video_key.py"); running = []
        def reap(p):
            nonlocal nk
            if p.wait() == 0: nk += 1
            elif p.returncode != 3: print(f"video_key.py failed ({p.returncode}) on {p.args[-2]}")
        for s in keys:
            k = os.path.join(out, os.path.splitext(os.path.basename(s))[0].lower() + ".key")
            if os.path.exists(k): os.remove(k)
            running.append(subprocess.Popen([*PYI, tool, s, k]))
            while len(running) >= max(1, os.cpu_count() or 1):
                reap(running.pop(0))
        for p in running: reap(p)
    print(f"videos: {n} converted, {kept} kept; {nk} briefings with their transparency (.key)")


def make_music(a):
    """The CD's audio tracks as <out>/Music/Track<NN>.ogg (KhgVideo.KhgCDMusic plays them for the game's CD music)."""
    step("the CD music (the player's rip of the CD's audio tracks)")
    src = a.music_from or os.environ.get("KHG_MUSIC_DIR") or find_ci(a.install, "Music")
    audio = (".ogg", ".flac", ".wav", ".mp3", ".opus", ".m4a", ".aac", ".wma", ".ape", ".wv")
    found = {}
    if src and os.path.isdir(src):
        for f in sorted(os.listdir(src)):
            m = re.match(r"^(?:track\s*)?(\d{1,2})(?!\d)", f, re.I)
            if m and f.lower().endswith(audio) and 2 <= int(m.group(1)) <= 19: found.setdefault(int(m.group(1)), os.path.join(src, f))
    if not found:
        print(f"no CD music (audio files named by track number, 02 to 08, in {src or 'the install'}; --music-from, KHG_MUSIC_DIR): "
              "the game plays without music"); return
    out = os.path.join(a.out, "Music"); os.makedirs(out, exist_ok=True); ff = shutil.which("ffmpeg"); n = 0
    for t, f in sorted(found.items()):
        dst = os.path.join(out, f"Track{t:02d}.ogg")
        if os.path.exists(dst) and os.path.getmtime(dst) >= os.path.getmtime(f): continue
        if f.lower().endswith(".ogg"): shutil.copy2(f, dst)
        elif ff:
            subprocess.run([ff, "-nostdin", "-v", "error", "-y", "-i", f] + AUDIO_ARGS + [dst + ".part.ogg"], check=True)
            os.replace(dst + ".part.ogg", dst)
        else: print(f"no ffmpeg: {f} is not converted"); continue
        n += 1
    print(f"music: tracks {', '.join(str(t) for t in sorted(found))} from {src} ({n} new)")


def ini_sections(t):
    out = []; cur = None
    for l in t.split("\n"):
        m = re.match(r"^\[(.*)\]\s*$", l)
        if m: cur = [m.group(1), []]; out.append(cur)
        elif cur is not None: cur[1].append(l)
    return out


def ini_set(secs, name, values, replace_all=()):
    for s in secs:
        if s[0].lower() == name.lower(): break
    else:
        s = [name, []]; secs.append(s)
    for k in set(replace_all): s[1] = [l for l in s[1] if not l.lower().startswith(k.lower() + "=")]
    for k, v in values:
        for i, l in enumerate(s[1]):
            if k not in replace_all and l.lower().startswith(k.lower() + "="): s[1][i] = f"{k}={v}"; break
        else:
            while s[1] and s[1][-1] == "": s[1].pop()
            s[1].append(f"{k}={v}"); s[1].append("")


def make_materials(a):
    """Normal maps and reflection values for the level textures (gen_materials.py: the classes in src/materials/khg-materials.txt),
    as packages NabNrm_<texture package>.u (+ .int) in <out>/System, compiled by the engine's ucc; Klingons.KhgMaterials gives them
    to the textures. Needs NumPy, Pillow and SciPy (else skipped, with a note)."""
    step("materials (normal maps for the level textures and mesh skins)")
    try:
        import numpy, PIL, scipy  # noqa: F401
    except ImportError as e:
        print(f"skipped: {e.name} is missing (python3-numpy, python3-pil, python3-scipy; then start again with --remake-data)"); return
    out_system = os.path.join(a.out, "System")
    work = os.path.join(a.work + "-materials"); shutil.rmtree(work, ignore_errors=True); os.makedirs(work)
    t0 = time.time()
    r = subprocess.run([*PYI, os.path.join(HERE, "gen_materials.py"), "generate", "--game", a.install, "--out", work] + (["--hd", a.hd] if a.hd else []),
                       capture_output=True, text=True, encoding="latin-1")
    if r.returncode != 0: print(r.stdout[-2000:] + r.stderr[-2000:]); raise SystemExit("gen_materials.py failed")
    print(r.stdout.strip().splitlines()[-1] if r.stdout.strip() else "")
    pkgs = sorted(d for d in os.listdir(work) if d.startswith("NabNrm_"))
    if not pkgs: return
    bindir, exe, tmpl, utmpl = engine_bin(a.engine, a.engine_bin)
    binname = os.path.basename(bindir); prefs = None
    if MAC:
        res, wbin, mac_cmd, mac_env, prefs = mac_kit(a, os.path.join(work, "ucc"), bindir)
        for p in pkgs: os.symlink(os.path.join(work, p), os.path.join(res, p))
        sysdir = bindir
    else:
        wbin = os.path.join(work, binname)
        shutil.copytree(bindir, wbin, symlinks=False)
        sysdir = os.path.join(a.engine, "System")
    for t in (tmpl, utmpl):
        if not os.path.exists(os.path.join(wbin, t)): shutil.copy2(template(a.engine, bindir, t), os.path.join(wbin, t))
    if binname != "System":
        for f in os.listdir(sysdir):
            if f.lower().endswith(".u") and not os.path.exists(os.path.join(wbin, f)): link_or_copy(os.path.join(sysdir, f), os.path.join(wbin, f))
    for p in pkgs:
        if os.path.exists(os.path.join(wbin, p + ".u")): os.remove(os.path.join(wbin, p + ".u"))
    if exe not in ("UCC.exe", "UCC"): tool("patch_ucc_none.py", os.path.join(wbin, "Editor.so"), quiet=True)
    loc = os.path.join(a.engine, "SystemLocalized")       # (ucc finds its commandlets through the .int files)
    if os.path.isdir(loc) and not MAC:
        if WINDOWS: shutil.copytree(loc, os.path.join(work, "SystemLocalized"))
        else: os.symlink(os.path.realpath(loc), os.path.join(work, "SystemLocalized"))
    t = read_ini(os.path.join(wbin, tmpl)); nl = "\r\n" if "\r\n" in t else "\n"
    L = t.split(nl); first = min(i for i, l in enumerate(L) if l.startswith("EditPackages="))
    L = [l for l in L if not l.startswith("EditPackages=")]
    L[first:first] = ["EditPackages=" + k for k in ["Core", "Engine"] + pkgs]
    if f"Paths=../{binname}/*.u" not in L:
        p = min(i for i, l in enumerate(L) if l.startswith("Paths=")); L[p:p] = [f"Paths=../{binname}/*.u"]
    open(os.path.join(prefs or wbin, "Make.ini"), "w", encoding="latin-1").write(nl.join(L))
    log = os.path.join(work, "make.log")
    if MAC:
        shutil.copy2(os.path.join(wbin, utmpl), os.path.join(prefs, "MakeUser.ini"))
        cmd = mac_cmd + ["make", "ini=Make.ini", "userini=MakeUser.ini", "-silent"]; env = mac_env
    elif exe == "UCC.exe" and not WINDOWS:
        cmd = ["wine", "UCC.exe", "make", "ini=Make.ini", "-silent"]
        env = dict(os.environ, WINEPREFIX=a.wineprefix or os.path.join(work, "wineprefix"), WINEDEBUG="-all")
    elif exe == "UCC.exe":
        cmd = [os.path.join(wbin, "UCC.exe"), "make", "ini=Make.ini", "-silent"]; env = dict(os.environ)
    else:
        shutil.copy2(os.path.join(wbin, utmpl), os.path.join(wbin, "MakeUser.ini"))
        home = os.path.join(work, "home"); os.makedirs(home, exist_ok=True)
        cmd = ["./" + exe, "make", "ini=Make.ini", "userini=MakeUser.ini", "-silent"]; env = dict(os.environ, HOME=home)
    # 227k's ucc on Linux can crash while saving a package (seen once: SIGSEGV in appGetGUID from SavePackage, not reproducible
    # in the same folder); make compiles only the packages without a .u, so a second run goes on where the first stopped
    built, tries = [], 0
    while tries < 3:
        tries += 1
        with open(log, "ab") as lf:
            subprocess.run(cmd, cwd=wbin, stdout=lf, stderr=subprocess.STDOUT, env=env, timeout=3600)
        now = [p for p in pkgs if os.path.exists(os.path.join(prefs or wbin, p + ".u"))]
        if len(now) == len(pkgs) or (tries > 1 and len(now) == len(built)): built = now; break
        if len(now) < len(pkgs): print(f"ucc stopped after {len(now)} of {len(pkgs)} packages: running it again")
        built = now
    os.makedirs(out_system, exist_ok=True)
    for f in os.listdir(out_system):                # a former build's packages
        if f.startswith("NabNrm_"): os.remove(os.path.join(out_system, f))
    for p in built:
        shutil.copy2(os.path.join(prefs or wbin, p + ".u"), out_system); shutil.copy2(os.path.join(work, p, p + ".int"), out_system)
    print(f"materials: {len(built)} of {len(pkgs)} packages in {time.time() - t0:.0f} s -> {out_system}")
    if len(built) < len(pkgs): print(f"not built: {', '.join(p for p in pkgs if p not in built)} (log: {log})")
    elif not a.keep_work: shutil.rmtree(work, ignore_errors=True)


def patch_engine(a):
    """Linux: the engine's SDLDrv.so takes the gamepad's D-pad (tools/patch_sdldrv_hat.py; a linked file is copied first)."""
    if WINDOWS or MAC: return             # (macOS: the launcher inserts UGoldDpad.dylib, which does the same)
    bindir = engine_bin(a.engine, a.engine_bin)[0]
    so = os.path.join(a.out, os.path.basename(bindir), "SDLDrv.so")
    if not os.path.exists(so): so = os.path.join(bindir, "SDLDrv.so")
    if not os.path.exists(so): return
    if os.path.islink(so):
        real = os.path.realpath(so); os.remove(so); shutil.copy2(real, so)
    run([*PYI, os.path.join(TOOLS, "patch_sdldrv_hat.py"), so], quiet=True)


def make_ini(a, force=False):
    """KHG.ini and KHGUser.ini beside the engine: 227k's templates with the game's settings and key bindings."""
    bindir, exe, tmpl, utmpl = engine_bin(a.engine, a.engine_bin)
    dest = os.path.join(a.out, "System" if MAC else os.path.basename(bindir))
    # (macOS: the app's own names in the player's folder, so the engine needs no ini= arguments)
    ini, uini = (os.path.join(dest, "UnrealOSX.ini"), os.path.join(dest, "User.ini")) if MAC else (os.path.join(dest, "KHG.ini"), os.path.join(dest, "KHGUser.ini"))
    if os.path.exists(ini) and not force:
        step("settings: KHG.ini kept"); return
    step("settings (KHG.ini, KHGUser.ini)")
    rd = lambda p: read_ini(p).replace("\r\n", "\n")
    main = ini_sections(rd(template(a.engine, bindir, tmpl))); user = ini_sections(rd(template(a.engine, bindir, utmpl)))
    game = {n.lower(): b for n, b in ini_sections(rd(find_ci(find_ci(a.install, "System"), "default.ini")))}
    ini_set(main, "URL", [("Map", "Klingon.unr"), ("LocalMap", "Klingon.unr"), ("Name", "Trainee"), ("EntryMap", "Entry.unr")],
            replace_all=("EntryMap",))
    # Windows' Unreal.exe opens its first-run wizard (renderer choice) unless FirstRun names the version; KHG has no text for
    # it and the engine exits. The templates' devices stand (227k: XOpenGL), Preferences change them.
    ini_set(main, "FirstRun", [("FirstRun", "227")])
    # gamepads (Klingons.KhgPad): 227k reads no joystick by default. (Its Linux template names SDL2Drv.SDL2Client; 227k reads and
    # saves SDLDrv.SDLClient.)
    for client in (("SDLDrv.SDLClient",) if MAC else ("SDLDrv.SDLClient", "SDL2Drv.SDL2Client") if exe != "UCC.exe" else ("WinDrv.WindowsClient",)):
        ini_set(main, client, [("UseJoystick", "True")])
    ini_set(main, "Engine.Engine", [("DefaultGame", "Klingons.SinglePlayer"), ("DefaultServerGame", "Klingons.DeathMatchGame"),
                                    ("Console", "Engine.Console"), ("PhysicsEngine", "")])
    ini_set(main, "Core.System", [("Paths", p) for p in ("../System/*.u", "../Maps/*.unr", "../Textures/*.utx", "../Sounds/*.uax",
                                                         "../Music/*.umx")] + [("SavePath", "../Save")], replace_all=("Paths",))
    if MAC:   # 227k's macOS template names WinDrv (the engine takes SDLDrv); the Linux launcher writes it too
        ini_set(main, "Engine.Engine", [("ViewportManager", "SDLDrv.SDLClient")])
    # (macOS: KhgVideoScreen's and KhgCDMusic's defaults, ../Videos/ and ../Music/, are found in the player's folder: 227k's Mac
    # engine looks for relative paths there too; tested with the briefing and a track)
    ini_set(main, "Engine.GameEngine", [("ServerPackages", p) for p in ("DMFemaleSkins", "DMMaleSkins", "DMVacSuitSkins", "Klingons", "KhgAVI")]
            + [("ServerActors", x) for x in ("IpDrv.UdpBeacon", "IpServer.UdpServerQuery")], replace_all=("ServerPackages", "ServerActors"))
    # (without the pad buttons' bindings: Klingons.KhgPad maps them, Options > Gamepad > Buttons)
    keys = [l for l in game.get("engine.input", []) if "=" in l and not l.endswith("=") and not re.match(r"(?i)joy\d+=", l)]
    user = [s for s in user if s[0].lower() != "engine.input"] + [["Engine.Input", keys + [""]]]
    # 227's System/DefUser.ini (Windows, 32-bit and ARM64 Linux) has a HUD Scale of 2, System64's none: 1 everywhere
    ini_set(user, "Engine.HUD", [("HudScaler", "1.000000")])
    ini_set(user, "DefaultPlayer", [("Name", "Trainee"), ("Class", "Klingons.DMMale"), ("Team", "255")])
    nl = "\r\n" if exe == "UCC.exe" else "\n"
    w = lambda secs, p: open(p, "w", encoding="latin-1", newline="").write(
        nl.join("[" + n + "]" + nl + nl.join(b) for n, b in secs).rstrip("\r\n") + nl)
    w(main, ini); w(user, uini)
    print(f"{ini}, {uini} ({len(keys)} key bindings from the game)")


def main():
    sys.stdout.reconfigure(errors="backslashreplace")      # (Windows: a folder's name may have letters the output's encoding lacks)
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--install", required=True); ap.add_argument("--engine", required=True); ap.add_argument("--out")
    ap.add_argument("--work"); ap.add_argument("--engine-bin"); ap.add_argument("--keep-work", action="store_true")
    ap.add_argument("--video-module"); ap.add_argument("--ucc-windows", action="store_true"); ap.add_argument("--wineprefix")
    ap.add_argument("--ucc-preload"); ap.add_argument("--out-system"); ap.add_argument("--music-from")
    for s in ("scripts", "maps", "content", "videos", "music", "materials", "ini"): ap.add_argument("--" + s, action="store_true")
    ap.add_argument("--force-ini", action="store_true")
    ap.add_argument("--hd", help="--materials: gen_hd.py's work folder (build/khg/hd/work): the normal maps made from the larger pictures (at 2x); with --out, a folder of its own")
    a = ap.parse_args()
    a.install = os.path.abspath(a.install); a.engine = os.path.abspath(a.engine); a.out = os.path.abspath(a.out or a.engine)
    a.work = os.path.abspath(a.work or os.path.join(a.out, "KhgBuild"))
    if not find_ci(find_ci(a.install, "System") or a.install, "Klingons.u"):
        raise SystemExit(f"{a.install} is not a Klingon Honor Guard install (no System/Klingons.u)")
    steps = [s for s in ("scripts", "maps", "content", "videos", "music", "materials", "ini") if getattr(a, s)] or ["scripts", "maps", "content", "videos", "music", "materials", "ini"]
    t0 = time.time()
    if "scripts" in steps: build_scripts(a, os.path.abspath(a.out_system or os.path.join(a.out, "System")))
    if "maps" in steps: make_maps(a)
    if "content" in steps: make_content(a)
    if "videos" in steps: make_videos(a)
    if "music" in steps: make_music(a)
    if "materials" in steps: make_materials(a)
    if "ini" in steps: patch_engine(a); make_ini(a, a.force_ini)
    if "scripts" in steps and not a.keep_work and os.path.isdir(a.work): shutil.rmtree(a.work, ignore_errors=True)
    step(f"done in {time.time() - t0:.0f} s")


if __name__ == "__main__":
    main()
