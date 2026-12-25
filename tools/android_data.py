#!/usr/bin/env python3
"""The Android app's data folder, made with a desktop release (Linux or Windows) from the player's own install:

  KlingonHonorGuard-Android-Data.sh [--game-dir=DIR] [--out=DIR] [--push]          (Linux release)
  "Klingon Honor Guard Android Data.bat" [--game-dir=DIR] [--out=DIR] [--push]     (Windows release)

  -> <release>/Android/KlingonHonorGuard (or --out): copy it to the device as /sdcard/KlingonHonorGuard (a USB cable and a file
     manager, or --push: adb push, with USB debugging on), then open the app, grant "All files access" and check the data.

The folder is made fresh, as the first start of the desktop game makes its own: 227k's packages, text, textures and sounds from
this release, then Kit/games/khg/tools/make_game_data.py with this PC's 227k (its ucc compiles the game's scripts; the packages
are the same on every platform): the game's packages, maps, textures, sounds, videos, the CD music (KHG_MUSIC_DIR or the
install's Music folder) and the materials; KHG.ini and KHGUser.ini go to System as the app's templates. The engine itself is
not copied: the app brings 227k for Android. The repository's scripts/android-data.sh does the same from a checkout.
The install is found as the launchers find it: --game-dir; KHG_GAME_DIR; System/KHGInstall.txt; the release's parent; asked.
"""
import os, platform, shutil, subprocess, sys

HERE = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))))   # the release
KIT = os.path.join(HERE, "Kit")
WINDOWS = os.name == "nt"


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


def engine_bin():
    """This PC's engine folder in the release (the one the launcher runs)."""
    if WINDOWS:
        cands = [("System64", "UCC.exe"), ("System", "UCC.exe")]
    else:
        m = os.environ.get("KHG_ARCH") or platform.machine().lower()
        cands = {"x86_64": [("System64", "ucc-bin-amd64"), ("System", "ucc-bin-x86")], "amd64": [("System64", "ucc-bin-amd64")],
                 "aarch64": [("SystemARM64", "ucc-bin-arm64")], "arm64": [("SystemARM64", "ucc-bin-arm64")]}.get(m, [("System", "ucc-bin-x86")])
    for b, exe in cands:
        if os.path.isdir(os.path.join(HERE, b)) and (find_ci(os.path.join(HERE, b), exe) or find_ci(os.path.join(HERE, b), "ucc-bin")):
            return b
    for b, _ in cands:
        if os.path.isdir(os.path.join(HERE, b)): return b
    sys.exit(f"No engine for this PC in {HERE}.")


def linux_ini(path):
    """A template made by the Windows engine, in the Linux engine's terms (the app runs 227k for Linux ARM64): '/' in the path
    keys, the SDL client (SDLDrv.SDLClient, the app's: UseJoystick and the window settings) instead of WinDrv's."""
    t = open(path, encoding="latin-1").read(); nl = "\r\n" if "\r\n" in t else "\n"
    out = []
    for l in t.split(nl):
        k = l.split("=", 1)[0].strip().lower()
        if "=" in l and k in ("paths", "cachepath", "savepath", "langpaths", "compressdir"): l = l.replace("\\", "/")
        elif l.strip().lower() == "[windrv.windowsclient]": l = "[SDLDrv.SDLClient]"
        elif k == "viewportmanager": l = "ViewportManager=SDLDrv.SDLClient"
        out.append(l)
    open(path, "w", encoding="latin-1", newline="").write("\n".join(out))


def main():
    gamedir, out, push = os.environ.get("KHG_GAME_DIR", ""), os.path.join(HERE, "Android", "KlingonHonorGuard"), False
    for a in sys.argv[1:]:
        if a.startswith("--game-dir="): gamedir = a.split("=", 1)[1]
        elif a.startswith("--out="): out = a.split("=", 1)[1]
        elif a == "--push": push = True
        elif a in ("-h", "--help"): print(__doc__); return
        else: sys.exit(f"unknown option {a} (--game-dir=DIR, --out=DIR, --push)")
    remembered = os.path.join(HERE, "System", "KHGInstall.txt")
    if not gamedir and os.path.isfile(remembered): gamedir = open(remembered, encoding="utf-8").readline().strip()
    if not gamedir and is_install(os.path.dirname(HERE)): gamedir = os.path.dirname(HERE)
    if not is_install(gamedir):
        try:
            gamedir = input("Your Klingon Honor Guard folder (the one with System, Maps, Textures, Sounds and Avi): ").strip().strip('"')
        except EOFError:
            gamedir = ""
    if not is_install(gamedir):
        sys.exit(f"No Klingon Honor Guard install found{' in ' + gamedir if gamedir else ''} (it needs System/Klingons.u, Maps, Textures, Sounds).")
    gamedir, out = os.path.abspath(gamedir), os.path.abspath(out)
    if os.path.basename(out) != "KlingonHonorGuard":
        print(f"(the folder on the device must be /sdcard/KlingonHonorGuard or chosen in the app; this one is named {os.path.basename(out)})")
    b = engine_bin()

    print(f"Making the Android data folder {out}\n  from {gamedir} with this release's 227k ({b})", flush=True)
    if os.path.isdir(out): shutil.rmtree(out)
    os.makedirs(os.path.join(out, "System"))
    for f in sorted(os.listdir(os.path.join(HERE, "System"))):          # 227k's packages and KhgVideo.u (the game's are made again)
        if f.lower().endswith(".u"): shutil.copy2(os.path.join(HERE, "System", f), os.path.join(out, "System", f))
    for d in ("SystemLocalized", "Help", "Textures", "Sounds"):
        if os.path.isdir(os.path.join(HERE, d)): shutil.copytree(os.path.join(HERE, d), os.path.join(out, d))
    shutil.copytree(os.path.join(HERE, b), os.path.join(out, b), symlinks=True)   # this PC's engine: the build's ucc only
    for ini in ("KHG.ini", "KHGUser.ini"):                               # the templates are made fresh, not the desktop's settings
        p = os.path.join(out, b, ini)
        if os.path.exists(p): os.remove(p)
    env = dict(os.environ)
    if os.path.isdir(os.path.join(KIT, "ffmpeg")): env["PATH"] = os.path.join(KIT, "ffmpeg") + os.pathsep + env.get("PATH", "")
    log = os.path.join(out, "KHGAndroidData.log")
    cmd = [sys.executable, "-I", os.path.join(KIT, "games", "khg", "tools", "make_game_data.py"), "--install", gamedir,
           "--engine", out, "--engine-bin", b]
    with open(log, "w", encoding="utf-8", errors="replace") as lf:
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env, text=True, encoding="latin-1")
        for line in p.stdout:
            lf.write(line)
            if line.startswith("== ") or line.startswith("materials:") or "skipped" in line: print(line.rstrip(), flush=True)
        p.wait()
    for ini in ("KHG.ini", "KHGUser.ini"):
        src = os.path.join(out, b, ini)
        if os.path.isfile(src):
            shutil.move(src, os.path.join(out, "System", ini))
            if WINDOWS: linux_ini(os.path.join(out, "System", ini))
    shutil.rmtree(os.path.join(out, b), ignore_errors=True)
    shutil.move(log, os.path.join(out, "System", "KHGAndroidData.log"))
    need = [os.path.join(out, "System", n) for n in ("Klingons.u", "KhgAVI.u", "KHG.ini", "KHGUser.ini")]
    missing = [os.path.basename(n) for n in need if not os.path.isfile(n)]
    if p.returncode or missing:
        sys.exit(f"Making the data folder failed{' (missing ' + ', '.join(missing) + ')' if missing else ''}: see {out}/System/KHGAndroidData.log")
    size = sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(out) for f in fs)
    print(f"data folder: {out} ({size / 2**30:.1f} GB)")
    if push:
        adb = shutil.which("adb")
        if not adb: sys.exit("--push needs adb (Android platform-tools) on the PATH; or copy the folder with a file manager.")
        devs = [l.split()[0] for l in subprocess.run([adb, "devices"], capture_output=True, text=True).stdout.splitlines()[1:]
                if l.strip().endswith("device")]
        if not devs: sys.exit("adb sees no device: connect it with USB debugging on (and allow this PC on the device), then run again.")
        if len(devs) > 1 and not os.environ.get("ANDROID_SERIAL"):
            sys.exit(f"adb sees {len(devs)} devices ({', '.join(devs)}): set ANDROID_SERIAL to the one to use, then run again.")
        print("pushing to /sdcard/KlingonHonorGuard (adb push --sync) ...", flush=True)
        r = subprocess.run([adb, "push", "--sync", out, "/sdcard/"])
        if r.returncode: sys.exit("adb push failed (is the device connected, with USB debugging allowed?)")
        print("done: open the app, grant \"All files access\", then \"Save location and check data\".")
    else:
        print("Copy this folder to the device as /sdcard/KlingonHonorGuard (or run again with --push, USB debugging on), then open the app.")


if __name__ == "__main__":
    main()
