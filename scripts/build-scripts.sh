#!/usr/bin/env bash
# Compiles Klingon Honor Guard's script packages with OldUnreal 227k's ucc, in a sandbox. UCC=linux (default): 227k's
# Linux ucc (amd64) with tools/patch_ucc_none.py applied to a copy of its Editor.so (it crashes on every None constant in
# an assignment or argument, and KHG has them everywhere). UCC=windows: 227k's Windows UCC.exe (x86) under Wine, which has
# no such crash. Packages are the same on every platform.
#   Klingons    the game (src/scripts/original/Klingons, exported from the install where that folder is missing; converted by tools/convert_source.py with the hand edits of
#               src/scripts/klingons-on-227k/edits.py), its art taken whole from the original Klingons.u
#               (tools/art_package.py -> build/khg/make227k/Art/KlingonsArt.u), its fonts rebuilt for #exec Font Import
#               (tools/uepkg_assets.py fonts), its default properties decoded from the original (tools/defaults_merge.py)
#   KhgVideo    the port's video player for the game's `playavi` (src/scripts/klingons-on-227k/KhgVideo; native module:
#               scripts/build-video.sh)
#   KhgAVI      what the game had in its own WinDrv.u (AVITrigger, AVITeleporter), converted the same way; 227k's WinDrv
#               is its Windows viewport, so the maps' imports are renamed (tools/convert_map.py: same length, in place)
#
#   scripts/build-scripts.sh          KHG_GAME_DIR (default ~/Games/KlingonHonorGuard)
# Output build/khg/System/*.u. Needs third_party/oldunreal-227k/patch-linux (or patch-windows and wine for UCC=windows;
# Wine's prefix is build/khg/wineprefix), from scripts/fetch-deps.sh. The installs are only read. `ucc make` keeps an existing .u (outputs are deleted first;
# only a run that prints "Parsing"/"Compiling" did anything).
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
game="${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}"; ucc="${UCC:-linux}"
pw="$repo/third_party/oldunreal-227k/patch-windows"; pl="$repo/third_party/oldunreal-227k/patch-linux"
[[ -f "$game/System/Klingons.u" ]] || { echo "no Klingon Honor Guard install at $game (set KHG_GAME_DIR)" >&2; exit 2; }
case "$ucc" in
  linux) [[ -x "$pl/System64/ucc-bin-amd64" ]] || { echo "no $pl (scripts/fetch-deps.sh)" >&2; exit 2; }; patch="$pl" ;;
  windows) [[ -f "$pw/System/UCC.exe" ]] || { echo "no $pw (scripts/fetch-deps.sh)" >&2; exit 2; }; patch="$pw"
    command -v wine > /dev/null || { echo "wine is needed" >&2; exit 2; } ;;
  *) echo "UCC is linux or windows" >&2; exit 2 ;;
esac
work="$repo/build/khg/make227k"; out="$repo/build/khg/System"
orig="$GAME_FOLDER/src/scripts/original"; ours="$GAME_FOLDER/src/scripts/klingons-on-227k"
mkdir -p "$work/Art" "$out"
# the game's own sources: this repository's export, or (the release repository carries none) exported from the install
if [[ ! -d "$orig/Klingons/Classes" ]]; then
  orig="$repo/build/khg/original"; rm -rf "${orig:?}"
  for p in Klingons WinDrv; do python3 -I "$repo/tools/uepkg.py" export-scripts "$game/System/$p.u" "$orig" > /dev/null; done
fi

# the engine. Windows: a copy of 227k's System folder (UCC.exe, the DLLs, 227k's packages). Linux: a copy of System64
# (227's ucc make looks for the packages next to itself, so System's packages are linked in) with Editor.so patched.
rm -rf "${work:?}/System" "${work:?}/System64" "${work:?}/home"; mkdir -p "$work/home"
if [[ "$ucc" == windows ]]; then
  cp -a "$pw/System" "$work/System"; bin="$work/System"
else
  cp -a "$pl/System64" "$work/System64"; bin="$work/System64"
  for f in "$pl"/System/*.u; do [[ -e "$bin/$(basename "$f")" ]] || ln -s "$(readlink -f "$f")" "$bin/$(basename "$f")"; done
  python3 -I "$repo/tools/patch_ucc_none.py" "$bin/Editor.so" | sed 's/^/ucc: /'
fi
rm -f "${work:?}/SystemLocalized"; ln -sfn "$(readlink -f "$patch/SystemLocalized")" "$work/SystemLocalized"
# content: the game's textures and sounds, beside 227k's own (the game's copy wins where both have one)
for d in Textures Sounds; do
  rm -rf "${work:?}/$d"; mkdir -p "$work/$d"
  for f in "$patch/$d"/* "$game/$d"/*; do [[ -e "$f" ]] && ln -sfn "$(readlink -f "$f")" "$work/$d/$(basename "$f")"; done
done

# the art package (made again when the tool or the game file is newer)
art="$work/Art/KlingonsArt.u"
if [[ ! -f "$art" || "$GAME_FOLDER/tools/art_package.py" -nt "$art" || "$game/System/Klingons.u" -nt "$art" ]]; then
  python3 -I "$GAME_FOLDER/tools/art_package.py" "$game/System/Klingons.u" "$art" --report
fi

# sources: converted originals with the hand edits
pkgs=(Klingons KhgAVI KhgVideo)
rm -rf "${work:?}/Klingons" "${work:?}/KhgAVI" "${work:?}/KhgVideo"
python3 -I "$GAME_FOLDER/tools/convert_source.py" "$orig/Klingons/Classes" "$work/Klingons/Classes" --art '..\Art\KlingonsArt.u' \
  --edits "$ours/edits.py" --report
# classes the port adds to the game's package (KhgUtil: 219 engine functions rebuilt)
[[ -d "$ours/Klingons/Classes" ]] && cp -f "$ours"/Klingons/Classes/*.uc "$work/Klingons/Classes/"
# Pawn.PlayerName/TeamName/Team/Score -> PlayerReplicationInfo (needs 227k's Core and Engine scripts for the types)
base="$repo/build/khg/base227k"
for p in Core Engine; do [[ -d "$base/$p/Classes" ]] || python3 -I "$repo/tools/uepkg.py" export-scripts "$pw/System/$p.u" "$base" > /dev/null; done
python3 -I "$GAME_FOLDER/tools/pri_rewrite.py" "$work/Klingons/Classes" "$base" Core Engine
# object literals without a package (Mesh'PawnDisGuy'): Unreal 219 found them, 227's compiler wants the package
python3 -I "$repo/tools/qualify_objects.py" "$game/System/Klingons.u" "$work/Klingons/Classes" --apply --own | sed 's/^/object literals: /'
python3 -I "$GAME_FOLDER/tools/convert_source.py" "$orig/WinDrv/Classes" "$work/KhgAVI/Classes" --report | sed 's/^/KhgAVI: /'
python3 -I "$repo/tools/qualify_objects.py" "$game/System/WinDrv.u" "$work/KhgAVI/Classes" --apply | sed 's/^/KhgAVI object literals: /'
# KhgVideo: the video player (native: src/native/KhgVideo, built by scripts/build-video.sh from the header ucc
# writes into KhgVideo/Inc)
cp -r "$ours/KhgVideo" "$work/KhgVideo"; mkdir -p "$work/KhgVideo/Inc"
if [[ "$ucc" == windows ]]; then vmod="$repo/build/khg/KhgVideo/windows-x86/KhgVideo.dll"; else vmod="$repo/build/khg/KhgVideo/linux-amd64/KhgVideo.so"; fi
[[ -f "$vmod" ]] || { echo "no $vmod: run scripts/build-video.sh first (ucc binds KhgVideo's native functions)" >&2; exit 2; }
cp -f "$vmod" "$bin/"
# fonts: the PCX files the #exec Font Import lines name, rebuilt from the original fonts
fonts="$work/fonts"; rm -rf "${fonts:?}"; python3 -I "$repo/tools/uepkg_assets.py" fonts "$game/System/Klingons.u" "$fonts" | tail -1
grep -h -i -E '^\s*#exec\s+font\s+import' "$work"/Klingons/Classes/*.uc | tr -d '\r' | while read -r line; do
  file="$(sed -E 's/.*[Ff][Ii][Ll][Ee]=([^ ]+).*/\1/' <<< "$line" | tr '\\' '/')"; name="$(sed -E 's/.*[Nn][Aa][Mm][Ee]=([^ ]+).*/\1/' <<< "$line")"
  [[ -f "$fonts/$name.pcx" ]] || { echo "font $name: no rebuilt PCX" >&2; continue; }
  mkdir -p "$work/Klingons/$(dirname "$file")"; cp -f "$fonts/$name.pcx" "$work/Klingons/$file"
done
# default properties: decoded from the original package (the game's own classes get their whole block)
dsys="$work/defaults-src"; rm -rf "${dsys:?}"; mkdir -p "$dsys"
for f in "$game"/System/*.u; do ln -s "$f" "$dsys/"; done; ln -s "$game/System/WinDrv.u" "$dsys/KhgAVI.u"   # KhgAVI is WinDrv renamed
NAB_SYS="$dsys" UT_SYS=/nonexistent U469_SYS=/nonexistent python3 -I "$repo/tools/defaults_merge.py" apply "$work" Klingons KhgAVI 2>&1 \
  | grep -E "^TOTAL" | sed 's/^/class defaults from the original package: /' || true

ini="$bin/Make.ini"
if [[ "$ucc" == windows ]]; then cp "$bin/Default.ini" "$ini"; else cp "$bin/DefaultLinux.ini" "$ini"; cp "$bin/DefUser.ini" "$bin/MakeUser.ini"; fi
python3 -I - "$ini" "${pkgs[@]}" <<'PYEOF'
import sys
p = sys.argv[1]; s = open(p, encoding="latin-1").read(); nl = "\r\n" if "\r\n" in s else "\n"; L = s.split(nl)
# only what the game builds on: Unreal's own packages (UnrealShare, UnrealI, ...) have classes of the same names
first = min(i for i, l in enumerate(L) if l.startswith("EditPackages="))
L = [l for l in L if not l.startswith("EditPackages=")]
L[first:first] = ["EditPackages=" + k for k in ["Core", "Engine", "Editor", "IpDrv"] + sys.argv[2:]]
open(p, "w", encoding="latin-1").write(nl.join(L))
PYEOF
for p in "${pkgs[@]}"; do rm -f "${bin:?}/${p:?}.u" "${out:?}/${p:?}.u"; done
log="$work/make.log"; ulimit -c 0
if [[ "$ucc" == windows ]]; then
  export WINEPREFIX="$repo/build/khg/wineprefix" WINEDEBUG=-all; mkdir -p "$WINEPREFIX"
  ( cd "$bin" && timeout -s KILL 1200 wine UCC.exe make ini=Make.ini -silent > "$log" 2>&1 ) || true
  [[ -f "$bin/UCC.log" ]] && cp -f "$bin/UCC.log" "$work/ucc.log"
else
  # a fixed UUID node for ucc's package GUIDs (tools/shims/ue227_nodeid.cpp: 227's own lookup crashed now and then)
  shim="$repo/build/tools/ue227_nodeid.so"; mkdir -p "$repo/build/tools"
  [[ -f "$shim" ]] || g++ -shared -fPIC -O2 "$repo/tools/shims/ue227_nodeid.cpp" -o "$shim"
  ( cd "$bin" && HOME="$work/home" LD_PRELOAD="$shim" timeout -s KILL 1200 ./ucc-bin-amd64 make ini=Make.ini userini=MakeUser.ini -silent > "$log" 2>&1 ) || true
  [[ -f "$bin/ucc-bin-amd64.log" ]] && cp -f "$bin/ucc-bin-amd64.log" "$work/ucc.log"
fi
tr '\r' '\n' < "$log" > "$log.txt"
echo "parsed: $(grep -c '^Parsing' "$log.txt")  compiled: $(grep -c '^Compiling' "$log.txt")  warnings: $(grep -c -i 'warning' "$log.txt")"
grep -E '\.uc\([0-9]+\) : Error|Error,|Critical|Failure|General protection' "$log.txt" | grep -v 'Parent class' | head -30 || true
ok=1; for p in "${pkgs[@]}"; do
  if [[ -f "$bin/$p.u" ]]; then cp -f "$bin/$p.u" "$out/$p.u"; echo "$p: $out/$p.u ($(stat -c %s "$out/$p.u") bytes)"
  else ok=0; echo "$p: not built (log: ${log#$repo/}.txt)"; fi
done
[[ $ok == 1 ]]
