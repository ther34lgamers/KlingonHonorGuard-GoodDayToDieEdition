#!/usr/bin/env bash
# The Klingon Honor Guard package for macOS: OldUnreal's 227k app (universal: Apple silicon and Intel) with the video player
# (KhgVideo), XOpenGLDrvEX (the default renderer), the D-pad fix and the Kit that makes the game's part from the player's own
# install at the first start, as in the Linux and Windows packages. No game file is in it. Runs on a Mac; from Linux it runs
# there over SSH (scripts/macos/remote.sh, MAC_HOST) and the package comes back (docs/MACOS.md).
#
#   scripts/package-macos.sh <tag> [--no-build]
#   -> build/macos/khg/release/<tag>/KlingonHonorGuard-<tag>-macos.dmg and its .sha256, and KlingonHonorGuard-<tag>-macos-universal.zip:
#      the same app with recomplauncher.json beside it, as RecompLauncher installs a Mac app
#
# The disk image holds README.txt, a link to Applications and "Klingon Honor Guard.app": 227k's app from OldUnreal's disk image
# (third_party/oldunreal-227k/dl, scripts/fetch-deps.sh --macos; SHA-256 of the image and of its executable checked) with:
#   Contents/MacOS/Unreal, UCC         keep the player's files in ~/Library/Application Support/KHG
#                                      (tools/macos/mac_engine_patch.py --folder-only)
#   Contents/MacOS/Launcher            the app's executable (tools/macos/launcher.c): runs Contents/Resources/launch.sh
#   Contents/MacOS/UGoldDpad.dylib     the gamepad's D-pad (scripts/build-dpad.sh), inserted by launch.sh
#   Contents/Resources/System/KhgVideo.u, KhgVideo.dylib   the video player (build-scripts.sh on Linux; build-video.sh macos)
#   Contents/Resources/System/XOpenGLDrvEX.dylib, .int     the renderer (EX=1 scripts/build-xopengl227.sh)
#   Contents/Resources/System/DefaultOSX.ini   GameRenderDevice and WindowedRenderDevice XOpenGLDrvEX; [SDLDrv.SDLClient]
#                                      Brightness 0.4 (as on Linux and Android; the template's 1.0 is the brightest)
#   Contents/Resources/SystemLocalized/<lang>/Engine.<lang>   UnrealShare.WhiteFont named as Engine.MedFont (as the Linux
#                                      and Windows packages: a KHG install has no UnrealShare)
#   Contents/Resources/Kit/            make_game_data.py and what it runs, in the repository's layout (as package-release.sh)
#   Contents/Resources/python/         Python 3.14 for the Kit: python-build-standalone's macOS builds joined into one universal
#                                      tree, without what scripts don't need (scripts/macos/package.sh mac_python)
#   Contents/Resources/ffmpeg/         ffmpeg and ffprobe for the videos and the music (build-ffmpeg-macos.sh: LGPL, with its
#                                      sources and BUILD.txt)
#   Contents/Resources/launch.sh       desktop/macos/launch.sh: finds the install, runs the Kit, starts the engine
#   Contents/Resources/KHGRelease.txt  tag and commit
#   Contents/Info.plist                CFBundleExecutable Launcher, identifier org.realgamers.khg (the Android app's), version <tag>
# signed ad hoc (codesign -s -): players open it once with System Settings > Privacy & Security > Open Anyway (README.txt).
# Not in it: the software renderer, the HD textures, NumPy, SciPy and Pillow (the materials step is skipped, as on Windows).
#
# --no-build takes build/macos/khg/KhgVideo.dylib, build/macos/xopenglex/227/XOpenGLDrvEX.dylib and
# build/macos/unreal/UGoldDpad.dylib as they are. KhgVideo.u (build/khg/System) and XOpenGLDrvEX.int
# (build/xopenglex/227/linux-amd64) are the ones built on Linux. The packager checks: nothing but the files named above is
# added to or changed in OldUnreal's app (the Kit's and the text's files counted); the native files are universal; the app
# verifies, also out of the image.
set -euo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
tag=""; build=1
for a in "$@"; do
  case "$a" in
    --no-build) build=0 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    -*) echo "unknown option $a" >&2; exit 2 ;;
    *) [[ -z "$tag" ]] || { echo "one tag only" >&2; exit 2; }; tag="$a" ;;
  esac
done
[[ -n "$tag" ]] || { echo "usage: $0 <tag> [--no-build]" >&2; exit 2; }
dmg=third_party/oldunreal-227k/dl/OldUnreal-UnrealPatch227k-macOS.dmg
DMG_SHA=58b98cf1b71901e706592d475ad3c92ac087ade2767f12da598c44aa219b9ab4
EXE_SHA=da140af05a8916a9276f593c0850ed3f96dbc145479e8895017425722acb2211
FOLDER=KHG
PY_TAG=20261210; PY_VER=3.14.11
pys=("cpython-$PY_VER+$PY_TAG-aarch64-apple-darwin-install_only_stripped.tar.gz 4c7cca8b18841a8eff308650f91a5655ec32671a09e8a15551f388aefc93f85e"
     "cpython-$PY_VER+$PY_TAG-x86_64-apple-darwin-install_only_stripped.tar.gz d1c2536b981cf825890ee90c5bcaedfd372fd459524c967d6527b9bb4622a9cd")
# the game's icon: the Android app's launcher icon, made from the player's KHGICON1.ICO / Khg.exe (tools/android_payload.py;
# game art: git-ignored, never committed)
ICON=android/app/src/khg-res/mipmap-xxxhdpi/ic_launcher.png
# (build-release.sh makes it only with --android: made here from build/khg/KlingonHonorGuard.png, which the desktop build leaves, when it is missing)
[[ -f "$repo/$ICON" ]] || (cd "$repo" && python3 -I -c 'import sys; sys.path.insert(0, "tools"); import android_payload as a; a.stage_icon()') || true
inputs=(build/khg/System/KhgVideo.u build/xopenglex/227/linux-amd64/XOpenGLDrvEX.int "$ICON" "$dmg")
for p in "${pys[@]}"; do inputs+=("build/dl/python-macos/${p%% *}"); done

if [[ $(uname) != Darwin ]]; then
  # python-build-standalone's builds for the two architectures (GitHub, astral-sh/python-build-standalone), checked
  mkdir -p "$repo/build/dl/python-macos"
  for p in "${pys[@]}"; do
    read -r n sum <<< "$p"; f="$repo/build/dl/python-macos/$n"
    [[ -f "$f" ]] || { curl -sSfL -o "$f.part" "https://github.com/astral-sh/python-build-standalone/releases/download/$PY_TAG/${n//+/%2B}"; mv "$f.part" "$f"; }
    echo "$sum  $f" | sha256sum -c --quiet - || { echo "checksum mismatch: $f (delete it and run again)" >&2; exit 1; }
  done
  for f in "${inputs[@]}"; do
    [[ -f "$repo/$f" ]] || { echo "no $f (scripts/package-release.sh builds KhgVideo.u; tools/android_payload.py the icon; scripts/build-xopenglex.sh 227 linux-amd64; scripts/fetch-deps.sh --macos)" >&2; exit 2; }
  done
  # ffmpeg's sources (build-ffmpeg-macos.sh builds it on the Mac when build/macos/khg/ffmpeg has none)
  for f in ffmpeg-8.0.1.tar.xz libogg-1.3.6.tar.xz libvorbis-1.3.7.tar.xz; do
    [[ -f "$repo/build/dl/ffmpeg-windows/$f" || -x "$repo/build/macos/khg/ffmpeg/ffmpeg" ]] || { echo "no build/dl/ffmpeg-windows/$f (scripts/build-ffmpeg-macos.sh fetches it)" >&2; exit 2; }
  done
  commit="$(git -C "$repo" rev-parse --short HEAD)"; [[ -z "$(git -C "$repo" status --porcelain)" ]] || commit+="+changes"
  exec env MAC_SYNC="${inputs[*]} build/tools/sdl3/include build/tools/glm third_party/pl_mpeg build/dl/ffmpeg-windows" MAC_ENV="UEM_COMMIT=$commit" \
    "$repo/scripts/macos/remote.sh" scripts/package-macos.sh "$@"
fi

cd "$repo"; source scripts/macos/package.sh
for f in "${inputs[@]}"; do [[ -f "$f" ]] || { echo "no $f" >&2; exit 2; }; done
if [[ $build == 1 ]]; then
  scripts/build-video.sh macos | grep -E '^built|rror'
  EX=1 PLATFORM=macos scripts/build-xopengl227.sh | grep -E '^built|rror'
  PLATFORM=macos scripts/build-dpad.sh | grep -E '^UGoldDpad|rror'
fi
[[ -x build/macos/khg/ffmpeg/ffmpeg ]] || scripts/build-ffmpeg-macos.sh | tail -2
vid=build/macos/khg/KhgVideo.dylib; xgl=build/macos/xopenglex/227/XOpenGLDrvEX.dylib; dpad=build/macos/unreal/UGoldDpad.dylib
for f in "$vid" "$xgl" "$dpad"; do
  [[ -f "$f" ]] || { echo "no $f" >&2; exit 2; }
  [[ "$(lipo -archs "$f")" == "x86_64 arm64" ]] || { echo "$f: $(lipo -archs "$f"), not x86_64 + arm64" >&2; exit 2; }
done
commit="${UEM_COMMIT:-unknown}"

out="build/macos/khg/release/$tag"; stage="build/macos/khg/stage-$tag"; top="$stage/KlingonHonorGuard"
rm -rf "$stage"; mkdir -p "$out" "$top"
app="$top/Klingon Honor Guard.app"; C="$app/Contents"; S="$C/Resources/System"; K="$C/Resources/Kit"
mac_app_from_dmg "$dmg" "$DMG_SHA" Unreal.app Contents/MacOS/Unreal "$EXE_SHA" "$app"
mac_snapshot "$app" "$stage/stock"

python3 tools/macos/mac_engine_patch.py --folder-only --user-folder "$FOLDER" "$C/MacOS/Unreal"
python3 tools/macos/mac_engine_patch.py --folder-only --user-folder "$FOLDER" "$C/MacOS/UCC"

install -m 755 "$vid" "$xgl" "$S/"; install -m 755 "$dpad" "$C/MacOS/"
install -m 644 build/khg/System/KhgVideo.u build/xopenglex/227/linux-amd64/XOpenGLDrvEX.int "$S/"
python3 -I - "$S/DefaultOSX.ini" <<'PY'
import sys
p = sys.argv[1]; raw = open(p, "rb").read(); assert raw[:2] == b"\xff\xfe", "DefaultOSX.ini is not UTF-16LE"
t = raw.decode("utf-16"); nl = "\r\n" if "\r\n" in t else "\n"; out = []; sec = ""; n = 0
for l in t.split(nl):
    if l.startswith("["): sec = l.strip()
    if sec == "[Engine.Engine]" and l.split("=")[0] in ("GameRenderDevice", "WindowedRenderDevice"):
        l = l.split("=")[0] + "=XOpenGLDrvEX.XOpenGLRenderDevice"; n += 1
    if sec == "[SDLDrv.SDLClient]" and l.startswith("Brightness="):
        l = "Brightness=0.400000"; n += 1
    out.append(l)
if n != 3: sys.exit(f"DefaultOSX.ini: {n} of the 3 lines (2 render devices, SDLClient brightness) found")
open(p, "wb").write(nl.join(out).encode("utf-16"))
PY
# the fonts: UnrealShare.WhiteFont, which a KHG install lacks, as Engine.MedFont (in the files' own encoding)
fonts=()
while IFS= read -r -d '' f; do
  python3 -I - "$f" <<'PY' && fonts+=("./${f#"$app/"}")
import sys
p = sys.argv[1]; raw = open(p, "rb").read()
enc = "utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "latin-1"
t = raw.decode(enc)
if "UnrealShare.WhiteFont" not in t: sys.exit(1)
open(p, "wb").write(t.replace("UnrealShare.WhiteFont", "Engine.MedFont").encode(enc))
PY
done < <(find "$C/Resources/SystemLocalized" -type f -name 'Engine.*' -print0)
[[ ${#fonts[@]} -gt 0 ]] || { echo "no SystemLocalized Engine text names UnrealShare.WhiteFont" >&2; exit 2; }

# the Kit, in the repository's layout so make_game_data.py finds its tools (package-release.sh's list)
KG="$K/games/khg"      # the Kit keeps the layout the Mac launch script runs (Kit/games/khg/tools/make_game_data.py) in both repositories; a variable, as the sync of the release repository strips the folder name from plain paths
mkdir -p "$K/tools" "$KG/tools" "$KG/src/scripts/klingons-on-227k" "$KG/src/materials"
for t in uepkg.py uepkg_assets.py uepkg_defaults.py defaults_merge.py qualify_objects.py patch_ucc_none.py patch_sdldrv_hat.py material_maps.py bcn.py; do cp tools/$t "$K/tools/"; done
cp src/materials/khg-materials.txt src/materials/khg-features.json "$KG/src/materials/"
for t in make_game_data.py art_package.py convert_source.py pri_rewrite.py convert_map.py video_key.py gen_materials.py android_data.py; do cp tools/$t "$KG/tools/"; done
cp -R src/scripts/klingons-on-227k/edits.py src/scripts/klingons-on-227k/Klingons src/scripts/klingons-on-227k/KhgVideo \
  "$KG/src/scripts/klingons-on-227k/"
find "$K" -name '__pycache__' -prune -exec rm -rf {} +

# the Kit's Python (one universal tree from python-build-standalone's two) and ffmpeg (build-ffmpeg-macos.sh, with its sources)
mac_python "build/dl/python-macos/${pys[0]%% *}" "build/dl/python-macos/${pys[1]%% *}" "$C/Resources/python"
cp -R build/macos/khg/ffmpeg "$C/Resources/ffmpeg"

mac_launcher "$app"
install -m 755 desktop/macos/launch.sh "$C/Resources/launch.sh"
printf 'Klingon Honor Guard for macOS %s (commit %s): 227k with KhgVideo, XOpenGLDrvEX, UGoldDpad, the Kit\n' "$tag" "$commit" > "$C/Resources/KHGRelease.txt"
mac_plist "$app" org.realgamers.khg "Klingon Honor Guard" "$tag"
mac_icon "$app" "$ICON"

M=./Contents/MacOS; RS=./Contents/Resources/System
kitfiles="$(cd "$app" && find ./Contents/Resources/Kit ./Contents/Resources/python ./Contents/Resources/ffmpeg \( -type f -o -type l \) | tr '\n' ' ')"
mac_check_changes "$app" "$stage/stock" \
  "$M/Launcher $M/UGoldDpad.dylib $RS/KhgVideo.u $RS/KhgVideo.dylib $RS/XOpenGLDrvEX.dylib $RS/XOpenGLDrvEX.int ./Contents/Resources/KHGRelease.txt ./Contents/Resources/launch.sh ./Contents/Resources/AppIcon.icns $kitfiles" \
  "./Contents/Info.plist $M/Unreal $M/UCC $RS/DefaultOSX.ini ${fonts[*]}"
codesign --force -s - --identifier org.realgamers.khg.ucc "$C/MacOS/UCC"
codesign --force -s - --identifier org.realgamers.khg.engine "$C/MacOS/Unreal"
mac_sign "$app" "$C/MacOS/UGoldDpad.dylib" "$S/KhgVideo.dylib" "$S/XOpenGLDrvEX.dylib"
# (only now: run from inside an app with an invalid signature, macOS kills them and shows an "is damaged" dialog)
[[ "$("$C/Resources/python/bin/python3" -I -B -c 'import sys; print(sys.version.split()[0])')" == "$PY_VER" ]] || { echo "the app's Python does not start" >&2; exit 2; }
"$C/Resources/ffmpeg/ffmpeg" -hide_banner -version | head -1
codesign --verify --deep --strict "$app"

cat > "$top/README.txt" <<EOF
Klingon Honor Guard for macOS ($tag), on OldUnreal's Unreal 227k engine
=========================================================================

Klingon Honor Guard on OldUnreal's 227k app (Apple silicon and Intel Macs, macOS 11 or newer), with the same additions as the
Linux, Windows and Android versions: the briefings and cutscenes (KhgVideo), gamepad support, XOpenGL EX (XOpenGL with
per-pixel lighting) as the renderer. It has no files of the game: you need your own Klingon Honor Guard (the CD), installed on
a PC and copied from there.

Installation
  1. Drag "Klingon Honor Guard.app" to Applications (or anywhere).
  2. The first time, macOS says it cannot check the app for malicious software (it is not signed by a registered Apple
     developer). Open System Settings > Privacy & Security, scroll down to the message about "Klingon Honor Guard" and click
     "Open Anyway". Later starts open normally.
  3. At the first start the app sets up the game's engine, once, in a window that shows each step and the progress: it
     downloads OldUnreal's Unreal patch 227k_15 for macOS from github.com/OldUnreal (about 153 MB) and checks it against its
     checksum (this disk image carries none of OldUnreal's files: they may not be redistributed), installs it with this
     app's files into ~/Library/Application Support/KHG Engine and deletes the download. It needs an internet connection,
     once; a newer version of this app adds its own files again without a new download.
  4. Then the app asks for your Klingon Honor Guard folder: the one with System, Maps, Textures, Sounds and
     Avi. It is not asked when that folder is beside the app, named "Klingon Honor Guard". The folder is only read.
  5. The first start then makes the game's part from that folder, which takes a few minutes: the game's packages rebuilt for
     227k, the maps, textures and sounds, the videos converted (with the Python and ffmpeg inside the app; nothing else
     needs to be installed). A notification says when it is done.

The CD music: rip the CD's music tracks to Ogg Vorbis (Track02.ogg, Track03.ogg, ...) into a folder named Music in your
Klingon Honor Guard folder; the next start finds them.

Where things are
  Settings, saves, logs and the game's part: ~/Library/Application Support/KHG (the log of the first start:
  System/KHGData.log).
  To choose another game folder: open -a "Klingon Honor Guard" --args --choose-game-dir
  To make the game's part again: open -a "Klingon Honor Guard" --args --remake-data

Inside the app: Python $PY_VER (python-build-standalone, PSF license) and FFmpeg 8.0.1 (LGPL 2.1; its sources and how it was
built are in Contents/Resources/ffmpeg).

Built from commit $commit of the port source. OldUnreal's 227: https://www.oldunreal.com
EOF

# OldUnreal's files out: the image carries the setup app, which makes this app at the first start (scripts/macos/package.sh)
mac_ou_wrap "$app" "KHG Engine" "Unreal patch 227k_15"
scripts/check-no-build-paths.sh "$top"
# RecompLauncher's zip, before mac_dmg adds the link to Applications. Checked as the launcher gets it: unpacked without extended
# attributes, the app verifies and its setup makes the engine in RECOMPLAUNCHER_DATA and nowhere else
zip_out="$repo/$out/KlingonHonorGuard-$tag-macos-universal.zip"; rm -f "$zip_out"
cp recomplauncher.json "$top/"; (cd "$top" && zip -qryX "$zip_out" "Klingon Honor Guard.app" README.txt recomplauncher.json); rm "$top/recomplauncher.json"
z="$(mktemp -d)"; mkdir "$z/home"; (cd "$z" && unzip -q "$zip_out")
codesign --verify --deep --strict "$z/Klingon Honor Guard.app"
made="$(env -i HOME="$z/home" PATH=/usr/bin:/bin:/usr/sbin:/sbin RECOMPLAUNCHER_DATA="$z/recompdata" OU_SETUP_ONLY=1 OU_LOCAL_DIR="$repo/$(dirname "$dmg")" \
  /bin/bash "$z/Klingon Honor Guard.app/Contents/Resources/launch.sh" --prepare --fetch-oldunreal | tail -1)"
[[ "$made" == "$z/recompdata/engine/Klingon Honor Guard.app" ]] && codesign --verify --deep --strict "$made" && [[ -z "$(ls -A "$z/home")" ]] ||
  { echo "the setup from the zip failed: $made" >&2; rm -rf "$z"; exit 1; }
rm -rf "$z"
dmg_out="$out/KlingonHonorGuard-$tag-macos.dmg"
mac_dmg "$top" "Klingon Honor Guard" "$dmg_out"
rm -rf "$stage"   # (the image has it all)
(cd "$out" && shasum -a 256 "$(basename "$zip_out")" > "$(basename "$zip_out").sha256")
echo "built $zip_out ($(du -h "$zip_out" | cut -f1))"
echo "built $repo/$dmg_out ($(du -h "$dmg_out" | cut -f1))"
