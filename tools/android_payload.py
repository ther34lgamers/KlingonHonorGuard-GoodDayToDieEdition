#!/usr/bin/env python3
"""Stage OldUnreal 227k's engine for Klingon Honor Guard's Android app (forked from tools/android_payload.py) (arm64): every ELF becomes an extracted native library, listed in assets/ue-payload.txt:

    lib <packaged> <real name>    -> files/glibc/<real name>              glibc, libstdc++, SDL3, OpenAL... (the loader's --library-path)
    mod <packaged> <real name>    -> files/game/SystemARM64/<real name>   engine modules and executables (symlinks)
    gconv <packaged> <real name>  -> files/gconv/<real name>              glibc charset converters (GCONV_PATH)

The APK carries the engine and game binaries only: OldUnreal's 227k Linux ARM64 build (third_party/oldunreal-227k, scripts/fetch-deps.sh)
plus NabGpuDrv (scripts/build-gpudrv.sh 227 linux-arm64) and the software renderer SoftDrv227 (PKG=SoftDrv227 PLATFORM=linux-arm64
scripts/build-softdrv.sh), whose license requires its source with every copy: assets/SoftDrv-source.zip (scripts/softdrv-source.sh
--tree). The player supplies the game data: an Unreal Gold folder with 227k applied.
Also staged: assets/engine (227's DefaultLinux.ini and DefUser.ini, the templates of the app's ini files), assets/expected-data.txt (size
and path of every data file of a complete install, from UNREAL_DIR: names and sizes only, no content) and the launcher icon (from the
install's Help/Unreal.ico into android/app/src/unreal-res, git-ignored like all game-derived files).
Run scripts/android-libs.sh first (patched glibc, shim, GPU executor).
  android_payload.py [--engine DIR] [--sysroot DIR]
"""
import argparse, os, re, shutil, subprocess, sys

GAME_FOLDER = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
root = os.path.dirname(os.path.dirname(GAME_FOLDER))                  # the shared part: two levels up in this repository (.) ...
if not (os.path.basename(os.path.dirname(GAME_FOLDER)) == "games" and os.path.exists(os.path.join(root, "tools/uepkg.py"))): root = GAME_FOLDER   # ... the root in the flat release repo
SKIP = {"OpenGLDrv.so", "XOpenGLDrv.so", "Editor.so"}                    # GL devices cannot run in the glibc process; no editor
OWN = {"libc.so.6", "libm.so.6", "ld-linux-aarch64.so.1", "ld-linux-x86-64.so.2"}                # patched copies from android-libs.sh
BUILT = {"System/" + f for f in ("Klingons.u", "KhgAVI.u", "KhgVideo.u", "KHG.ini", "KHGUser.ini")}   # made by each player's PC or release: any size
DATA_DIRS = ("System", "Maps", "Textures", "Sounds")                      # what the data check expects (SystemLocalized, Help, Videos: optional)


GCONV = {"ANSI_X3.110.so", "CP1252.so", "ISO8859-1.so", "ISO8859-15.so", "UNICODE.so", "UTF-16.so", "UTF-32.so", "UTF-7.so"}   # the converters the app carries (all build/sysroot-arm64 has)
ABIS = {  # abi: (227k engine folder, build platform, multiarch triple, executable suffix, manifest)
    "arm64-v8a": ("SystemARM64", "linux-arm64", "aarch64-linux-gnu", "arm64", "ue-payload.txt"),
    "x86_64": ("System64", "linux-amd64", "x86_64-linux-gnu", "amd64", "ue-payload-x86_64.txt")}


def needed(p):
    out = subprocess.run(["readelf", "-d", p], capture_output=True, text=True).stdout
    return re.findall(r"NEEDED.*\[(.+)\]", out)


def stage_assets(assets, data):
    """expected-data.txt: every file of the data folder (scripts/android-data.sh) the game needs, with its size (-1: not checked,
    each PC's build differs). Not the materials (NabNrm_*): they are optional, and the app wants every listed file."""
    lines = []
    for d in DATA_DIRS:
        for dp, _, fs in os.walk(os.path.join(data, d)):
            for f in fs:
                full = os.path.join(dp, f); rel = os.path.relpath(full, data)
                if f.startswith("NabNrm_"): continue
                lines.append(f"{-1 if rel in BUILT else os.path.getsize(full)}\t{rel}")
    if not lines: sys.exit(f"no data folder at {data} (scripts/android-data.sh)")
    open(os.path.join(assets, "expected-data.txt"), "w").write("\n".join(sorted(lines, key=lambda l: l.split("\t", 1)[1])) + "\n")
    print(f"assets: {len(lines)} expected data files (from {data})")


def stage_icon():
    """Launcher icon: the game's icon (scripts/package-release.sh takes it from the install's Khg.exe)."""
    from PIL import Image
    png = os.path.join(root, "build/khg/KlingonHonorGuard.png"); res = os.path.join(GAME_FOLDER, "android/app/src/khg-res")
    shutil.rmtree(res, ignore_errors=True)
    if not os.path.exists(png): print("no", png, "- the app gets no icon (scripts/package-release.sh makes it)", file=sys.stderr); return
    im = Image.open(png).convert("RGBA")
    for dens, k in {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}.items():
        d = os.path.join(res, f"mipmap-{dens}"); os.makedirs(d)
        fg = Image.new("RGBA", (round(108 * k),) * 2, (0, 0, 0, 0)); s = round(60 * k)
        fg.alpha_composite(im.resize((s, s), Image.NEAREST), ((fg.width - s) // 2,) * 2); fg.save(os.path.join(d, "ic_launcher_foreground.png"))
        im.resize((round(48 * k),) * 2, Image.NEAREST).save(os.path.join(d, "ic_launcher.png"))
    sys.path.insert(0, os.path.join(root, "tools")); import android_banner; android_banner.banner(im, res)    # Android TV's launcher banner
    print(f"icon: {im.size[0]}x{im.size[1]} from {png}")


def softdrv_source(out):
    """The SoftDrv port's complete source and license as a zip (the Unreal-SoftDrv tree, scripts/softdrv-source.sh), as NAB's APK
    carries it."""
    import tempfile, zipfile
    with tempfile.TemporaryDirectory() as tmp:
        tree = os.path.join(tmp, "Unreal-SoftDrv")
        subprocess.run([os.path.join(root, "scripts/softdrv-source.sh"), tree], check=True)
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            for d, _, files in sorted(os.walk(tree)):
                for f in sorted(files):
                    full = os.path.join(d, f); z.write(full, os.path.relpath(full, tmp))
    print(f"assets: SoftDrv-source.zip ({os.path.getsize(out) // 1024} KB, the software renderer's source and license)")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--abi", default="arm64-v8a", choices=sorted(ABIS),
                    help="x86_64: ChromeOS on Intel/AMD and the x86_64 emulator (227k's linux-amd64 build, build/sysroot-x86_64, jniLibs/x86_64, "
                         "assets/ue-payload-x86_64.txt; only the libraries and their manifest, the shared assets come from the arm64 run)")
    ap.add_argument("--engine")
    sr0 = os.path.join(root, "build/sysroot-arm64")
    ap.add_argument("--sysroot", default=sr0 if os.path.isdir(sr0) else os.path.join(root, "build/sysroot-arm64"))
    a = ap.parse_args(); sysdir, plat, tri, sfx, manifest_name = ABIS[a.abi]; x86 = a.abi == "x86_64"
    a.engine = a.engine or os.path.join(root, "third_party/oldunreal-227k/patch-linux", sysdir)
    if x86 and a.sysroot.endswith("sysroot-arm64"): a.sysroot = os.path.join(root, "build/sysroot-x86_64")
    jni = os.path.join(GAME_FOLDER, "android/app/src/main/jniLibs", a.abi); assets = os.path.join(GAME_FOLDER, "android/app/src/main/assets")
    os.makedirs(jni, exist_ok=True); os.makedirs(assets, exist_ok=True)
    if not os.path.exists(os.path.join(jni, "libue227exe.so")): sys.exit(f"run ANDROID_ABI={a.abi} scripts/android-libs.sh first")
    for f in os.listdir(jni):                                              # keep android-libs.sh's files, replace an earlier engine payload
        if re.match(r"lib(ue\d+|dep\d+|gconv\d+)\.so$", f): os.remove(os.path.join(jni, f))
    gpu = os.path.join(root, f"build/nabgpudrv/227/{plat}/NabGpuDrv.so")
    if not os.path.exists(gpu): sys.exit("no " + gpu + f" (scripts/build-gpudrv.sh 227 {plat})")
    sr = a.sysroot; deps = os.path.join(root, "build/khg/android-deps/lib")                 # (libatomic: 227k's ARM64 build only)
    dirs = [a.engine] + ([] if x86 else [deps]) + [f"{sr}/lib/{tri}", f"{sr}/usr/lib/{tri}"]
    find = lambda n: next((os.path.realpath(os.path.join(d, n)) for d in dirs if os.path.exists(os.path.join(d, n))), None)
    mods = {f: os.path.join(a.engine, f) for f in os.listdir(a.engine) if f.endswith(".so") and not f.startswith("lib") and f not in SKIP}
    mods["NabGpuDrv.so"] = gpu
    ax = os.path.join(root, f"build/axopengl/227/{plat}/AXOpenGLDrv.so")      # the GPU renderer with per-pixel lighting (docs/RENDERERS.md)
    if not os.path.exists(ax): sys.exit("no " + ax + f" (scripts/build-axopengl.sh 227 {plat})")
    mods["AXOpenGLDrv.so"] = ax
    soft = os.path.join(root, f"build/softdrv227/{plat}/SoftDrv.so")
    if not os.path.exists(soft): sys.exit("no " + soft + f" (PKG=SoftDrv227 PLATFORM={plat} scripts/build-softdrv.sh)")
    mods["SoftDrv.so"] = soft
    vid = os.path.join(root, f"build/khg/KhgVideo/{plat}/KhgVideo.so")         # the video player (scripts/build-video.sh)
    if not os.path.exists(vid): sys.exit("no " + vid + f" (scripts/build-video.sh {plat})")
    mods["KhgVideo.so"] = vid
    exes = {f: os.path.join(a.engine, f) for f in (f"unreal-bin-{sfx}", f"ucc-bin-{sfx}")}
    manifest = []; n = 0
    def put(kind, src, real, prefix):
        nonlocal n; n += 1; name = f"lib{prefix}{n}.so"
        shutil.copy2(src, os.path.join(jni, name)); os.chmod(os.path.join(jni, name), 0o755); manifest.append(f"{kind} {name} {real}")
        if real == "SDLDrv.so":       # the gamepad's D-pad (the shim's virtual joystick hat): tools/patch_sdldrv_hat.py
            subprocess.run([sys.executable, "-I", os.path.join(root, "tools/patch_sdldrv_hat.py"), os.path.join(jni, name)], check=True)
            os.remove(os.path.join(jni, name) + ".orig")
    for f, p in sorted(exes.items()) + sorted(mods.items()): put("mod", p, f, "ue")
    seen = {}; todo = list(exes.values()) + list(mods.values())
    while todo:
        p = todo.pop()
        for d in needed(p):
            if d in seen or d in OWN or d in mods: continue
            src = find(d)
            if not src: print("MISSING dependency", d, "of", os.path.basename(p), file=sys.stderr); continue
            seen[d] = src; todo.append(src)
    for d, src in sorted(seen.items()): put("lib", src, d, "dep")
    gdir = f"{sr}/usr/lib/{tri}/gconv"
    for f in sorted(os.listdir(gdir)):
        if f in GCONV: put("gconv", os.path.join(gdir, f), f, "gconv")
    if not x86: shutil.copy2(os.path.join(gdir, "gconv-modules"), os.path.join(assets, "gconv-modules"))   # the same text for both ABIs
    for packaged, real in (("libc_so_6.so", "libc.so.6"), ("libm_so_6.so", "libm.so.6")): manifest.append(f"lib {packaged} {real}")
    open(os.path.join(assets, manifest_name), "w").write("\n".join(manifest) + "\n")
    if x86:                                                              # the shared assets are the arm64 run's
        tot = sum(os.path.getsize(os.path.join(jni, f)) for f in os.listdir(jni))
        print(f"{len(manifest)} files in {manifest_name}: {len(mods)} modules + {len(exes)} executables + {len(seen)} libraries; jniLibs/{a.abi} {tot / 1048576:.1f} MB")
        return
    data = os.environ.get("KHG_ANDROID_DATA", os.path.join(root, "build/khg/android-data/KlingonHonorGuard"))
    stage_assets(assets, data); stage_icon(); softdrv_source(os.path.join(assets, "SoftDrv-source.zip"))
    tot = sum(os.path.getsize(os.path.join(jni, f)) for f in os.listdir(jni))
    print(f"{len(manifest)} files in the manifest: {len(mods)} modules + {len(exes)} executables + {len(seen)} libraries; jniLibs {tot / 1048576:.1f} MB")


if __name__ == "__main__":
    main()
