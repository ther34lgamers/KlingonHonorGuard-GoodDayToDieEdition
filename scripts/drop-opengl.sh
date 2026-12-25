#!/usr/bin/env bash
# Takes OpenGLDrv out of a staged 227k package (Unreal Gold's and Klingon Honor Guard's desktop releases, not the Linux ARM64 ones): the module, its texts (the game's list of
# renderers is made of them) and its settings; the ini templates name XOpenGLDrv instead. XOpenGLDrv is 227's own OpenGL 3.3 renderer, the one our
# renderers are checked against.
#   scripts/drop-opengl.sh <package folder>
set -euo pipefail
top="${1:?usage: $0 <package folder>}"
find "$top" \( -iname 'OpenGLDrv.*' \) \( -type f -o -type l \) -delete
find "$top" -type f \( -iname 'Default.ini' -o -iname 'DefaultLinux.ini' -o -iname 'DefaultUnrealED.ini' \) -print0 | while IFS= read -r -d '' f; do
  python3 -I - "$f" <<'PY'
import re, sys
p = sys.argv[1]; t = open(p, encoding="latin-1", newline="").read()
t = re.sub(r"(?ms)^\[OpenGLDrv\.OpenGLRenderDevice\].*?(?=^\[|\Z)", "", t)                                     # its settings
t = re.sub(r"(?m)^;(?:Game|Windowed)RenderDevice=X?OpenGLDrv\.[^\r\n]*\r?\n", "", t)                           # the alternatives in comments
t = re.sub(r"(?m)^;XOpenGLDrv\.XOpenGLRenderDevice new OpenGL 3\.3 rendev\.[^\r\n]*\r?\n", "", t)
t = re.sub(r"(?m)=OpenGLDrv\.OpenGLRenderDevice", "=XOpenGLDrv.XOpenGLRenderDevice", t)
open(p, "w", encoding="latin-1", newline="").write(t)
PY
done
left="$(find "$top" -type f ! -iname 'SHALinkerCache.ini' \( -iname '*.ini' -o -iname '*.int' \) -print0 | xargs -0 grep -lE '=OpenGLDrv\.' 2>/dev/null || true)"
[[ -z "$left" ]] || { echo "OpenGLDrv is still named in: $left" >&2; exit 1; }
