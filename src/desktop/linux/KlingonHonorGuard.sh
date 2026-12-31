#!/usr/bin/env bash
# Klingon Honor Guard on OldUnreal 227k (Linux). The first start makes the game's part from your own install (the game's
# packages rebuilt for 227k, the maps, textures, sounds, the videos converted): Kit/games/khg/tools/make_game_data.py.
#
#   ./KlingonHonorGuard.sh [--game-dir=DIR] [--remake-data] [--renderer=soft|gl|xgl|xglex] [engine options, a map...]
#   ./KlingonHonorGuard.sh --prepare          only make the game's part, without a window or a question, and stop (the setup step of
#                                             RecompLauncher, through AppRun: "progress <0-1> <text>" lines)
#
# --renderer=soft: the original software renderer, ported to 227 for Linux (SoftDrv.so; 227 has none of its own there);
# --renderer=xgl: XOpenGL, xglex: XOpenGL EX (XOpenGLDrvEX: XOpenGL with per-pixel lighting), gl: OpenGL where the package has it (ARM64, its default), else XOpenGL. The choice is kept in KHG.ini.
#
# The install is found in this order: --game-dir; KHG_GAME_DIR; the one remembered in System/KHGInstall.txt; this folder's
# parent; else it asks (zenity or kdialog, or a prompt in a terminal). Needs python3; ffmpeg for the videos (without it the
# game runs and skips them). The log of the first start: System/KHGData.log.
# The larger textures in HDTextures/ beside System (docs/HD_TEXTURES.md: scripts/hd-install.sh, or the full
# packages of scripts/make-full-packages.sh) are named in KHG.ini at every start, and taken out again when the folder is gone.
set -uo pipefail
here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
cd "$here" || exit 1
title="Klingon Honor Guard"
prepare=0; for a in "$@"; do [[ "$a" == --prepare ]] && prepare=1; done
say() { if [[ $prepare == 1 || -t 1 ]]; then echo "$*"; elif command -v zenity >/dev/null; then zenity --info --title="$title" --text="$*" 2>/dev/null;
        elif command -v kdialog >/dev/null; then kdialog --title "$title" --msgbox "$*"; else echo "$*"; fi; }
fail() { say "$*"; exit 1; }

# (KHG_ARCH: another processor's engine, for tests under qemu-user or 32-bit libraries on a 64-bit PC)
arch="${KHG_ARCH:-$(uname -m)}"
case "$arch" in
  x86_64|amd64) bin=System64; exe=unreal-bin-amd64 ;;
  aarch64|arm64) bin=SystemARM64; exe=unreal-bin-arm64 ;;
  i?86|x86) bin=System; exe=unreal-bin-x86 ;;
  *) fail "This release runs on x86 (32 or 64-bit) and 64-bit ARM Linux; this machine is $arch." ;;
esac
[[ -x "$bin/$exe" ]] || { [[ $bin == System64 && -x System/unreal-bin-x86 ]] && { bin=System; exe=unreal-bin-x86; }; }   # the x86 zip on a 64-bit PC
[[ -x "$bin/$exe" ]] || fail "No engine for this machine in $here/$bin (this zip is for another processor?)."

gamedir="${KHG_GAME_DIR:-}"; remake=0; renderer=""; args=()
for a in "$@"; do
  case "$a" in
    --game-dir=*) gamedir="${a#--game-dir=}" ;;
    --remake-data) remake=1 ;;
    --prepare) ;;
    --renderer=soft|--renderer=gl|--renderer=xgl|--renderer=xglex) renderer="${a#--renderer=}" ;;
    --renderer*) fail "$a: --renderer=soft (software), gl, xgl or xglex (OpenGL, XOpenGL, XOpenGL with per-pixel lighting)." ;;
    *) args+=("$a") ;;
  esac
done
is_install() { local s; s="$(find "$1/" -maxdepth 1 -iname system -type d 2>/dev/null | head -1)"; [[ -n "$s" && -n "$(find "$s/" -maxdepth 1 -iname klingons.u | head -1)" ]]; }
[[ -z "$gamedir" && -f System/KHGInstall.txt ]] && gamedir="$(head -1 System/KHGInstall.txt)"
[[ -z "$gamedir" ]] && is_install "$here/.." && gamedir="$(cd "$here/.." && pwd)"
stamp="$(cat KHGRelease.txt 2>/dev/null)"; made="$(cat System/KHGData.txt 2>/dev/null)"
# RecompLauncher: what is made already starts without the install (the player may have deleted it)
ready=0; [[ -n "${RECOMPLAUNCHER_DATA:-}" && $remake == 0 && -f System/Klingons.u && -n "$stamp" && "$made" == "$stamp /"* ]] && ready=1
if [[ $prepare == 1 ]] && { [[ -z "$gamedir" ]] || ! is_install "$gamedir"; }; then
  echo "wrong-input game That folder is not an installed $title (it needs System with Klingons.u, Maps, Textures, Sounds and Avi)."; exit 1
fi
if [[ $ready == 0 ]] && { [[ -z "$gamedir" ]] || ! is_install "$gamedir"; }; then
  msg="Choose your Klingon Honor Guard folder (the one with System, Maps, Textures, Sounds and Avi)."
  if [[ -t 0 ]]; then read -r -p "$msg Folder: " gamedir
  elif command -v zenity >/dev/null; then gamedir="$(zenity --file-selection --directory --title="$msg" 2>/dev/null)"
  elif command -v kdialog >/dev/null; then gamedir="$(kdialog --title "$title" --getexistingdirectory "$HOME")"
  fi
fi
if [[ -n "$gamedir" ]] && is_install "$gamedir"; then gamedir="$(cd "$gamedir" && pwd)"; stamp="$stamp $gamedir"
elif [[ $ready == 1 ]]; then gamedir=""; stamp="$made"
else fail "No Klingon Honor Guard install found${gamedir:+ in $gamedir} (it needs System/Klingons.u, Maps, Textures, Sounds)."; fi

# the game's part: made again when missing, made by another release, or from another install
if [[ $remake == 1 || ! -f System/Klingons.u || ! -f System/KHGData.txt || "$(cat System/KHGData.txt)" != "$stamp" ]]; then
  command -v python3 >/dev/null || fail "The first start needs Python 3 (python3) to make the game's part from your install."
  # (Easy Setup would call the game ready without its videos, and have nothing left to do once ffmpeg is there)
  [[ $prepare == 0 ]] || command -v ffmpeg >/dev/null || fail "Setting the game up needs ffmpeg, for its briefing and cutscene videos: install it (for example: sudo apt install ffmpeg) and set the game up again."
  command -v ffmpeg >/dev/null || say "ffmpeg is not installed: the game runs, but without its briefing and cutscene videos. Install ffmpeg and start with --remake-data to add them."
  log="System/KHGData.log"
  run_kit() { python3 -I Kit/games/khg/tools/make_game_data.py --install "$gamedir" --engine "$here" --engine-bin "$bin" 2>&1; }
  if [[ $prepare == 1 ]]; then
    # a run that was canceled leaves the Kit's work folder and must never look finished: that goes first, and so does the stamp
    rm -rf KhgBuild; rm -f System/KHGData.txt; : > "$log"
    # each "== " line of the log is a step; the numbers are where it starts, by the steps' share of the time
    run_kit > "$log" & pid=$!; at=(25 38 41 44 73 77 98); shown=0
    while :; do
      alive=1; kill -0 $pid 2>/dev/null || alive=0
      mapfile -t steps < <(grep '^== ' "$log" 2>/dev/null)
      while [[ $shown -lt ${#steps[@]} ]]; do
        n=$shown; [[ $n -lt ${#at[@]} ]] || n=$((${#at[@]} - 1))
        [[ "${steps[$shown]}" == "== done in "* ]] || echo "progress 0.${at[$n]} ${steps[$shown]#== }"; shown=$((shown + 1))
      done
      [[ $alive == 1 ]] || break
      sleep 1
    done
    wait $pid || { grep -v '^== ' "$log" | tail -5; fail "Making the game's part failed: see $here/$log"; }
  elif [[ ! -t 1 ]] && command -v zenity >/dev/null; then
    ( run_kit | tee "$log" | sed -u -n 's/^== \(.*\)/# \1/p' ) | zenity --progress --pulsate --auto-close --no-cancel --title="$title" \
      --text="Making the game's part from your install (once)..." 2>/dev/null
  else
    echo "Making the game's part from your install (once; the log: $here/$log)"
    run_kit | tee "$log" | grep --line-buffered '^== '
  fi
  [[ -f System/Klingons.u && -f System/KhgAVI.u ]] || fail "Making the game's part failed: see $here/$log"
  echo "$stamp" > System/KHGData.txt; echo "$gamedir" > System/KHGInstall.txt
fi
[[ $prepare == 1 ]] && { echo "progress 1 Ready to play"; exit 0; }
# the CD music, at every start (rips added later are found; tracks already there are kept): KHG_MUSIC_DIR, the install's Music
# folder, or Track02.ogg ... put in Music directly
[[ -z "$gamedir" ]] || python3 -I Kit/games/khg/tools/make_game_data.py --install "$gamedir" --engine "$here" --engine-bin "$bin" --music >> System/KHGData.log 2>&1 || true
# the larger textures: ../HDTextures first in Paths (its packages, Klingons.u with the larger mesh skins among them, replace the game's
# of the same name), last in LangPaths; the lines hd-install.sh writes
if [[ -f "$bin/KHG.ini" ]]; then
  hd=0; compgen -G "HDTextures/*.utx" >/dev/null && hd=1
  tmp="$(mktemp)" && awk -v on=$hd '
    { cr = ""; if (sub(/\r$/, "")) cr = "\r"; L[++n] = $0; C[n] = cr }
    END {
      for (i = 1; i <= n; i++) { t = L[i]; gsub(/\\/, "/", t); if (index(t, "../HDTextures/")) skip[i] = 1 }
      for (i = 1; i <= n; i++) if (!skip[i]) { lo = tolower(L[i]); if (!first && lo ~ /^paths=/) first = i; if (lo ~ /^langpaths=/) last = i }
      for (i = 1; i <= n; i++) {
        if (on && i == first) { print "Paths=../HDTextures/*.u" C[i]; print "Paths=../HDTextures/*.utx" C[i] }
        if (!skip[i]) print L[i] C[i]
        if (on && i == last) print "LangPaths=../HDTextures/*.<lang>" C[i]
      } }' "$bin/KHG.ini" > "$tmp" && ! cmp -s "$tmp" "$bin/KHG.ini" && cat "$tmp" > "$bin/KHG.ini"
  rm -f "$tmp"
fi

cd "$bin" || exit 1
# The renderer (Audio/Video > RENDERER in the game, or --renderer). 227's Linux engine replaces the software renderer with OpenGL at
# every start unless it gets -NoForceSDLDrv; what that switch would otherwise correct in
# the settings (the templates name SDL2Drv; a module this engine lacks) is corrected here, as Unreal Gold's launcher does.
# OpenGLDrv is only in the ARM64 package (an older release's file may lie in the others' folder): there XOpenGLDrv takes its place
gl=XOpenGLDrv.XOpenGLRenderDevice; [[ "$bin" == SystemARM64 && -f OpenGLDrv.so ]] && gl=OpenGLDrv.OpenGLRenderDevice
if [[ -n "$renderer" && -f KHG.ini ]]; then
  if [[ "$renderer" == soft ]]; then
    [[ -f SoftDrv.so ]] || fail "There is no SoftDrv.so in $here/$bin."
    dev=SoftDrv.SoftwareRenderDevice
  elif [[ "$renderer" == xgl ]]; then dev=XOpenGLDrv.XOpenGLRenderDevice
  elif [[ "$renderer" == xglex ]]; then dev=XOpenGLDrvEX.XOpenGLRenderDevice
  else dev=$gl; fi
  tmp="$(mktemp)" && awk -v dev="$dev" '
    /^\[/ { s = tolower($0); sub(/\r$/, "", s) }
    s == "[engine.engine]" && /^(GameRenderDevice|WindowedRenderDevice|RenderDevice)=/ { k = $0; sub(/=.*/, "", k); print k "=" dev; next }
    { print }' KHG.ini > "$tmp" && cat "$tmp" > KHG.ini; rm -f "$tmp"
fi
if [[ -f KHG.ini ]]; then
  mods="$(ls -- *.so 2>/dev/null | sed 's/\.so$//' | tr '\n' ' ')"
  tmp="$(mktemp)" && awk -v mods="$mods" -v gl="$gl" '
    BEGIN { n = split(tolower(mods), m, " "); for (i = 1; i <= n; i++) have[m[i]] = 1 }
    function pkg(line,  v) { v = line; sub(/^[^=]*=/, "", v); sub(/\..*/, "", v); return tolower(v) }
    /^\[/ { s = tolower($0); sub(/\r$/, "", s) }
    s == "[engine.engine]" && /^ViewportManager=/ && $0 !~ /=SDLDrv\.SDLClient/ { print "ViewportManager=SDLDrv.SDLClient"; next }
    s == "[engine.engine]" && /^AudioDevice=/ && !(pkg($0) in have) { print "AudioDevice=ALAudio.ALAudioSubsystem"; next }
    s == "[engine.engine]" && /^(GameRenderDevice|WindowedRenderDevice)=/ && (!(pkg($0) in have) || (pkg($0) == "opengldrv" && gl ~ /^X/)) {
      k = $0; sub(/=.*/, "", k); print k "=" gl; next }
    { print }' KHG.ini > "$tmp" && ! cmp -s "$tmp" KHG.ini && cat "$tmp" > KHG.ini; rm -f "$tmp"
fi
# (-ini=: a first word without "-" would be taken for the map to open)
device() { tr -d '\r' < KHG.ini 2>/dev/null | sed -n 's/^GameRenderDevice=//p' | head -1; }
# the gamepad (src/native/UGoldDpad/UGoldDpad.c): every pad in the layout KhgPad knows, its D-pad, a pad switched on later
pre=""; [[ -f UGoldDpad.so ]] && pre="$PWD/UGoldDpad.so"
while :; do
  before="$(device)"
  LD_PRELOAD="$pre${LD_PRELOAD:+${pre:+:}$LD_PRELOAD}" UGOLD_WINDOW_TITLE="Klingon Honor Guard" "./$exe" "${args[@]}" -NoForceSDLDrv -ini=KHG.ini -userini=KHGUser.ini
  code=$?
  # Audio/Video > RENDERER: the game has quit to be started again with another device (without the map it was started with)
  [[ $code -eq 0 && -n "$before" && "$(device)" != "$before" ]] || exit $code
  opts=(); for a in "${args[@]}"; do [[ "$a" == -* ]] && opts+=("$a"); done; args=("${opts[@]}")
done
