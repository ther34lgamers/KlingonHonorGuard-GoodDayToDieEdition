#!/usr/bin/env bash
# The gamepad on Unreal 227 for Linux (src/native/UGoldDpad/UGoldDpad.c says why: every pad in one layout, its D-pad, hot-plugging):
#   scripts/build-dpad.sh      -> build/unreal/UGoldDpad/<linux-amd64|linux-arm64|linux-x86>/UGoldDpad.so (SDL 3's headers:
#                                              build/tools/sdl3/include, as scripts/build-xopengl227.sh)
# and the restart from the game's menus (src/native/UGoldRestart/UGoldRestart.c says why), also for 32-bit x86:
#                                           -> build/unreal/UGoldRestart/<linux-amd64|linux-arm64|linux-x86>/UGoldRestart.so
#   PLATFORM=macos scripts/build-dpad.sh   -> build/macos/unreal/UGoldDpad.dylib (universal; on the Mac over SSH)
# The launcher (src/desktop/linux/UnrealGold.sh) preloads them when they lie beside the engine. Built against the release sysroots
# (scripts/fetch-deps.sh: Ubuntu 20.04's glibc) when present. The Android app has the same in its shim.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
. "$repo/scripts/lib-paths.sh"
if [[ "${PLATFORM:-}" == macos ]]; then
  # macOS: the gamepad only (227k's app restarts itself with posix_spawn and keeps its arguments' environment, so no UGoldRestart),
  # universal, on a Mac or from Linux through scripts/macos/remote.sh -> build/macos/unreal/UGoldDpad.dylib (docs/MACOS.md)
  [[ $(uname) == Darwin ]] || exec env MAC_SYNC="build/tools/sdl3/include" "$repo/scripts/macos/remote.sh" scripts/build-dpad.sh
  out="$repo/build/macos/unreal"; mkdir -p "$out"
  clang -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 -dynamiclib -O2 "${strip_paths[@]}" -Wall -Werror -I"$repo/build/tools/sdl3/include" "$GAME_FOLDER/src/native/UGoldDpad/UGoldDpad.c" \
    -o "$out/UGoldDpad.dylib" -undefined dynamic_lookup -install_name @rpath/UGoldDpad.dylib
  echo "UGoldDpad: $out/UGoldDpad.dylib ($(lipo -archs "$out/UGoldDpad.dylib"))"; exit 0
fi
lld="$repo/build/tools/lld"; [[ -x "$lld/ld.lld" ]] || lld=""
for p in linux-amd64 linux-arm64 linux-x86; do
  case $p in linux-amd64) t=x86_64-linux-gnu ;; linux-arm64) t=aarch64-linux-gnu ;; linux-x86) t=i686-linux-gnu ;; esac
  sr="$repo/build/sysroot-release-$p"; [[ $p == linux-arm64 ]] && sr="${SYSROOT:-$sr}"
  if [[ -d "$sr/usr/include" ]]; then
    cc=(clang --target=$t --sysroot="$sr" --gcc-install-dir="$(ls -d "$sr"/usr/lib/gcc/$t/* | sort -V | tail -1)" -fuse-ld=lld ${lld:+--ld-path="$lld/ld.lld"})
  elif [[ $p == linux-amd64 ]]; then cc=(gcc)
  else echo "no sysroot $sr (scripts/fetch-deps.sh)" >&2; exit 2; fi
  for m in UGoldDpad UGoldRestart; do
    out="$repo/build/unreal/$m/$p"; mkdir -p "$out"
    "${cc[@]}" -shared -fPIC -O2 "${strip_paths[@]}" -Wall -fvisibility=hidden -I"$repo/build/tools/sdl3/include" "$GAME_FOLDER/src/native/$m/$m.c" -o "$out/$m.so" -ldl
    echo "$m: $out/$m.so"
  done
done
