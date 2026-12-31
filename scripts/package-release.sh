#!/usr/bin/env bash
# Klingon Honor Guard's release zips (and Linux AppImages): the port's own files for one platform. They hold no game file and none of
# OldUnreal's files (these may not be redistributed): the first start downloads OldUnreal's 227k_15 patch (packaging/setup,
# oldunreal.manifest pins its SHA-256), unpacks it, lays our files over it, takes OpenGLDrv out and deletes the download; then it asks for
# the player's own Klingon Honor Guard folder (a folder browser) and makes the game's part from it (Kit/games/khg/tools/make_game_data.py).
#
#   scripts/package-release.sh <tag> [platform...]
#     platforms: linux-x64 linux-arm64 linux-x86 windows-x64 (default: all four)
#   -> build/release/KlingonHonorGuard-<tag>-<platform>.zip, and for Linux also .AppImage
#
# What a zip holds (our files; scripts/check-no-oldunreal.sh stops the build if one is an OldUnreal file):
#   Linux: KlingonHonorGuard/{KlingonHonorGuard.sh, "Klingon Honor Guard.desktop", README.txt, app/} (scripts/make-linux-package.sh; app/ is
#     AppRun, the setup library and game/ = the payload below; the AppImage is app/ in one file)
#   Windows: KlingonHonorGuard/{"Klingon Honor Guard.exe" (src/desktop/windows/launcher.c + packaging/setup/ousetup.c: the setup
#     and the start), payload/, Kit/, the .bat for the Android data folder, README.txt, recomplauncher.json}; the setup unpacks 227k beside the .exe
#   the payload (laid over 227k's files):
#     System/KhgVideo.u (the video player's script), XOpenGLDrvEX.int
#     <engine folder>/KhgVideo.so|dll (scripts/build-video.sh), XOpenGLDrv.* (227k's SDK source, no materials in mirrors:
#       scripts/build-xopengl227.sh) and XOpenGLDrvEX.* (per-pixel lighting), SoftDrv.so|dll (the software renderer port for 227,
#       PKG=SoftDrv227 scripts/build-softdrv.sh) with SoftDrv-source.zip (its license: the source with every copy)
#     Linux: UGoldDpad.so (every gamepad in the layout KhgPad knows, its D-pad, hot-plugging; scripts/build-dpad.sh),
#       KlingonHonorGuard.sh (the launcher), KlingonHonorGuard.png (the game's icon, from the install's Khg.exe), the Android data script
#     KHGRelease.txt (tag, commit), licenses
#   Kit/ (Windows: beside the .exe; Linux: in the payload): make_game_data.py and what it runs (repository layout: tools/,
#     tools, the hand edits and added classes of src/scripts/klingons-on-227k; the game's own script text is exported
#     from the player's install, not carried), ou_patch.py (what the setup changes of 227k's files). Windows: Kit\python (python.org's
#     embeddable Python 3.14.4, amd64) and Kit\ffmpeg (scripts/build-ffmpeg-windows.sh: LGPL, with its source tarballs)
# What the setup changes of OldUnreal's files, on the player's PC: OpenGLDrv out (Linux ARM64 keeps it), SystemLocalized's font name
# (UnrealShare.WhiteFont -> Engine.MedFont), Linux x64/ARM64: the 32-bit engine out of System, Windows x64: System keeps the packages only.
# Needs: third_party/oldunreal-227k (only to check that no file of it is in the zips and our modules' glibc against its engine),
# build/sysroot-release-linux-{amd64,arm64} and lld (scripts/fetch-deps.sh), pl_mpeg, the AppImage runtimes, KHG_GAME_DIR (only for the icon
# and for KhgVideo.u's build: build-scripts.sh needs an install).
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
tag="${1:?usage: $0 <tag> [platform...]}"; shift
plats=("$@"); [[ ${#plats[@]} -gt 0 ]] || plats=(linux-x64 linux-arm64 linux-x86 windows-x64)
game="${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}"; pl="$repo/third_party/oldunreal-227k/patch-linux"
rel="$repo/build/release"; mkdir -p "$rel"
commit="$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo unknown)"
modof() { case "$1" in linux-x64) echo linux-amd64 ;; *) echo "$1" ;; esac; }
# the video player: the module per platform, the script package (compiled with the module beside ucc)
command -v clang-cl >/dev/null || export PATH="$repo/build/tools/clang-cl-bin:$PATH"     # (the Windows modules and the launcher)
mods=(); for p in "${plats[@]}"; do mods+=("$(modof "$p")"); done
"$GAME_FOLDER/scripts/build-video.sh" "${mods[@]}" | tail -"${#mods[@]}"
# The software renderer port: 227 for Linux has none, and 227k's SoftDrv.dll for Windows draws no videos
for p in "${plats[@]}"; do
  if [[ $p == windows-* ]]; then PKG=SoftDrv227 PLATFORM="$p" "$repo/scripts/build-softdrv.sh" 2>&1 | grep -v -e 'DllMain' -e '^NOTE:'; continue; fi
  sr="$repo/build/sysroot-release-$(modof "$p")"; [[ -d "$sr/usr/include" ]] || { echo "no sysroot $sr (scripts/fetch-deps.sh)" >&2; exit 2; }
  SYSROOT="$sr" PKG=SoftDrv227 PLATFORM="$(modof "$p")" "$repo/scripts/build-softdrv.sh"
done
# Linux: the gamepad library (Unreal Gold's; src/native/UGoldDpad/UGoldDpad.c)
for p in "${plats[@]}"; do [[ $p == linux-* ]] && { "$repo/scripts/build-dpad.sh" | grep '^UGoldDpad'; break; }; done
# Windows: the embeddable Python (python.org; the sums are python.org's) and ffmpeg (built here, LGPL)
dl="$repo/build/dl/khg-windows"; mkdir -p "$dl"
for p in "${plats[@]}"; do
  case "$p" in windows-x64) pyz="python-3.14.4-embed-amd64.zip cda80a9b1e75c0f1b4f9872ca1b417f0d19bce32facc811aea9180e70fad5fb9"; fa=x64 ;;
               *) continue ;; esac
  read -r f sum <<< "$pyz"
  [[ -f "$dl/$f" ]] || { curl -sSfL -o "$dl/$f.part" "https://www.python.org/ftp/python/3.14.4/$f"; mv "$dl/$f.part" "$dl/$f"; }
  echo "$sum  $dl/$f" | sha256sum -c --quiet - || { echo "checksum mismatch: $dl/$f (delete it and run again)" >&2; exit 1; }
  [[ -f "$repo/build/khg/ffmpeg/windows-$fa/ffmpeg.exe" ]] || "$GAME_FOLDER/scripts/build-ffmpeg-windows.sh" "$fa" | tail -1
done
# windows-x64: NumPy, SciPy and Pillow for the materials step (python.org's cp314 win_amd64 wheels, the ones Unreal Gold's materials
# tools pin)
wheels=(
  "https://files.pythonhosted.org/packages/cp314/n/numpy/numpy-2.3.5-cp314-cp314-win_amd64.whl e6a0bc88393d65807d751a614207b7129a310ca4fe76a74e5c7da5fa5671417e"
  "https://files.pythonhosted.org/packages/cp314/s/scipy/scipy-1.16.3-cp314-cp314-win_amd64.whl e5d42a9472e7579e473879a1990327830493a7047506d58d73fc429b84c1d49d"
  "https://files.pythonhosted.org/packages/cp314/p/pillow/pillow-12.1.1-cp314-cp314-win_amd64.whl 50480dcd74fa63b8e78235957d302d98d98d82ccbfac4c7e12108ba9ecbdba15"
)
for p in "${plats[@]}"; do [[ $p == windows-x64 ]] || continue
  for w in "${wheels[@]}"; do
    read -r url sum <<< "$w"; f="$dl/$(basename "$url")"
    [[ -f "$f" ]] || { curl -sSfL -o "$f.part" "$url"; mv "$f.part" "$f"; }
    echo "$sum  $f" | sha256sum -c --quiet - || { echo "checksum mismatch: $f (delete it and run again)" >&2; exit 1; }
  done
done
[[ -f "$repo/build/khg/System/KhgVideo.u" && "$repo/build/khg/System/KhgVideo.u" -nt "$GAME_FOLDER/src/scripts/klingons-on-227k/KhgVideo/Classes/KhgVideoScreen.uc" ]] \
  || "$GAME_FOLDER/scripts/build-scripts.sh" | tail -3
# 227k's XOpenGLDrv with the materials left out of mirrors (scripts/build-xopengl227.sh), in place of 227k's
for p in "${plats[@]}"; do PLATFORM="$(modof "$p")" "$repo/scripts/build-xopengl227.sh" 2>&1 | grep -E '^built|rror'; done
# and XOpenGLDrvEX beside it: XOpenGL with per-pixel lighting (scripts/build-xopenglex.sh; docs/RENDERERS.md)
for p in "${plats[@]}"; do "$repo/scripts/build-xopenglex.sh" 227 "$(modof "$p")" 2>&1 | grep -E '^built|rror'; done
# the game's icon from the install's launcher
icon="$repo/build/khg/KlingonHonorGuard.png"
if [[ ! -f "$icon" ]]; then
  ic="$repo/tools"; [[ -f "$ic/android_icon.py" ]] || ic="$repo/tools"      # the exe's largest icon, read from its resources
  mkdir -p "$(dirname "$icon")"
  python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import android_icon; android_icon.largest_icon(sys.argv[2])[0].save(sys.argv[3])' \
    "$ic" "$(find "$game/System" -maxdepth 1 -iname khg.exe | head -1)" "$icon"
fi
# the Windows launcher (the setup library of packaging/setup and the start): clang-cl + lld-link + the xwin CRT/SDK, 32-bit, one per engine
winlauncher() {   # windows-x64 <out exe>
  local xw="${XWIN_DIR:-$repo/build/tools/xwin-splat}" gen="$stage/launcher-gen" def="/DKHG_X64" o s
  command -v clang-cl >/dev/null || export PATH="$repo/build/tools/clang-cl-bin:$PATH"
  rm -rf "$gen"; mkdir -p "$gen"; python3 -I "$repo/packaging/setup/gen-manifest-h.py" "$repo/packaging/setup/oldunreal.manifest" "$gen/ou-manifest.h"
  . "$repo/scripts/lib-paths.sh"
  local inc=(/imsvc "$xw/crt/include" /imsvc "$xw/sdk/include/ucrt" /imsvc "$xw/sdk/include/um" /imsvc "$xw/sdk/include/shared")
  for o in launcher ousetup; do
    s="$GAME_FOLDER/src/desktop/windows/launcher.c"; [[ $o == ousetup ]] && s="$repo/packaging/setup/ousetup.c"
    clang-cl --target=i686-pc-windows-msvc /c /TC /O1 /MT /W3 "${strip_paths_cl[@]}" /DWIN32 $def "/DPORT_ID=L\"$tag $commit\"" \
      /I"$repo/packaging/setup" /I"$gen" "${inc[@]}" "/Fo$gen/$o.obj" "$s" 2>&1 | grep -E "error" || true
  done
  "$repo/build/tools/lld/lld-link" /nologo /machine:x86 /subsystem:windows "/out:$2" /libpath:"$xw/crt/lib/x86" /libpath:"$xw/sdk/lib/ucrt/x86" \
    /libpath:"$xw/sdk/lib/um/x86" "$gen/launcher.obj" "$gen/ousetup.obj" user32.lib kernel32.lib gdi32.lib shell32.lib ole32.lib comctl32.lib winhttp.lib bcrypt.lib
  rm -rf "$gen"
}
glibc_max() { readelf -V --wide "$1" | grep -oE 'Name: GLIBC_[0-9.]+' | sed 's/.*_//' | sort -V | tail -1; }
for p in "${plats[@]}"; do
  case "$p" in
    linux-x64) bin=System64; mod=linux-amd64; arch=amd64 ;;
    linux-arm64) bin=SystemARM64; mod=linux-arm64; arch=arm64 ;;
    linux-x86) bin=System; mod=linux-x86; arch=x86 ;;
    windows-x64) bin=System64; mod=windows-x64 ;;
    *) echo "unknown platform $p (linux-x64, linux-arm64, linux-x86, windows-x64)" >&2; exit 2 ;;
  esac
  stage="$repo/build/khg/stage/$p"; top="$stage/KlingonHonorGuard"; rm -rf "${stage:?}"
  pay="$stage/payload"; mkdir -p "$pay/System" "$pay/$bin" "$top"          # our files only
  ext=so; [[ $p == windows-* ]] && ext=dll
  cp -f "$repo/build/khg/KhgVideo/$mod/KhgVideo.$ext" "$pay/$bin/"
  cp -f "$repo/build/softdrv227/$( [[ $p == windows-* ]] && echo "$p" || echo "$mod")/SoftDrv.$ext" "$pay/$bin/SoftDrv.$ext"
  cp -f "$repo/build/khg/System/KhgVideo.u" "$pay/System/"
  cp -f "$repo/build/xopengl227/$mod/XOpenGLDrv.$ext" "$pay/$bin/XOpenGLDrv.$ext"
  cp -f "$repo/build/xopenglex/227/$mod/XOpenGLDrvEX.$ext" "$pay/$bin/"; cp -f "$repo/build/xopenglex/227/$mod/XOpenGLDrvEX.int" "$pay/System/"
  # Windows: the window title is the [General] of Unreal.int (227k's: "Unreal"); ours names the game (Linux and macOS: UGoldDpad)
  [[ $p == windows-* ]] && { mkdir -p "$pay/SystemLocalized/int"
    printf '\xef\xbb\xbf[General]\r\nStart="Klingon Honor Guard (Starting)"\r\nExit="Klingon Honor Guard (Exiting)"\r\nRun="Klingon Honor Guard"\r\nProduct="Klingon Honor Guard"\r\n' > "$pay/SystemLocalized/int/Unreal.int"; }
  if [[ $p == linux-* ]]; then
    cp -f "$repo/build/unreal/UGoldDpad/$mod/UGoldDpad.so" "$pay/$bin/"
    so="$pay/$bin/SoftDrv.so"; need="$(glibc_max "$so")"; limit="$(glibc_max "$pl/$bin/Core.so")"
    if [[ "$(printf '%s\n%s\n' "$need" "$limit" | sort -V | tail -1)" != "$limit" || "$(readelf -d "$so")" == *libstdc++* ]]; then
      echo "SoftDrv.so needs glibc $need (engine: $limit) or libstdc++: build it with the release sysroot" >&2; exit 1
    fi
    [[ "$(readelf -h "$so" | grep Machine)" == "$(readelf -h "$pl/$bin/Core.so" | grep Machine)" ]] || { echo "SoftDrv.so is not for $p" >&2; exit 1; }
  fi
  # the software renderer's license asks for its source with every copy
  rm -rf "$stage/softdrv-source"; "$repo/scripts/softdrv-source.sh" "$stage/softdrv-source/Unreal-SoftDrv" > /dev/null
  ( cd "$stage/softdrv-source" && TZ=UTC find Unreal-SoftDrv -exec touch -h -d "2026-01-01 00:00" {} + && zip -X -q -r "$pay/SoftDrv-source.zip" Unreal-SoftDrv )
  rm -rf "$stage/softdrv-source"
  # the Kit, in the repository's layout so make_game_data.py finds its tools (Windows: beside the .exe; Linux: in the payload)
  kit="$pay/Kit"; [[ $p == windows-* ]] && kit="$top/Kit"
  mkdir -p "$kit/tools" "$kit/games/khg/tools" "$kit/games/khg/src/scripts/klingons-on-227k"
  for t in uepkg.py uepkg_assets.py uepkg_defaults.py defaults_merge.py qualify_objects.py patch_ucc_none.py patch_sdldrv_hat.py material_maps.py bcn.py; do cp "$repo/tools/$t" "$kit/tools/"; done
  mkdir -p "$kit/games/khg/src/materials"; cp "$GAME_FOLDER/src/materials/khg-materials.txt" "$GAME_FOLDER/src/materials/khg-features.json" "$kit/games/khg/src/materials/"
  for t in make_game_data.py art_package.py convert_source.py pri_rewrite.py convert_map.py video_key.py gen_materials.py android_data.py ou_patch.py; do cp "$GAME_FOLDER/tools/$t" "$kit/games/khg/tools/"; done
  cp -r "$GAME_FOLDER/src/scripts/klingons-on-227k/edits.py" "$GAME_FOLDER/src/scripts/klingons-on-227k/Klingons" "$GAME_FOLDER/src/scripts/klingons-on-227k/KhgVideo" \
    "$kit/games/khg/src/scripts/klingons-on-227k/"
  printf 'Klingon Honor Guard for OldUnreal 227k, %s (%s), %s\n' "$tag" "$commit" "$p" > "$pay/KHGRelease.txt"
  if [[ $p == windows-* ]]; then
    # the launcher, the embeddable Python, ffmpeg; text files with CRLF
    cp "$GAME_FOLDER/src/desktop/windows/launch_windows.py" "$kit/games/khg/tools/"
    sed 's/\r*$/\r/' "$GAME_FOLDER/src/desktop/windows/Klingon Honor Guard Android Data.bat" > "$top/Klingon Honor Guard Android Data.bat"
    sed 's/\r*$/\r/' "$GAME_FOLDER/docs/README-Android.txt" > "$top/README-Android.txt"
    mkdir -p "$kit/python"; ( cd "$kit/python" && unzip -q "$dl/python-3.14.4-embed-amd64.zip" )
    cp -a "$repo/build/khg/ffmpeg/windows-x64" "$kit/ffmpeg"
    # the materials' libraries in the embeddable Python
    sp="$kit/python/Lib/site-packages"; mkdir -p "$sp"
    for w in "${wheels[@]}"; do read -r url sum <<< "$w"; ( cd "$sp" && unzip -q -o "$dl/$(basename "$url")" ); done
    printf 'python314.zip\r\n.\r\nLib\\site-packages\r\n' > "$(ls "$kit/python"/python*._pth)"
    arch="(x64; Windows on ARM runs it under its x64 emulation)"
    python3 -I - "$GAME_FOLDER/docs/README-Windows.txt" "$top/README.txt" "$arch" "$bin" <<'PYEOF'
import sys
src, out, arch, b = sys.argv[1:5]
t = open(src, encoding="utf-8").read().replace("@ARCH@", arch).replace("@BIN@", b)
open(out, "w", encoding="utf-8", newline="\r\n").write(t)
PYEOF
    sed 's/$/\r/' "$repo/LICENSE" > "$pay/KlingonHonorGuard-LICENSE.txt"
  else
    cp "$GAME_FOLDER/src/desktop/linux/KlingonHonorGuard.sh" "$GAME_FOLDER/src/desktop/linux/KlingonHonorGuard-Android-Data.sh" "$pay/"
    chmod +x "$pay/KlingonHonorGuard.sh" "$pay/KlingonHonorGuard-Android-Data.sh"
    cp "$icon" "$pay/KlingonHonorGuard.png"; cp "$GAME_FOLDER/docs/README-Android.txt" "$pay/"
    cp "$GAME_FOLDER/docs/README-Linux.txt" "$top/README.txt"; cp "$repo/LICENSE" "$pay/KlingonHonorGuard-LICENSE.txt"
  fi
  cp "$repo/third_party/oldunreal-227k/sdk/LICENSE.md" "$pay/OldUnreal-LICENSE.md"      # the SDK's license: our builds of its source stay under it
  "$repo/scripts/check-no-oldunreal.sh" "$pay" "$top"
  zip="$rel/KlingonHonorGuard-$tag-$p.zip"; rm -f "$zip"
  if [[ $p == linux-* ]]; then
    "$repo/scripts/make-linux-package.sh" --game khg --arch "$arch" --payload "$pay" --top KlingonHonorGuard --start KlingonHonorGuard.sh \
      --desktop "Klingon Honor Guard.desktop" --id "$tag $commit" --out "$zip" --readme "$top/README.txt"
    echo "$zip ($(du -h "$zip" | cut -f1))"
    "$repo/scripts/check-no-build-paths.sh" "$zip"
    "$repo/scripts/make-appimage.sh" "$zip" | tail -1
    # RecompLauncher reads the file from the image's top folder: a release without it would lose its players' setup and cloud saves
    case "$p" in linux-x64) rt=x86_64 ;; linux-arm64) rt=aarch64 ;; linux-x86) rt=i686 ;; esac
    unsquashfs -o "$(stat -c %s "$repo/build/tools/appimage-runtime/runtime-$rt")" -cat "${zip%.zip}.AppImage" recomplauncher.json 2>/dev/null | cmp -s - "$repo/recomplauncher.json" ||
      { echo "the AppImage has no recomplauncher.json, or another one" >&2; exit 1; }
  else
    winlauncher "$p" "$top/Klingon Honor Guard.exe"
    mv "$pay" "$top/payload"
    cp "$repo/recomplauncher.json" "$top/"      # RecompLauncher's Easy Setup, settings and cloud saves
    "$repo/scripts/check-no-build-paths.sh" "$top"
    ( cd "$stage" && zip -X -y -q -r -9 "$zip" KlingonHonorGuard )
    echo "$zip ($(du -h "$zip" | cut -f1))"
  fi
done
