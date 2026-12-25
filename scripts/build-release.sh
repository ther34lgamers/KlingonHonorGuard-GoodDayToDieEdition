#!/usr/bin/env bash
# Build everything a Klingon Honor Guard release holds, from a clean clone, in one command (BUILD.md has the details):
#   scripts/build-release.sh <tag> [--code N] [--desktop] [--android] [--macos] [--game-dir DIR]
#                            [--accept-microsoft-license] [--accept-android-sdk-license] [--no-fetch] [--any-tag]
# -> build/release/KlingonHonorGuard-<tag>-{windows-x86,windows-x64,linux-x86,linux-x64,linux-arm64}.zip, the three Linux AppImages and
#    KlingonHonorGuard-<tag>-android-arm64-x86_64.apk. The zips carry the materials generator (Kit/) and the Windows zips Python with it.
# --game-dir: your Klingon Honor Guard install, patched to v1.1 (default ~/Games/KlingonHonorGuard, or KHG_GAME_DIR): System, Maps,
#   Textures, Sounds, Music, Avi. The build reads it for the game's icon, the video player's script package and, for the app, the list of
#   data files (names and sizes); nothing else of it goes into a release. scripts/extract-discs.sh makes one from the two CDs.
# --code: the Android version code (required with --android). Without --accept-microsoft-license the Windows zips are left out.
# The first run downloads about 3 GB (engine patches, sysroots, the Microsoft C runtime and SDK, ffmpeg's sources, the Android SDK and NDK).
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
cd "$repo"; . scripts/lib-build.sh; build_args "$@"
export KHG_GAME_DIR="${game_dir:-${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}}"
[[ -d "$KHG_GAME_DIR/System" ]] || { echo "no Klingon Honor Guard install at $KHG_GAME_DIR (--game-dir): the folder with System, Maps, Textures, Sounds, Music, Avi" >&2; exit 2; }
APT="clang llvm lld g++ gcc-mingw-w64-i686 gcc-mingw-w64-x86-64 nasm make binutils ffmpeg python3 python3-numpy python3-scipy python3-pil python3-capstone squashfs-tools zip unzip rsync curl xz-utils bzip2 perl git file"
host_check "$APT" clang g++ make nasm perl python3 zip unzip rsync curl xz ar file mksquashfs git ffmpeg i686-w64-mingw32-gcc x86_64-w64-mingw32-gcc
py_check "$APT" numpy scipy PIL
[[ $want_android == 0 ]] || { py_check "$APT" capstone; }

if [[ $do_fetch == 1 ]]; then
  step "fetching the engine patches, sysroots and tools"
  scripts/fetch-deps.sh --khg $ms $( [[ $want_macos == 1 ]] && echo --macos )
  [[ $want_android == 0 ]] || scripts/fetch-deps.sh --khg --android-x86_64
fi
if [[ $want_desktop == 1 ]]; then
  step "desktop zips and AppImages (the materials generator is in their Kit)"
  plats=(windows-x86 windows-x64 linux-x86 linux-x64 linux-arm64)
  [[ -n "$ms" ]] || { echo "no --accept-microsoft-license: the Windows zips are left out" >&2; plats=(linux-x86 linux-x64 linux-arm64); }
  scripts/package-release.sh "$tag" "${plats[@]}"
fi
[[ $want_macos == 0 ]] || macos_image    # (scripts/lib-build.sh: scripts/package-macos.sh on MAC_HOST)
if [[ $want_android == 1 ]]; then
  android_sdk; export ANDROID_NDK
  R64="$repo/build/sysroot-release-linux-arm64"; RAM="$repo/build/sysroot-release-linux-amd64"
  step "Android: render devices, video player and data list (arm64)"
  scripts/build-gpudrv.sh 227 linux-arm64; scripts/build-axopengl.sh 227 linux-arm64
  SYSROOT="$R64" PKG=SoftDrv227 PLATFORM=linux-arm64 scripts/build-softdrv.sh
  scripts/build-video.sh linux-arm64; scripts/android-data.sh
  step "Android: the app's libraries and the payload (arm64)"
  scripts/android-libs.sh; python3 -I tools/android_payload.py
  step "Android: the x86-64 side (Intel and AMD Chromebooks)"
  scripts/build-gpudrv.sh 227 linux-amd64; scripts/build-axopengl.sh 227 linux-amd64
  SYSROOT="$RAM" PKG=SoftDrv227 PLATFORM=linux-amd64 scripts/build-softdrv.sh
  scripts/build-video.sh linux-amd64
  ANDROID_ABI=x86_64 scripts/android-libs.sh; python3 -I tools/android_payload.py --abi x86_64
  step "Android: the signed APK"
  scripts/android-release.sh "$tag" "$code"
fi
step "checksums"
( cd build/release && { ls KlingonHonorGuard-"$tag"-* 2> /dev/null || true; } | xargs -r sha256sum )
echo; echo "done: build/release/"
