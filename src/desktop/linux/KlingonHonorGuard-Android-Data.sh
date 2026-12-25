#!/usr/bin/env bash
# The data folder for the Klingon Honor Guard Android app, made from your own install with this release (Linux):
#
#   ./KlingonHonorGuard-Android-Data.sh [--game-dir=DIR] [--out=DIR] [--push]
#
# -> Android/KlingonHonorGuard here: copy it to the device as /sdcard/KlingonHonorGuard (or --push: adb, USB debugging on).
# Needs python3 and ffmpeg, as the game's first start does (NumPy, SciPy, Pillow for the materials). Kit/games/khg/tools/android_data.py.
set -uo pipefail
here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
cd "$here" || exit 1
command -v python3 >/dev/null || { echo "This needs Python 3 (python3)." >&2; exit 1; }
command -v ffmpeg >/dev/null || echo "ffmpeg is not installed: the data folder will have no briefing and cutscene videos."
exec python3 -I Kit/games/khg/tools/android_data.py "$@"
