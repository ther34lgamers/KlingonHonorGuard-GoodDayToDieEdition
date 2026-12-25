#!/usr/bin/env bash
# The linux-arm64 release on an x86-64 PC: release-test.sh with the zip's own launcher and Kit, the ARM64 engine and ucc under
# qemu-user (binfmt; QEMU_LD_PREFIX = an ARM64 glibc root, build/sysroot-arm64: the release sysroot is too old for 227k's engine).
# That root has no OpenGL, so the zip's own software renderer is used (--renderer=soft). Everything else is the
# player's first start: the packages built by the ARM64 ucc (tools/patch_ucc_none.py's aarch64 patch), the maps, the videos.
#
#   scripts/arm64-release-test.sh <linux-arm64 zip> [seconds] [name]      seconds timed from the game window (default 240)
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
zip="$(readlink -f "${1:?usage: $0 <linux-arm64 zip> [seconds] [name]}")"; secs="${2:-240}"; name="${3:-arm64}"
sr="${QEMU_SYSROOT:-$repo/build/sysroot-arm64}"
game="${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}"
[[ -f "$sr/lib/aarch64-linux-gnu/libc.so.6" ]] || { echo "no ARM64 glibc root at $sr (QEMU_SYSROOT)" >&2; exit 2; }
[[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]] || { echo "qemu-aarch64 is not registered with binfmt_misc" >&2; exit 2; }
# qemu is several times slower: the default keys wait longer between the menus
export KHG_ARCH=aarch64 QEMU_LD_PREFIX="$sr" RT_ARGS="--renderer=soft"
export KEYS="${KEYS:-20:Escape 30:Return 40:Return 50:Return 65:Down 72:Down 80:Return}" SHOTS="${SHOTS:-120 180 230}"
exec "$GAME_FOLDER/scripts/release-test.sh" "$zip" "$secs" "$name"
