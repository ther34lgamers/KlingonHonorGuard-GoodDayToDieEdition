#!/usr/bin/env bash
# Builds a patched (v1.1) Klingon Honor Guard install from the two CD images, without running anything from them.
#
#   scripts/extract-discs.sh <Disc 1.iso> <Disc 2.iso> [<install folder>]
#       install folder: default $KHG_GAME_DIR, else ~/Games/KlingonHonorGuard; it must not exist yet (or be empty).
#
# Disc 1 holds an InstallShield 5 setup (DATA1.CAB) and the v1.1 patch (Patch/data1.cab); Disc 2 the briefing and
# cutscene videos (Avi/). The script unpacks both cabinets with unshield and lays the files out as the installer did:
#   System/    program DLLs, base packages, Klingons.u, the inis and ints; then the v1.1 patch on top (it replaces the
#              engine DLLs and base packages, adds D3DDrv, OGlDrv and IpServer, and the new launcher Khg.exe; it leaves
#              Klingons.u alone). Ini/int files whose name differs only in case are replaced, not duplicated.
#   Maps/ Textures/ Sounds/   from the cabinet;  Music/  empty (the game's music is CD audio, not on these data images)
#   Avi/       the 35 videos of Disc 2 and INTRO.AVI from the root of Disc 1 (WinDrv.dll plays intro.avi from the CD root)
# The v1.0 System files (before the patch) are kept in build/khg/v1.0-System for comparisons.
# data/manifest.sha256 lists what this produces (check: cd <install> && sha256sum -c <repo>/data/manifest.sha256).
#
# Needs 7z and unshield. Without a system unshield, the Ubuntu packages are fetched with `apt-get download` (no root)
# and unpacked into build/tools/unshield.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
[[ $# -ge 2 ]] || { sed -n '4,5p' "$0" >&2; exit 2; }
disc1="$(realpath "$1")"; disc2="$(realpath "$2")"; out="${3:-${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}}"
[[ -f "$disc1" && -f "$disc2" ]] || { echo "no such disc image: $1 / $2" >&2; exit 2; }
[[ ! -e "$out" || -z "$(ls -A "$out")" ]] || { echo "$out exists and is not empty" >&2; exit 2; }
command -v 7z >/dev/null || { echo "7z is needed (p7zip)" >&2; exit 2; }

unshield=(unshield)
if ! command -v unshield >/dev/null; then
  u="$repo/build/tools/unshield"
  if [[ ! -x "$u/root/usr/bin/unshield" ]]; then
    mkdir -p "$u/deb"; ( cd "$u/deb" && apt-get download unshield libunshield1 )
    for f in "$u"/deb/*.deb; do dpkg -x "$f" "$u/root"; done
  fi
  unshield=(env LD_LIBRARY_PATH="$u/root/usr/lib/x86_64-linux-gnu" "$u/root/usr/bin/unshield")
fi

work="$repo/build/khg/discs"; rm -rf "$work"; mkdir -p "$work/iso1" "$work/cab" "$work/patch"
( cd "$work/iso1" && 7z x -y "$disc1" DATA1.CAB 'Patch/*' README.TXT > /dev/null )
"${unshield[@]}" -d "$work/cab" x "$work/iso1/DATA1.CAB" > /dev/null
"${unshield[@]}" -d "$work/patch" x "$work/iso1/Patch/data1.cab" > /dev/null

v10="$repo/build/khg/v1.0-System"; rm -rf "$v10"; mkdir -p "$v10"
c="$work/cab"
cp -p "$c"/Program_DLLs/* "$c"/Program_Executable_Files/* "$c"/Shared_Klingon_Files/* "$c"/Editor_Executable_Files/UnrealEd.exe "$v10/"

mkdir -p "$out"/{System,Maps,Textures,Sounds,Music,Avi}
cp -p "$c"/Program_DLLs/* "$c"/Program_Executable_Files/Klingons.exe "$c"/Program_Executable_Files/HEAT.ico \
      "$c"/Shared_Klingon_Files/* "$c"/Editor_Executable_Files/UnrealEd.exe "$out/System/"
cp -p "$c"/Maps/* "$out/Maps/"; cp -p "$c"/Textures/* "$out/Textures/"; cp -p "$c"/Sounds/* "$out/Sounds/"
for f in "$work"/patch/Program_DLLs/* "$work"/patch/Program_Executable_Files/* "$work"/patch/Info_Files/*; do
  b="$(basename "$f")"
  find "$out/System" -maxdepth 1 -iname "$b" ! -name "$b" -delete        # e.g. Default.ini -> default.ini
  cp -p "$f" "$out/System/"
done
cp -p "$work/iso1/Patch/Readme11.txt" "$work/iso1/README.TXT" "$out/"
( cd "$out/Avi" && 7z e -y "$disc2" 'Avi/*' > /dev/null && 7z e -y "$disc1" INTRO.AVI > /dev/null )
rm -rf "$work"
echo "Klingon Honor Guard v1.1: $out ($(du -sh "$out" | cut -f1)); v1.0 System files: $v10"
