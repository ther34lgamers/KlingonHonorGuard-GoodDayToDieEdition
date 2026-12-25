#!/usr/bin/env bash
# The Android app's data folder, made on a Linux PC from the player's own install (the app carries no game file):
#
#   scripts/android-data.sh [out folder]      default build/khg/android-data/KlingonHonorGuard; KHG_GAME_DIR = the install
#   then copy the folder to the device (adb push <out> /sdcard/KlingonHonorGuard, or a file manager) and pick it in the app.
#
# Contents: System (227k's packages, the game's rebuilt Klingons.u and KhgAVI.u, KhgVideo.u, Klingons.int, KHG.ini and
# KHGUser.ini: the app's ini templates), SystemLocalized (227k's text, its replacement font from Engine), Help, Maps (converted),
# Textures and Sounds (the game's and 227k's), Videos (converted). The packages are built with this PC's 227k (amd64) by
# tools/make_game_data.py; they are the same on every platform.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
game="${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}"; pl="$repo/third_party/oldunreal-227k/patch-linux"
out="${1:-$repo/build/khg/android-data/KlingonHonorGuard}"
[[ -f "$repo/build/khg/System/KhgVideo.u" ]] || { echo "no build/khg/System/KhgVideo.u: scripts/build-scripts.sh first" >&2; exit 2; }
rm -rf "${out:?}"; mkdir -p "$out/System"
for f in "$pl"/System/*.u; do cp -L "$f" "$out/System/"; done
cp -f "$repo/build/khg/System/KhgVideo.u" "$out/System/"
cp -rL "$pl/SystemLocalized" "$pl/Help" "$pl/Textures" "$pl/Sounds" "$out/"
grep -rl 'UnrealShare.WhiteFont' "$out/SystemLocalized" | while read -r f; do sed -i 's/UnrealShare\.WhiteFont/Engine.MedFont/' "$f"; done
cp -a "$pl/System64" "$out/System64"         # this PC's engine, for the build only
python3 -I "$GAME_FOLDER/tools/make_game_data.py" --install "$game" --engine "$out" --engine-bin System64
mv -f "$out/System64/KHG.ini" "$out/System64/KHGUser.ini" "$out/System/"
rm -rf "${out:?}/System64"
echo "data folder: $out ($(du -sh "$out" | cut -f1))"
