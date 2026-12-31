#!/usr/bin/env bash
# The fixed native libraries of Klingon Honor Guard's Android app (arm64; forked from scripts/android-libs.sh), all named lib*.so so Android extracts them to the app's executable
# native-library folder:
#   libld_so.so, libc_so_6.so, libm_so_6.so   the sysroot's glibc, patched for Android's seccomp filter (tools/patch_glibc_android.py)
#   libue227exe.so                             the preloaded shim (android/shim/ue227exe.c)
#   libnabgpu.so                               NabGpuDrv's GLES 3 executor, built here with -DNABGPU_RING_DEFAULT=0 into build/khg/gpuexec
#                                              (per-draw vertex uploads: the ring cost Unreal 2-18% on the tablet; docs/RENDERERS.md)
#   scripts/android-libs.sh       -> android/app/src/main/jniLibs/arm64-v8a/   (git-ignored; ANDROID_ABI=x86_64 -> jniLibs/x86_64/)
# Then tools/android_payload.py stages the engine. Needs an arm64 glibc sysroot (SYSROOT; default build/sysroot-arm64,
# scripts/fetch-deps.sh --khg), clang, build/tools/lld and the Android NDK (ANDROID_NDK; default: the newest under ANDROID_HOME's ndk folder). libatomic.so.1 (227's OpenAL needs it; the sysroot lacks it) comes from Ubuntu's
# libatomic1 package, fetched once into build/khg/android-deps and checked against its SHA-256.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"   # shared part (the root in the flat release repo)
abi="${ANDROID_ABI:-arm64-v8a}"; extra=()   # ANDROID_ABI=x86_64: ChromeOS on Intel/AMD, the x86_64 emulator (jniLibs/x86_64)
case "$abi" in
  arm64-v8a) t=aarch64-linux-gnu; sr="${SYSROOT:-$repo/build/sysroot-arm64}"
             ld="$sr/lib/ld-linux-aarch64.so.1" ;;
  x86_64)    t=x86_64-linux-gnu; sr="${SYSROOT:-$repo/build/sysroot-x86_64}"; ld="$sr/usr/lib64/ld-linux-x86-64.so.2"
             # Android's x86_64 filter blocks the old x86-64 calls glibc makes: the shim answers them (tools/shims/android_sigsys.c)
             extra=("$repo/tools/shims/android_sigsys.c"); [[ -f "${extra[0]}" ]] || extra=("$GAME_FOLDER/tools/shims/android_sigsys.c") ;;
  *) echo "unknown ANDROID_ABI $abi (arm64-v8a | x86_64)" >&2; exit 2 ;;
esac
[[ -f "$sr/lib/$t/libc.so.6" ]] || { echo "no $abi sysroot at $sr (scripts/fetch-deps.sh --khg; x86_64: --android-x86_64 too; or set SYSROOT)" >&2; exit 2; }
lld="$repo/build/tools/lld"; out="$GAME_FOLDER/android/app/src/main/jniLibs/$abi"
gcc="$(ls -d "$sr"/usr/lib/gcc/$t/* | sort -V | tail -1)"
mkdir -p "$out"; rm -f "$out"/*.so
. "$repo/scripts/lib-paths.sh"
cc=(clang --target=$t --sysroot="$sr" --gcc-install-dir="$gcc" -fuse-ld=lld ${lld:+--ld-path="$lld/ld.lld"})
"${cc[@]}" "${strip_paths[@]}" -shared -fPIC -O2 -Wall -Wno-misleading-indentation "$GAME_FOLDER/android/shim/ue227exe.c" "${extra[@]}" -o "$out/libue227exe.so" -ldl -lm
lib="$sr/lib/$t"
python3 -I "$repo/tools/patch_glibc_android.py" "$ld" "$out/libld_so.so"
python3 -I "$repo/tools/patch_glibc_android.py" "$lib/libc.so.6" "$out/libc_so_6.so"
python3 -I "$repo/tools/patch_glibc_android.py" "$lib/libm.so.6" "$out/libm_so_6.so"
# libatomic.so.1 for the payload (android_payload.py finds it in build/khg/android-deps/lib)
deps="$repo/build/khg/android-deps"
if [[ $abi == arm64-v8a && ! -f "$deps/lib/libatomic.so.1" ]]; then     # 227k's ARM64 engine needs it (its amd64 build does not)
  mkdir -p "$deps/lib"; tmp="$(mktemp -d)"   # the newest libatomic1 of Ubuntu's Android sysroot suite (fetch-deps.sh's), checked against the archive index
  suite="${ANDROID_SYSROOT_SUITE:-resolute}"
  python3 -I "$repo/tools/fetch_deb.py" "${SYSROOT_MIRROR_ARM64:-http://ports.ubuntu.com/ubuntu-ports}" "$suite,$suite-updates,$suite-security" arm64 libatomic1 "$tmp/x"
  cp -L "$tmp"/x/usr/lib/aarch64-linux-gnu/libatomic.so.1 "$deps/lib/"; rm -rf "$tmp"
fi
export NABGPU_ROOT="$repo"
# the executor: always rebuilt from the current sources (it must match NabGpuDrv's stream), Unreal's own build without the vertex ring
. "$repo/scripts/android-env.sh" 2> /dev/null; sdk="$ANDROID_HOME"
ndk="${ANDROID_NDK:-$(ls -d "$sdk"/ndk/* 2>/dev/null | sort -V | tail -1)}"
[[ -d "$ndk" ]] || { echo "no Android NDK (set ANDROID_NDK)" >&2; exit 2; }
ANDROID_ABI="$abi" ANDROID_NDK="$ndk" NABGPU_SRC="$repo/src/native" NABGPU_OUT="$repo/build/khg/gpuexec" EXEC_DEFINES=-DNABGPU_RING_DEFAULT=0 \
  "$repo/packaging/nabgpudrv/build.sh" android
cp -f "$repo/build/khg/gpuexec/android-$abi/libnabgpu.so" "$out/libnabgpu.so"
# AXOpenGLDrv's executor, the same build (docs/RENDERERS.md): the GPU renderer with per-pixel lighting
ANDROID_ABI="$abi" ANDROID_NDK="$ndk" NABGPU_SRC="$repo/src/native" NABGPU_OUT="$repo/build/khg/gpuexec" EXEC_DEFINES=-DNABGPU_RING_DEFAULT=0 VARIANT=ax \
  "$repo/packaging/nabgpudrv/build.sh" android
cp -f "$repo/build/khg/gpuexec/android-$abi/libaxopengl.so" "$out/libaxopengl.so"
chmod 755 "$out"/*.so
file "$out"/*.so | sed "s|$out/||"
