#!/usr/bin/env bash
# The video player's native module (src/native/KhgVideo: pl_mpeg) for 227k:
#   build/khg/KhgVideo/<platform>/KhgVideo.so | KhgVideo.dll
#   scripts/build-video.sh [platform...]     linux-amd64 (default), linux-arm64, linux-x86, windows-x86, windows-x64,
#     macos (build/macos/khg/KhgVideo.dylib, universal, for OldUnreal's statically linked 227k app; on a Mac, or from
#     Linux through scripts/macos/remote.sh on MAC_HOST; docs/MACOS.md)
# The script package KhgVideo.u comes from scripts/build-scripts.sh (it needs this module to compile its native functions:
# build this first). Built as NabGpuDrv's 227 driver is: 227's SDK, linked against the engine's Core and Engine, libstdc++
# linked in; Linux against the release sysroots when present (scripts/fetch-deps.sh), Windows with clang-cl and the xwin CRT.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
tp="$repo/third_party/oldunreal-227k"; sdk="$tp/sdk"; plm="$repo/third_party/pl_mpeg"; src="$GAME_FOLDER/src/native/KhgVideo"
[[ -f "$plm/pl_mpeg.h" ]] || { echo "no $plm/pl_mpeg.h (scripts/fetch-deps.sh --khg)" >&2; exit 2; }
echo "3a8cb30c83c2a1147719c30fe0c8b93da2987aa43140077c575b39aaa75fc2c9  $plm/pl_mpeg.h" | sha256sum -c --quiet - || { echo "pl_mpeg.h is not the pinned file" >&2; exit 2; }
. "$repo/scripts/lib-paths.sh"
lld="$repo/build/tools/lld"; [[ -x "$lld/ld.lld" ]] || lld=""
flags=("${strip_paths[@]}" -std=gnu++17 -D__UNIX__=1 -fPIC -O2 -fsigned-char -fno-strict-aliasing -ffp-contract=off -w -DUNICODE=1 -D_UNICODE=1
       -D_REENTRANT=1 -DHAVE_PRAGMA_PACK=1 -DRELEASE -D_RELEASE -DNDEBUG -DGPackage=LocalPackageNameKhgVideo
       -I"$sdk/Core/Inc" -I"$sdk/Engine/Inc" -I"$src" -I"$plm" -I"$repo/src/native/common")
plats=("$@"); [[ ${#plats[@]} -gt 0 ]] || plats=(linux-amd64)
if [[ " ${plats[*]} " == *" macos "* ]]; then
  [[ ${#plats[@]} == 1 ]] || { echo "macos is built on its own" >&2; exit 2; }
  [[ $(uname) == Darwin ]] || exec env MAC_SYNC="third_party/pl_mpeg" "$repo/scripts/macos/remote.sh" scripts/build-video.sh macos
  source "$repo/scripts/macos/module.sh"
  mac_module 227 "$repo/build/macos/khg/KhgVideo.dylib" -std=gnu++17 -ffp-contract=off -DGPackage=LocalPackageNameKhgVideo \
    -I"$src" -I"$plm" -- "$src/KhgVideo.cpp"
  exit 0
fi
for p in "${plats[@]}"; do
  out="$repo/build/khg/KhgVideo/$p"; mkdir -p "$out"
  case "$p" in
    linux-amd64|linux-arm64|linux-x86)
      case "$p" in
        linux-amd64) sys="$tp/patch-linux/System64"; tr=x86_64-linux-gnu; arch=(-msse -msse2 -D__LINUX_X86__=1 -DENGINE_ARCHITECTURE='"amd64"' -DUSES_SSE_INTRINSICS=1) ;;
        linux-arm64) sys="$tp/patch-linux/SystemARM64"; tr=aarch64-linux-gnu; arch=(-D__LINUX_ARM__=1 -DENGINE_ARCHITECTURE='"arm64"' -DUSES_SSE_INTRINSICS=0) ;;
        linux-x86)   sys="$tp/patch-linux/System"; tr=i686-linux-gnu; arch=(-m32 -msse -msse2 -D__LINUX_X86__=1 -DENGINE_ARCHITECTURE='"x86"' -DUSES_SSE_INTRINSICS=1) ;;
      esac
      sr="$repo/build/sysroot-release-${p}"; [[ "$p" == linux-x86 ]] && sr="$repo/build/sysroot-release-linux-x86"
      if [[ -d "$sr/usr/include" ]]; then
        gcc="$(ls -d "$sr"/usr/lib/gcc/$tr/* 2>/dev/null | sort -V | tail -1)"
        cxx=(clang++ --target=$tr --sysroot="$sr" ${gcc:+--gcc-install-dir="$gcc"} -include "$repo/src/native/common/NabGlibcCompat.h" -fuse-ld=lld ${lld:+--ld-path="$lld/ld.lld"})
      elif [[ "$p" == linux-amd64 ]]; then cxx=(g++)
      else echo "KhgVideo: $p skipped (no $sr: scripts/fetch-deps.sh)"; continue; fi
      "${cxx[@]}" "${arch[@]}" "${flags[@]}" -shared -static-libstdc++ -static-libgcc "$src/KhgVideo.cpp" -o "$out/KhgVideo.so" \
        -Wl,--no-undefined "$sys/Core.so" "$sys/Engine.so" -lm -ldl -Wl,-rpath,'$ORIGIN'
      echo "KhgVideo: $out/KhgVideo.so" ;;
    windows-x86|windows-x64)
      if [[ $p == windows-x86 ]]; then xw="$repo/build/tools/xwin-splat"; a=x86; tgt=i686-pc-windows-msvc; m=i386; sys="$tp/patch-windows/System"; warch=/arch:SSE2; eng='"x86"'
      else xw="$repo/build/tools/xwin-splat-x64"; a=x86_64; tgt=x86_64-pc-windows-msvc; m=i386:x86-64; sys="$tp/patch-windows/System64"; warch=; eng='"amd64"'; fi
      [[ -d "$xw/crt/lib/$a" ]] || { echo "KhgVideo: $p skipped (no $xw: scripts/fetch-deps.sh --accept-microsoft-license)"; continue; }
      dlltool="$(command -v llvm-dlltool || ls /usr/lib/llvm-*/bin/llvm-dlltool 2>/dev/null | sort -V | tail -1)"
      [[ -n "$dlltool" && -x "$lld/lld-link" ]] || { echo "KhgVideo: needs llvm-dlltool and build/tools/lld/lld-link" >&2; exit 2; }
      obj="$out/obj"; rm -rf "${obj:?}"; mkdir -p "$obj"
      for lib in Core Engine; do
        python3 -I "$repo/tools/pe_exports_def.py" "$sys/$lib.dll" "$obj/$lib.def" > /dev/null
        "$dlltool" -m $m -d "$obj/$lib.def" -l "$obj/$lib.lib"
      done
      clang-cl --target=$tgt /c /TP /std:c++17 /O2 $warch /GR- /EHsc /MT -w "${strip_paths_cl[@]}" -ffp-contract=off -fms-compatibility-version=19.30 \
        /DWIN32 /D_WINDOWS /D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH /DUNICODE /D_UNICODE /DNDEBUG /DRELEASE /D_RELEASE /DUSES_SSE_INTRINSICS=1 /DENGINE_ARCHITECTURE=$eng \
        /DUTGLR_UNREAL_227_BUILD /D__XNAMATHVECTOR_INL__=1 /DWINDOWS_IGNORE_PACKING_MISMATCH=1 /D_ALLOW_KEYWORD_MACROS \
        /imsvc "$xw/crt/include" /imsvc "$xw/sdk/include/ucrt" /imsvc "$xw/sdk/include/um" /imsvc "$xw/sdk/include/shared" \
        /I"$sdk/Core/Inc" /I"$sdk/Engine/Inc" /I"$src" /I"$plm" /I"$repo/src/native/common" "/Fo$obj/KhgVideo.obj" "$src/KhgVideo.cpp"
      "$lld/lld-link" /dll /nologo /machine:$([[ $p == windows-x86 ]] && echo x86 || echo x64) "/out:$out/KhgVideo.dll" \
        /libpath:"$xw/crt/lib/$a" /libpath:"$xw/sdk/lib/ucrt/$a" /libpath:"$xw/sdk/lib/um/$a" "$obj/KhgVideo.obj" "$obj/Core.lib" "$obj/Engine.lib" kernel32.lib
      rm -f "$out/KhgVideo.lib" "$out/KhgVideo.exp"; echo "KhgVideo: $out/KhgVideo.dll" ;;
    *) echo "unknown platform $p" >&2; exit 2 ;;
  esac
done
