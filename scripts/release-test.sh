#!/usr/bin/env bash
# A release zip or AppImage as a player starts it: unpacked into a fresh folder, its own HOME, in a private display; the first
# start makes the game's part from the install, then a new game is started from the menus (the opening briefing plays).
#
#   scripts/release-test.sh <zip or AppImage> [seconds] [name]      KHG_GAME_DIR (default ~/Games/KlingonHonorGuard)
#   -> build/khg/release-test/<name>/ (the folder), build/shots/khg-<name>-<s>.png, .log
# KEYS as client-test.sh (default: the new game sequence, timed from when the game window appears).
# RT_PREP: a command run in the unpacked release before the first start; RT_ARGS: more engine arguments (scripts/arm64-release-test.sh).
set -uo pipefail
GAME_FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo="$GAME_FOLDER"; [[ "$(basename "$(dirname "$GAME_FOLDER")")" == games && -f "$GAME_FOLDER/../../tools/uepkg.py" ]] && repo="$(cd "$GAME_FOLDER/../.." && pwd)"
in="$(readlink -f "${1:?usage: $0 <zip or AppImage> [seconds] [name]}")"; secs="${2:-120}"; name="${3:-release}"
game="${KHG_GAME_DIR:-$HOME/Games/KlingonHonorGuard}"
dir="$repo/build/khg/release-test/$name"; rm -rf "${dir:?}"; mkdir -p "$dir/home"
shot="$repo/build/shots/khg-$name"; rm -f "$shot"-*.png; mkdir -p "$repo/build/shots"
if [[ "$in" == *windows-*.zip ]]; then
  # a Windows zip: under Wine, in a fresh prefix (the test's own HOME), the install and KHG_MUSIC_DIR as Windows paths
  ( cd "$dir" && unzip -q "$in" )
  cat > "$dir/run-win.sh" <<EOF
#!/usr/bin/env bash
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" WINEPREFIX="$dir/home/.wine"
[[ -n "\${KHG_MUSIC_DIR:-}" ]] && export KHG_MUSIC_DIR="Z:\$(echo "\$KHG_MUSIC_DIR" | tr / '\\\\')"
cd "$dir/KlingonHonorGuard" && exec wine cmd /c "Klingon Honor Guard.bat" "--game-dir=Z:$(echo "$game" | tr / '\\')" "\$@"
EOF
  chmod +x "$dir/run-win.sh"; start=("$dir/run-win.sh")
elif [[ "$in" == *.zip ]]; then ( cd "$dir" && unzip -q "$in" ); start=("$dir/KlingonHonorGuard/KlingonHonorGuard.sh" "--game-dir=$game")
else cp "$in" "$dir/"; start=(env KHG_GAME_DIR="$game" "$dir/$(basename "$in")" "--game-dir=$game"); fi
if [[ -n "${RT_PREP:-}" ]]; then ( cd "$dir/KlingonHonorGuard" && bash -c "$RT_PREP" ) || { echo "RT_PREP failed" >&2; exit 1; }; fi
start+=(${RT_ARGS:-})
KEYS="${KEYS:-10:Escape 13:Return 16:Return 20:Return 28:Down 30:Down 32:Return}"; SHOTS="${SHOTS:-38 50}"
inner="$dir/inner.sh"
cat > "$inner" <<'INNER'
unset WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP
export HOME="$DIR/home" XDG_RUNTIME_DIR="$(mktemp -d)" SDL_VIDEODRIVER=x11 SDL_AUDIODRIVER=dummy LIBGL_ALWAYS_SOFTWARE=1 ALSOFT_DRIVERS=null
read -r -a START <<< "$START_CMD"
: > "$SHOT.log"
"${START[@]}" -nosound >> "$SHOT.log" 2>&1 < /dev/null &      # appended: Wine's processes keep writing to it
PID=$!; T0=$(date +%s)
# alive: the launcher, or the engine it started (the Windows launcher returns once the engine runs)
# this test's engines only (its HOME in their environment): never a game the player has open
mine() { local p; for p in $(pgrep -f '(unreal-bin-[a-z0-9]*|Unreal[.]exe) .*-ini=KHG'); do tr '\0' '\n' < /proc/$p/environ 2>/dev/null | grep -qxF "HOME=$DIR/home" && echo $p; done; }
alive() { kill -0 $PID 2>/dev/null || [[ -n "$(mine)" ]]; }
# timed from when the engine's window appears (the first start makes the game's part before that)
for i in $(seq 900); do sleep 1; alive || break; [[ -n "$(mine)" ]] && { sleep 3; break; }; done
echo "game window after $(( $(date +%s) - T0 )) s" >> "$SHOT.log"
for k in $KEYS; do IFS=: read -r at key len <<< "$k"; ( sleep "$at"; xdotool key "$key" ) 2>/dev/null & done
for t in $(seq "$SECS"); do sleep 1; alive || break; [[ " $SHOTS " == *" $t "* ]] && xwd -root -silent > "$SHOT-$t.xwd" 2>/dev/null; done
if alive; then echo "still running after $SECS s" >> "$SHOT.log"; for p in $(mine); do kill -9 $p; done; kill -9 $PID 2>/dev/null; WINEPREFIX="$DIR/home/.wine" wineserver -k 2>/dev/null; else echo "exited early" >> "$SHOT.log"; fi
INNER
DIR="$dir" SHOT="$shot" KEYS="$KEYS" SHOTS="$SHOTS" SECS="$secs" START_CMD="${start[*]}" xvfb-run -a -s '-screen 0 800x600x24' bash "$inner"
for f in "$shot"-*.xwd; do [[ -f "$f" ]] && python3 -I "$repo/tools/xwd_to_png.py" "$f" "${f%.xwd}.png" > /dev/null && rm -f "$f"; done
grep -E '^== |game window|still running|exited|Making|failed' "$shot.log" | head -20
[[ -f "$dir/KlingonHonorGuard/System/KHGData.log" ]] && grep -E 'videos:|music:|done in|packages:' "$dir/KlingonHonorGuard/System/KHGData.log"
ls "$shot"-*.png 2>/dev/null
