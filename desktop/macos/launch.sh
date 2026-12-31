#!/bin/bash
# Klingon Honor Guard (OldUnreal 227k) on macOS: the app's start script (Contents/Resources/launch.sh, run by the app's launcher
# stub tools/macos/launcher.c), packaged by scripts/package-macos.sh.
#
# The engine keeps the player's settings, saves and logs in ~/Library/Application Support/KHG (the app's executables are
# patched to that name). The first start makes the game's part there from the player's own Klingon Honor Guard (the folder
# with System/Klingons.u, Maps, Textures, Sounds and Avi: the CD install, copied from a PC): the game's packages rebuilt for
# 227k, the maps, textures and sounds, the videos converted, the settings (Contents/Resources/Kit/games/khg/tools/
# make_game_data.py, with the app's Python and ffmpeg when it carries them, else the Mac's). It is made again when the app or
# the install changed, or with --remake-data. The install is remembered from an earlier start, found beside the app (a folder
# named "Klingon Honor Guard" or KlingonHonorGuard), or asked for. The log of the first start: KHG/System/KHGData.log.
#
#   open "Klingon Honor Guard.app" --args --choose-game-dir      forget the remembered install and ask again
#   open "Klingon Honor Guard.app" --args --remake-data          make the game's part again
#   --prepare --game-dir=<folder>                                only make the game's part, without a window or a question, and stop (the
#                                                                setup step of RecompLauncher: "progress <0-1> <text>" lines)
# Every other argument goes to the engine.
#
# The CD music (Music/Track02.ogg ... in the install, or KHG_MUSIC_DIR) is looked for at every start. Choosing another
# renderer in the game quits it; it is started again with that renderer, as on Linux.
#
# Under RecompLauncher (RECOMPLAUNCHER_DATA) the game's part, settings, saves and logs are in <that folder>/game, as on Linux and
# Windows. The engine only knows ~/Library/Application Support/KHG, so it gets a HOME in <that folder>/home whose Application Support/KHG
# is a link to game (relative: the launcher may move the folder).
contents="$(cd "$(dirname "$0")/.." && pwd)"
app="$(dirname "$contents")"; engine="$contents/MacOS/Unreal"; res="$contents/Resources"
appdir="$(dirname "$(dirname "$contents")")"   # the folder the app is in (the setup app, scripts/macos/ou-setup.sh, names its own: --app-dir)
. "$contents/Resources/progress.sh"             # the first start's window (tools/macos/progress.sh)
data="$HOME/Library/Application Support/KHG"
rl="${RECOMPLAUNCHER_DATA:-}"; prepare=0
if [[ -n "$rl" ]]; then
  data="$rl/game"
  mkdir -p "$data" "$rl/home/Library/Application Support" && ln -sfn ../../../game "$rl/home/Library/Application Support/KHG" ||
    { echo "Cannot write to $rl."; exit 1; }
  export HOME="$rl/home"
fi
ini="$data/System/UnrealOSX.ini"; stamp="$data/System/KHGData.txt"; remember="$data/System/KHGInstall.txt"; log="$data/System/KHGData.log"
TITLE="Klingon Honor Guard"

say() {
  [[ -n "$rl" || $prepare == 1 ]] && { echo "${1:-}"; return 1; }
  [[ -n "${UEM_TEST_INSERT:-}" ]] && { echo "dialog: ${1:-}" >&2; return 1; }   # (tests: no dialogs on the screen)
  osascript - "$1" >/dev/null 2>&1 <<'EOF' || echo "$1" >&2
on run argv
  display dialog (item 1 of argv) buttons {"OK"} default button 1 with title "Klingon Honor Guard" with icon caution
end run
EOF
}
notify() {
  [[ -n "$rl" || $prepare == 1 ]] && return 0
  [[ -n "${UEM_TEST_INSERT:-}" ]] && { echo "notification: $1" >&2; return 0; }
  osascript -e "display notification \"$1\" with title \"$TITLE\"" >/dev/null 2>&1
}
# ask_choose <text>: true when the player wants to choose a folder
ask_choose() {
  [[ -n "$rl" || $prepare == 1 ]] && { echo "${1:-}"; return 1; }
  [[ -n "${UEM_TEST_INSERT:-}" ]] && { echo "dialog: ${1:-}" >&2; return 1; }
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run argv
  display dialog (item 1 of argv) buttons {"Quit", "Choose Folder…"} default button 2 cancel button 1 with title "Klingon Honor Guard"
end run
EOF
}
choose_folder() {
  [[ -n "${UEM_TEST_INSERT:-}" ]] && return 1
  osascript -e 'POSIX path of (choose folder with prompt "Choose your Klingon Honor Guard folder (the one with System, Maps, Textures, Sounds and Avi)")' 2>/dev/null
}
shopt -s nocasematch
# ci <dir> <name>: every entry of <dir> named <name> in any case
ci() {
  local e
  for e in "$1"/*; do [[ -e "$e" && "${e##*/}" == "$2" ]] && printf '%s\n' "$e"; done
}
# valid <dir>: a Klingon Honor Guard install: System with Klingons.u, Maps, Textures, Sounds
valid() {
  local d="${1%/}" sys
  [[ -d "$d" && -n "$(ci "$d" maps)" && -n "$(ci "$d" textures)" && -n "$(ci "$d" sounds)" ]] || return 1
  sys="$(ci "$d" system | head -1)"
  [[ -n "$sys" && -n "$(ci "$sys" klingons.u)" ]]
}

choose=0; remake=0; given=""; args=()
for a in "$@"; do
  case "$a" in
    --choose-game-dir) choose=1 ;;
    --remake-data) remake=1 ;;
    --prepare) prepare=1 ;;
    --fetch-oldunreal) ;;                          # (the setup app's)
    --game-dir=*) given="${a#--game-dir=}" ;;
    --app-dir=*) appdir="${a#--app-dir=}" ;;
    -psn_*) ;;                                     # (old Finder's process serial number)
    *) args+=("$a") ;;
  esac
done
mkdir -p "$data/System" || { say "Cannot create $data."; exit 1; }

# ---- the player's install
gamedir=""
[[ $choose == 0 && -f "$remember" ]] && gamedir="$(head -1 "$remember")"
version="$(head -1 "$res/KHGRelease.txt" 2>/dev/null)"; made="$(cat "$stamp" 2>/dev/null)"
[[ -n "$given" ]] && gamedir="${given%/}"
if [[ $prepare == 1 ]] && ! valid "$gamedir"; then echo "wrong-input game That folder is not an installed $TITLE (it needs System with Klingons.u, Maps, Textures, Sounds and Avi)."; exit 1; fi
# RecompLauncher: what is made already starts without the install (the player may have deleted it); Play never makes it
ready=0; [[ -n "$rl" && $remake == 0 && -f "$data/System/Klingons.u" && -f "$data/System/KhgAVI.u" && -n "$version" && "$made" == "$version /"* ]] && ready=1
if [[ -n "$rl" && $prepare == 0 && $ready == 0 ]]; then say "$TITLE is not set up yet, or was updated: run its setup in RecompLauncher."; exit 1; fi
if [[ -n "$gamedir" ]] && ! valid "$gamedir"; then gamedir=""; fi
if [[ -z "$gamedir" && $choose == 0 && $ready == 0 ]]; then
  for b in "Klingon Honor Guard" KlingonHonorGuard; do
    beside="$appdir/$b"
    valid "$beside" && { gamedir="$beside"; break; }
  done
fi
if [[ -z "$gamedir" && $ready == 0 ]]; then
  ask_choose "This app needs your own Klingon Honor Guard (it has no game files).

Choose the folder it is in: the one with System, Maps, Textures, Sounds and Avi (the game installed from its CD, copied from a PC).

Or put that folder beside this app, named \"Klingon Honor Guard\"." || exit 1
  while :; do
    pick="$(choose_folder)" || exit 1
    pick="${pick%/}"
    valid "$pick" && { gamedir="$pick"; break; }
    ask_choose "That folder has no Klingon Honor Guard (System with Klingons.u, Maps, Textures, Sounds). Choose another?" || exit 1
  done
fi

# ---- the Kit's Python and ffmpeg: the app's own, else the Mac's (-B: no bytecode written into the signed app)
py="$res/python/bin/python3"; [[ -x "$py" ]] || py="$(command -v python3)"
[[ -d "$res/ffmpeg" ]] && export PATH="$res/ffmpeg:$PATH"
kit() { "$py" -I -B "$res/Kit/games/khg/tools/make_game_data.py" --install "$gamedir" --engine "$app" --out "$data" "$@"; }

# ---- the game's part: made again when missing, made by another release, or from another install
want="$version $gamedir"; [[ -z "$gamedir" ]] && want="$made"
if [[ $prepare == 1 ]]; then
  [[ $ready == 1 && "$made" == "$want" ]] && { echo "progress 1 Already built"; exit 0; }
  rm -rf "$data/KhgBuild"; rm -f "$stamp"          # (a run that was canceled must never look finished)
fi
if [[ $remake == 1 || ! -f "$data/System/Klingons.u" || ! -f "$stamp" || "$(cat "$stamp")" != "$want" ]]; then
  [[ -n "$py" ]] || { say "The first start needs Python 3 to make the game's part from your install."; exit 1; }
  command -v ffmpeg >/dev/null || say "There is no ffmpeg: the game runs, but without its briefing and cutscene videos."
  prog 0 "Making the game's part from your install (once, a few minutes)"
  args_kit=(); [[ $remake == 1 ]] && args_kit=(--force-ini)
  kit "${args_kit[@]}" > "$log" 2>&1 3>&- &
  # the Kit's steps (its "== " lines) and their share of the time: packages, maps, textures and sounds, videos, music, materials, settings
  prog_follow "$log" $! "Making the game's part" 20 15 10 35 5 10 5; wait $!; code=$?
  if [[ $prepare == 1 && $code != 0 ]]; then grep -v '^== ' "$log" | tail -5; say "Making the game's part failed. The log: $log"; exit 1; fi
  if [[ ! -f "$data/System/Klingons.u" || ! -f "$data/System/KhgAVI.u" ]]; then
    say "Making the game's part failed. The log: $log"; exit 1
  fi
  echo "$want" > "$stamp"; echo "$gamedir" > "$remember"
  prog 95 "The game's part is ready"
fi
[[ $prepare == 1 ]] && { echo "progress 1 Ready to play"; exit 0; }
# the CD music, at every start (rips added later are found; tracks already there are kept)
[[ -z "$gamedir" ]] || kit --music >> "$log" 2>&1 3>&- || true

# ---- the larger textures: a folder HDTextures beside the game's files (the full packages of scripts/make-full-packages.sh have one,
# with a Klingons.u carrying the larger mesh skins) is linked in and named first in Paths, last in LangPaths, as the Linux and Windows
# launchers do; taken out again when the folder is gone. The settings stay in the encoding they have (227k writes UTF-16 or plain text).
hd=0; hddir=""; [[ -z "$gamedir" ]] || hddir="$(ci "$gamedir" hdtextures | head -1)"
if [[ -n "$hddir" ]] && ls "$hddir"/*.utx >/dev/null 2>&1; then
  hd=1; [[ -d "$data/HDTextures" && ! -L "$data/HDTextures" ]] || ln -sfn "$hddir" "$data/HDTextures"
elif [[ -L "$data/HDTextures" ]]; then rm -f "$data/HDTextures"; fi
if [[ -f "$ini" ]] && tmp="$(mktemp)"; then
  bom=0; [[ "$(head -c 2 "$ini" | od -An -tx1 | tr -d ' \n')" == fffe ]] && bom=1
  { if (( bom )); then iconv -f UTF-16 -t UTF-8 "$ini"; else cat "$ini"; fi; } | awk -v hd=$hd '
    { cr = ""; if (sub(/\r$/, "")) cr = "\r"; t = $0; gsub(/\\/, "/", t); if (index(t, "../HDTextures/")) next }
    { L[++n] = $0; C[n] = cr; lo = tolower($0); if (!first && lo ~ /^paths=/) first = n; if (lo ~ /^langpaths=/) last = n }
    END {
      for (i = 1; i <= n; i++) {
        if (hd && i == first) { print "Paths=../HDTextures/*.u" C[i]; print "Paths=../HDTextures/*.utx" C[i] }
        print L[i] C[i]
        if (hd && i == last) print "LangPaths=../HDTextures/*.<lang>" C[i]
      } }' > "$tmp.u"
  if (( bom )); then { printf '\xff\xfe'; iconv -f UTF-8 -t UTF-16LE "$tmp.u"; } > "$tmp"; else cat "$tmp.u" > "$tmp"; fi
  [[ -s "$tmp" ]] && ! cmp -s "$tmp" "$ini" && cat "$tmp" > "$ini"
  rm -f "$tmp" "$tmp.u"
fi

# a renderer this app does not have (RecompLauncher shows one list for every system): the default instead
if [[ -n "$rl" && -f "$ini" ]] && tr -d '\r' < "$ini" | grep -qE '^(Game|Windowed)?RenderDevice=SoftDrv\.'; then
  sed -E 's/^((Game|Windowed)?RenderDevice)=SoftDrv\.[A-Za-z]*/\1=XOpenGLDrvEX.XOpenGLRenderDevice/' "$ini" > "$ini.new" && mv "$ini.new" "$ini"
fi

# ---- start (again after a renderer change: the game quits for it, as on Linux)
device() { tr -d '\r' < "$ini" 2>/dev/null | sed -n 's/^GameRenderDevice=//p' | head -1; }
dpad="$contents/MacOS/UGoldDpad.dylib"
prog_done
export UGOLD_WINDOW_TITLE="Klingon Honor Guard" DYLD_INSERT_LIBRARIES="$dpad${UEM_TEST_INSERT:+:$UEM_TEST_INSERT}"   # (the D-pad; tests: /bin/bash drops DYLD_ variables)
while :; do
  before="$(device)"
  "$engine" "${args[@]}"
  code=$?
  [[ $code -eq 0 && -n "$before" && "$(device)" != "$before" ]] || exit $code
  opts=(); for a in "${args[@]}"; do [[ "$a" == -* ]] && opts+=("$a"); done; args=("${opts[@]}")
done
