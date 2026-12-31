"""Klingon Honor Guard on OldUnreal 227k (Windows): what "Klingon Honor Guard.bat" runs with the release's own Python (Kit\\python).

  Klingon Honor Guard.bat [--game-dir=DIR] [--remake-data] [engine options, a map...]

The first start makes the game's part from the player's own install (Kit\\games\\khg\\tools\\make_game_data.py with 227k's UCC.exe:
the packages rebuilt for 227k, the maps, the videos converted with the bundled ffmpeg), then every start takes the CD music
(KHG_MUSIC_DIR, the install's Music folder) and starts the engine with KHG.ini. The install is found in this order: --game-dir;
KHG_GAME_DIR; the one remembered in System\\KHGInstall.txt; this folder's parent; else a folder dialog. The log: System\\KHGData.log.

"Klingon Honor Guard.exe" adds, for RecompLauncher: --root=DIR (the game is there, not beside the Kit), --prepare (only make the game's
part, without a window or a question, and stop) and --wait (stay until the game ends, so its saved games are backed up after it).
"""
import os, shutil, subprocess, sys, re

HERE = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))))   # the release
KIT = os.path.join(HERE, "Kit")
TITLE = "Klingon Honor Guard"
PREPARE = "--prepare" in sys.argv[1:]


def message(text, error=False):
    print(text, flush=True)
    if PREPARE: return
    try:
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, text, TITLE, 0x10 if error else 0x40)
    except Exception:
        pass


def fail(text):
    message(text, error=True)
    sys.exit(1)


def find_ci(folder, name):
    try:
        for f in os.listdir(folder):
            if f.lower() == name.lower(): return os.path.join(folder, f)
    except OSError:
        pass
    return None


def is_install(d):
    s = d and find_ci(d, "System")
    return bool(s and find_ci(s, "Klingons.u"))


def ask_folder():
    msg = "Choose your Klingon Honor Guard folder (the one with System, Maps, Textures, Sounds and Avi)."
    ps = ("Add-Type -AssemblyName System.Windows.Forms; $d = New-Object System.Windows.Forms.FolderBrowserDialog; "
          f"$d.Description = '{msg}'; if ($d.ShowDialog() -eq 'OK') {{ $d.SelectedPath }}")
    try:
        r = subprocess.run(["powershell", "-NoProfile", "-STA", "-Command", ps], capture_output=True, text=True, timeout=600)
        if r.returncode == 0: return r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    try:
        return input(msg + "\nFolder: ").strip().strip('"')
    except EOFError:
        return ""


def main():
    global HERE
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")      # ("Klingon Honor Guard.exe" reads UTF-8; a folder's name may have any letter)
    for a in sys.argv[1:]:
        if a.startswith("--root="): HERE = os.path.abspath(a.split("=", 1)[1])
    os.chdir(HERE)
    for b in ("System64", "System"):
        if os.path.isfile(os.path.join(HERE, b, "Unreal.exe")): bin_ = b; break
    else:
        fail(f"No engine in {HERE} (System64\\Unreal.exe or System\\Unreal.exe).")
    gamedir, remake, wait, args = os.environ.get("KHG_GAME_DIR", ""), False, False, []
    for a in sys.argv[1:]:
        if a.startswith("--game-dir="): gamedir = a.split("=", 1)[1]
        elif a == "--remake-data": remake = True
        elif a == "--wait": wait = True
        elif a == "--prepare" or a == "--fetch-oldunreal" or a.startswith("--root="): pass
        else: args.append(a)
    remembered = os.path.join(HERE, "System", "KHGInstall.txt")
    if not gamedir and os.path.isfile(remembered): gamedir = open(remembered, encoding="utf-8").readline().strip()
    if not gamedir and is_install(os.path.dirname(HERE)): gamedir = os.path.dirname(HERE)
    release = open(os.path.join(HERE, "KHGRelease.txt"), encoding="utf-8").read().strip() if os.path.isfile(os.path.join(HERE, "KHGRelease.txt")) else ""
    stamp_file = os.path.join(HERE, "System", "KHGData.txt")
    current = open(stamp_file, encoding="utf-8").read().strip() if os.path.isfile(stamp_file) else ""
    # RecompLauncher (--wait): what is made already starts without the install (the player may have deleted it)
    ready = wait and not remake and bool(release) and current.startswith(release + " ") and os.path.isfile(os.path.join(HERE, "System", "Klingons.u"))
    if not is_install(gamedir) and not ready and not PREPARE: gamedir = ask_folder()
    if not is_install(gamedir) and not ready:
        fail(f"No Klingon Honor Guard install found{' in ' + gamedir if gamedir else ''} (it needs System\\Klingons.u, Maps, Textures, Sounds).")
    install = is_install(gamedir)
    gamedir = os.path.abspath(gamedir) if install else ""
    env = dict(os.environ, PATH=os.path.join(KIT, "ffmpeg") + os.pathsep + os.environ.get("PATH", ""))
    py = [sys.executable, "-I", *(["-B"] if sys.flags.dont_write_bytecode else []), os.path.join(KIT, "games", "khg", "tools", "make_game_data.py"), "--install", gamedir, "--engine", HERE,
          "--engine-bin", bin_]
    log = os.path.join(HERE, "System", "KHGData.log")
    # the game's part: made again when missing, made by another release, or from another install
    stamp = f"{release} {gamedir}" if install else current
    if PREPARE or remake or not os.path.isfile(os.path.join(HERE, "System", "Klingons.u")) or current != stamp:
        print(f"Making the game's part from your install (once; the log: {log})", flush=True)
        if PREPARE:      # a run that was canceled leaves the Kit's work folder and must never look finished
            shutil.rmtree(os.path.join(HERE, "KhgBuild"), ignore_errors=True)
            if os.path.isfile(stamp_file): os.remove(stamp_file)
        said = []
        with open(log, "w", encoding="utf-8", errors="replace") as lf:
            p = subprocess.Popen(py, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env, text=True, encoding="latin-1")
            for line in p.stdout:
                lf.write(line)
                if line.startswith("== "):
                    if not PREPARE or not line.startswith("== done in "): print(line.rstrip(), flush=True)
                else: said = said[-4:] + [line.rstrip()]
            p.wait()
        if (PREPARE and p.returncode) or not (os.path.isfile(os.path.join(HERE, "System", "Klingons.u")) and os.path.isfile(os.path.join(HERE, "System", "KhgAVI.u"))):
            if PREPARE: print("\n".join(said), flush=True)
            fail(f"Making the game's part failed: see {log}")
        open(stamp_file, "w", encoding="utf-8").write(stamp + "\n")
        open(remembered, "w", encoding="utf-8").write(gamedir + "\n")
    if PREPARE: return
    # the CD music, at every start (rips added later are found; tracks already there are kept)
    if install:
        with open(log, "a", encoding="utf-8", errors="replace") as lf:
            subprocess.run(py + ["--music"], stdout=lf, stderr=subprocess.STDOUT, env=env)
    # after a crash Unreal.exe finds its Running.ini and opens its safe-mode wizard, whose text is retail Unreal's (not in 227k's
    # patch nor in KHG): it cannot show it and exits. The game starts normally instead.
    try:
        os.remove(os.path.join(HERE, bin_, "Running.ini"))
    except OSError:
        pass
    # OpenGLDrv is no longer in the releases (XOpenGLDrv is): settings that name it would stop the engine at the start
    ini = os.path.join(HERE, bin_, "KHG.ini")
    if os.path.isfile(ini):
        with open(ini, encoding="latin-1", newline="") as f: text = f.read()
        new = re.sub(r"(?m)^((?:Game|Windowed)?RenderDevice=)OpenGLDrv\.OpenGLRenderDevice", r"\1XOpenGLDrv.XOpenGLRenderDevice", text)
        if new != text:
            with open(ini, "w", encoding="latin-1", newline="") as f: f.write(new)
    # the larger textures in HDTextures beside System (docs/HD_TEXTURES.md; scripts/make-full-packages.sh): ..\HDTextures first
    # in Paths (its packages, Klingons.u with the larger mesh skins among them, replace the game's of the same name), last in LangPaths;
    # taken out again when the folder is gone (the lines scripts/hd-install.sh writes)
    if os.path.isfile(ini):
        hd = os.path.isdir(os.path.join(HERE, "HDTextures")) and any(f.lower().endswith(".utx") for f in os.listdir(os.path.join(HERE, "HDTextures")))
        with open(ini, encoding="latin-1", newline="") as f: raw = f.read()
        nl = "\r\n" if "\r\n" in raw else "\n"
        lines = [l for l in raw.split(nl) if "../HDTextures/" not in l.replace("\\", "/")]
        if hd:
            i = next((i for i, l in enumerate(lines) if l.lower().startswith("paths=")), None)
            if i is not None: lines[i:i] = ["Paths=..\\HDTextures\\*.u", "Paths=..\\HDTextures\\*.utx"]   # (as Unreal Gold's Windows package)
            j = max((i for i, l in enumerate(lines) if l.lower().startswith("langpaths=")), default=None)
            if j is not None: lines[j + 1:j + 1] = ["LangPaths=..\\HDTextures\\*.<lang>"]
        new = nl.join(lines)
        if new != raw:
            with open(ini, "w", encoding="latin-1", newline="") as f: f.write(new)
    # (-ini=: a first word without "-" would be taken for the map to open)
    # (nothing inherited: "Klingon Honor Guard.exe" reads this script's output until it ends, the game must not hold it open)
    game = subprocess.Popen([os.path.join(HERE, bin_, "Unreal.exe"), *args, "-ini=KHG.ini", "-userini=KHGUser.ini"], cwd=os.path.join(HERE, bin_),
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, close_fds=True)
    if wait: sys.exit(game.wait())


if __name__ == "__main__":
    main()
