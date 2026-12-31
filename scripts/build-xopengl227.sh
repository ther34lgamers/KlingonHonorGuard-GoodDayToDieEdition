#!/usr/bin/env bash
# Build the patched XOpenGLDrv for Unreal 227k (tools/patch_xopengl227.py: no materials in mirrors) from a copy of OldUnreal's own
# sources (third_party/oldunreal-227k/sdk), for Unreal Gold's and Klingon Honor Guard's desktop releases.
#   [PLATFORM=linux-amd64|linux-arm64|linux-x86|windows-x86|windows-x64] scripts/build-xopengl227.sh   -> build/xopengl227/<platform>/XOpenGLDrv.so|.dll
#   PLATFORM=all scripts/build-xopengl227.sh
#   PLAIN=1: OldUnreal's sources unpatched, into build/xopengl227-plain (comparisons)
#   EX=1: the fork, XOpenGLDrvEX (scripts/build-xopenglex.sh; tools/patch_xopenglex.py with src/native/XOpenGLDrvEX) -> build/xopenglex/227/<platform>/XOpenGLDrvEX.so|.dll
# Release sysroots (build/sysroot-release-linux-*: old glibc) and libstdc++ linked in; Windows: clang-cl, lld-link, the MSVC CRT linked in and
# import libraries made from the engine's DLLs (as SoftDrv227's). Headers only: glm (GLM_INC=<folder
# that holds glm/; default the 469 SDK's External) and, for Linux, any SDL 3's (SDL3_INC=<folder that holds SDL3/>; default build/tools/sdl3/include).
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; platform="${PLATFORM:-linux-amd64}"
. "$repo/scripts/lib-paths.sh"
if [[ "$platform" == all ]]; then for p in linux-amd64 linux-arm64 linux-x86 windows-x86 windows-x64; do PLATFORM=$p "${BASH_SOURCE[0]}"; done; exit 0; fi
tp="$repo/third_party/oldunreal-227k"; sdk="$tp/sdk"; lld="$repo/build/tools/lld"; glm="${GLM_INC:-$repo/build/tools/glm}"; [[ -f "$glm/glm/glm.hpp" ]] || glm="$repo/third_party/oldunreal-469e/sdk/External/glm"
v=""; [[ "${PLAIN:-0}" == 1 ]] && v=-plain
grep -q 'define ENGINE_VERSION 227\b' "$sdk/Core/Inc/UnObjVer.h" || { echo "$sdk is not the 227 SDK (scripts/fetch-deps.sh)" >&2; exit 2; }
src="$repo/build/xopengl227-src$v/$platform"; out="$repo/build/xopengl227$v/$platform"; name=XOpenGLDrv; exinc=(); exlink=()
if [[ "${EX:-0}" == 1 ]]; then
  [[ -z "$v" ]] || { echo "EX=1 and PLAIN=1 do not go together" >&2; exit 2; }
  # -Bsymbolic: the fork has XOpenGLDrv's symbol names; with both libraries in one process each must call its own
  name=XOpenGLDrvEX; src="$repo/build/xopenglex/227/src-$platform"; out="$repo/build/xopenglex/227/$platform"; exinc=("$repo/src/native/XOpenGLDrvEX"); exlink=(-Wl,-Bsymbolic)
fi
if [[ "$platform" == macos ]]; then
  [[ "${EX:-0}" == 1 ]] || { echo "on macOS only the fork (EX=1): 227k's app has XOpenGLDrv built in" >&2; exit 2; }
  [[ $(uname) == Darwin ]] || exec env MAC_ENV="EX=1" MAC_SYNC="build/tools/sdl3/include build/tools/glm" "$repo/scripts/macos/remote.sh" scripts/build-xopengl227.sh
  src="$repo/build/macos/xopenglex/227/src"; out="$repo/build/macos/xopenglex/227"
fi
obj="$out/obj"; rm -rf "${src:?}" "${obj:?}"; mkdir -p "$(dirname "$src")" "$out" "$obj"; cp -r "$sdk/XOpenGLDrv" "$src"
[[ -n "$v" ]] || python3 -I "$repo/tools/patch_xopengl227.py" "$src"
[[ "$name" == XOpenGLDrv ]] || python3 -I "$repo/tools/patch_xopenglex.py" 227 "$src"
srcs=(); for f in "$src"/Src/*.cpp; do case "$(basename "$f")" in glad_es.cpp|DebugLog.cpp.bak) ;; *) srcs+=("$f");; esac; done
inc=(Core Engine Render)
case "$platform" in
  linux-*)
    case "$platform" in
      linux-amd64) sysdir="$tp/patch-linux/System64"; sr="${SYSROOT:-$repo/build/sysroot-release-linux-amd64}"; t=x86_64-linux-gnu; g=x86_64-linux-gnu
        arch=(-msse -msse2 -D__LINUX_X86__=1 -DENGINE_ARCHITECTURE='"amd64"' -DUSES_SSE_INTRINSICS=1) ;;
      linux-arm64) sysdir="$tp/patch-linux/SystemARM64"; sr="${SYSROOT:-$repo/build/sysroot-release-linux-arm64}"; t=aarch64-linux-gnu; g=aarch64-linux-gnu
        arch=(-D__LINUX_ARM__=1 -DENGINE_ARCHITECTURE='"arm64"' -DUSES_SSE_INTRINSICS=0) ;;
      linux-x86) sysdir="$tp/patch-linux/System"; sr="${SYSROOT:-$repo/build/sysroot-release-linux-x86}"; t=i686-linux-gnu; g=i686-linux-gnu
        arch=(-msse -msse2 -mfpmath=sse -D__LINUX_X86__=1 -DENGINE_ARCHITECTURE='"x86"' -DUSES_SSE_INTRINSICS=1) ;;
    esac
    gcc="$(ls -d "$sr"/usr/lib/gcc/$g/* | sort -V | tail -1)"; sdl="${SDL3_INC:-$repo/build/tools/sdl3/include}"
    [[ -f "$sdl/SDL3/SDL.h" ]] || { echo "no SDL 3 headers in $sdl (SDL3_INC=<folder that holds SDL3/SDL.h>; any SDL 3 release's include folder)" >&2; exit 2; }
    cxx=(clang++ --target=$t --sysroot="$sr" --gcc-install-dir="$gcc" "${arch[@]}" -include "$repo/src/native/common/NabGlibcCompat.h"
         "${strip_paths[@]}" -std=gnu++17 -D__UNIX__=1 -fPIC -O2 -fsigned-char -fno-strict-aliasing -w -DUNICODE=1 -D_UNICODE=1 -D_REENTRANT=1 -DHAVE_PRAGMA_PACK=1
         -DRELEASE -D_RELEASE -DNDEBUG -DSDL3BUILD=1 -DUTGLR_UNREAL_227_BUILD -DUTGLR_USES_ALPHABLEND=1 -DOLDUNREAL_TEXTURE_COMPRESSION=0 -DGPackage=LocalPackageName$name -I"$src/Inc" -I"$src/Src" -I"$repo/src/native/common" "${exinc[@]/#/-I}" -I"$sdl"
         -I"$glm/glm" -I"$glm")
    for i in "${inc[@]}"; do cxx+=(-I"$sdk/$i/Inc"); done
    pids=(); for f in "${srcs[@]}"; do "${cxx[@]}" -c "$f" -o "$obj/$(basename "$f" .cpp).o" & pids+=($!); done; for p in "${pids[@]}"; do wait "$p"; done
    clang++ --target=$t --sysroot="$sr" --gcc-install-dir="$gcc" -shared -fuse-ld=lld --ld-path="$lld/ld.lld" -static-libstdc++ -static-libgcc "${exlink[@]}" "$obj"/*.o -o "$out/$name.so" \
      -Wl,--no-undefined "$sysdir/Core.so" "$sysdir/Engine.so" "$sysdir/Render.so" -Wl,--unresolved-symbols=ignore-in-shared-libs "$sysdir/libSDL3.so.0" -ldl -lpthread -Wl,-rpath,'$ORIGIN'
    echo "built $out/$name.so" ;;
  windows-x86|windows-x64)
    # -msse2 beside /arch:SSE2: clang 18's /arch:SSE2 (cpu pentium4) leaves SSE2 out of the functions' features and 227's appRound
    # (_mm_cvtsd_si32) fails to compile; LLVM 21 has SSE2 there already (as scripts/build-xopengl.sh)
    if [[ $platform == windows-x86 ]]; then xw="$repo/build/tools/xwin-splat"; a=x86; tgt=i686-pc-windows-msvc; m=i386; sysdir="$tp/patch-windows/System"; warch="/arch:SSE2 -msse2"; eng='"x86"'; mach=x86
      python3 -I "$repo/tools/win32_sdk_headers.py" "$sdk" "$repo/build/sdk227-win32" >/dev/null; hd="$repo/build/sdk227-win32"
    else xw="$repo/build/tools/xwin-splat-x64"; a=x86_64; tgt=x86_64-pc-windows-msvc; m=i386:x86-64; sysdir="$tp/patch-windows/System64"; warch=; eng='"amd64"'; mach=x64; hd="$sdk"; fi
    [[ -d "$xw/crt/lib/$a" ]] || { echo "no $xw (scripts/fetch-deps.sh --accept-microsoft-license)" >&2; exit 2; }
    dlltool="$(command -v llvm-dlltool || ls /usr/lib/llvm-*/bin/llvm-dlltool 2>/dev/null | sort -V | tail -1)"
    for lib in Core Engine Render; do
      python3 -I "$repo/tools/pe_exports_def.py" "$sysdir/$lib.dll" "$obj/$lib.def" > /dev/null; "$dlltool" -m $m -d "$obj/$lib.def" -l "$obj/$lib.lib"
    done
    srcs+=("$repo/tools/winstubs/core_inline_statics227.cpp")
    pids=(); for f in "${srcs[@]}"; do
      clang-cl --target=$tgt /c /TP /std:c++17 /O2 $warch /GR /EHsc /MT -w "${strip_paths_cl[@]}" -fms-compatibility-version=19.30 \
        /DWIN32 /D_WINDOWS /D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH /DUNICODE /D_UNICODE /DNDEBUG /DRELEASE /D_RELEASE /DUSES_SSE_INTRINSICS=1 /DENGINE_ARCHITECTURE=$eng /DNO_APP_MALLOC \
        /DUTGLR_UNREAL_227_BUILD /DUTGLR_USES_ALPHABLEND=1 /DOLDUNREAL_TEXTURE_COMPRESSION=0 /D_CRT_SECURE_NO_WARNINGS=1 /D__XNAMATHVECTOR_INL__=1 /DWINDOWS_IGNORE_PACKING_MISMATCH=1 /D_ALLOW_KEYWORD_MACROS '/DXOPENGLDRV_API=__declspec(dllexport)' \
        /imsvc "$xw/crt/include" /imsvc "$xw/sdk/include/ucrt" /imsvc "$xw/sdk/include/um" /imsvc "$xw/sdk/include/shared" \
        /I"$src/Inc" /I"$src/Src" /I"$repo/src/native/common" "${exinc[@]/#//I}" /I"$hd/Core/Inc" /I"$hd/Engine/Inc" /I"$hd/Render/Inc" /I"$glm/glm" /I"$glm" "/Fo$obj/$(basename "$f" .cpp).obj" "$f" & pids+=($!)
    done; for p in "${pids[@]}"; do wait "$p"; done
    "$lld/lld-link" /dll /nologo /machine:$mach "/out:$out/$name.dll" /libpath:"$xw/crt/lib/$a" /libpath:"$xw/sdk/lib/ucrt/$a" /libpath:"$xw/sdk/lib/um/$a" \
      "$obj"/*.obj "$obj/Core.lib" "$obj/Engine.lib" "$obj/Render.lib" kernel32.lib user32.lib gdi32.lib opengl32.lib winmm.lib d3d11.lib dxgi.lib
    rm -f "$out/$name.lib" "$out/$name.exp"; echo "built $out/$name.dll" ;;
  macos)
    # OldUnreal's static macOS app (scripts/macos/module.sh; docs/MACOS.md): the Linux flags, SDL 3's headers as for Linux
    source "$repo/scripts/macos/module.sh"; sdl="$repo/build/tools/sdl3/include"
    [[ -f "$sdl/SDL3/SDL.h" ]] || { echo "no SDL 3 headers in $sdl (synced from Linux: build/tools/sdl3/include)" >&2; exit 2; }
    flags=(-DSDL3BUILD=1 -DUTGLR_UNREAL_227_BUILD -DUTGLR_USES_ALPHABLEND=1 -DOLDUNREAL_TEXTURE_COMPRESSION=0 -DGPackage=LocalPackageName$name
           -I"$src/Inc" -I"$src/Src" "${exinc[@]/#/-I}" -I"$sdl" -I"$glm/glm" -I"$glm" -I"$sdk/Render/Inc")
    mac_module 227 "$out/$name.dylib" "${flags[@]}" -- "${srcs[@]}" "$repo/src/native/XOpenGLDrvEX/EXMacModule.cpp"
    rm -rf "$obj" ;;
  *) echo "PLATFORM linux-amd64, linux-arm64, linux-x86, windows-x86, windows-x64, macos (EX=1) or all" >&2; exit 2 ;;
esac
