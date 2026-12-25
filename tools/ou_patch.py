#!/usr/bin/env python3
"""What Klingon Honor Guard's desktop release changes of OldUnreal's 227k files, run on the player's PC after the download is unpacked and
the release's own files are laid over it (the release holds none of OldUnreal's files):

  ou_patch.py <folder> [--keep-opengl] [--engine-folder System64|SystemARM64|System]

 - OpenGLDrv goes (its module, texts and settings; the ini templates name XOpenGLDrv instead); --keep-opengl (Linux ARM64) leaves it
 - SystemLocalized's text names UnrealShare.WhiteFont, which a KHG install does not have: Engine.MedFont takes its place
Idempotent. Prints "== text" lines for the setup window.
"""
import os, re, sys


def fix_ini(p):
    t = open(p, encoding="latin-1", newline="").read(); o = t
    t = re.sub(r"(?ms)^\[OpenGLDrv\.OpenGLRenderDevice\].*?(?=^\[|\Z)", "", t)                              # its settings
    t = re.sub(r"(?m)^;(?:Game|Windowed)RenderDevice=X?OpenGLDrv\.[^\r\n]*\r?\n", "", t)                    # the alternatives in comments
    t = re.sub(r"(?m)^;XOpenGLDrv\.XOpenGLRenderDevice new OpenGL 3\.3 rendev\.[^\r\n]*\r?\n", "", t)
    t = re.sub(r"(?m)=OpenGLDrv\.OpenGLRenderDevice", "=XOpenGLDrv.XOpenGLRenderDevice", t)
    if t != o: open(p, "w", encoding="latin-1", newline="").write(t)


def main():
    a = sys.argv[1:]; keep = "--keep-opengl" in a; a = [x for x in a if not x.startswith("--")]
    if len(a) != 1: sys.exit(__doc__)
    root = a[0]
    if not keep:
        print("== Taking OpenGLDrv out (XOpenGLDrv replaces it)", flush=True)
        for d, _, fs in os.walk(root):
            for f in fs:
                if f.lower().startswith("opengldrv."): os.remove(os.path.join(d, f))
                elif f.lower() in ("default.ini", "defaultlinux.ini", "defaultunrealed.ini"): fix_ini(os.path.join(d, f))
    print("== Replacing the font the text names", flush=True)
    loc = os.path.join(root, "SystemLocalized")
    for d, _, fs in os.walk(loc):
        for f in fs:
            p = os.path.join(d, f)
            try: b = open(p, "rb").read()
            except OSError: continue
            if b"UnrealShare.WhiteFont" in b: open(p, "wb").write(b.replace(b"UnrealShare.WhiteFont", b"Engine.MedFont"))


if __name__ == "__main__":
    main()
