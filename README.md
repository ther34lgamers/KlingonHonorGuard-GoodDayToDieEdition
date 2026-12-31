# Klingon Honor Guard - Release #5 of the EpicFail Collection

Star Trek: The Next Generation: Klingon Honor Guard (MicroProse, 1998) on OldUnreal's 227k engine, for Windows (x64), Linux (x86, x86-64, ARM64), macOS and Android. The first start rebuilds the original's scripts for 227k and converts its maps, textures, sounds and videos, all from your own installed copy. By the real gamers.

You need your own copy of Klingon Honor Guard, installed from its CDs and patched to v1.1 (the patch is on the first CD). Nothing of the original is in this repository or in any download. The desktop downloads hold nothing of OldUnreal's either: they don't allow redistributing their patch, so the first start downloads it straight from OldUnreal's GitHub page, checks it against a pinned SHA-256 and sets it up. That needs an internet connection, once. Only the Android app carries the engine, since the port can't run there any other way at present.

<a href="https://recomplauncher.com"><picture><source media="(prefers-color-scheme: dark)" srcset="https://recomplauncher.com/assets/press/launcher/badge-light.svg"><img alt="Get it on RecompLauncher" src="https://recomplauncher.com/assets/press/launcher/badge-dark.svg" height="48"></picture></a>

## Downloads

On the Releases page; `RELEASE_NOTES.md` has the notes of the latest release.

* **Windows:** `KlingonHonorGuard-<version>-windows-x64.zip` (64-bit Windows)
* **Linux:** `KlingonHonorGuard-<version>-linux-x64.zip`, `-linux-arm64.zip` or `-linux-x86.zip`, or the same as `.AppImage`
* **macOS:** `KlingonHonorGuard-<version>-macos.dmg` (Apple silicon and Intel); `-macos-universal.zip` is the same app for RecompLauncher
* **Android:** `KlingonHonorGuard-<version>-android-arm64-x86_64.apk` (64-bit ARM, and Intel or AMD Chromebooks)

## What it adds

* Runs on current systems: 227k on Windows, Linux (ARM64 included), macOS and Android, with a software renderer for machines without OpenGL 3.3.
* The briefing and cutscene videos play again (converted from the second CD), and the CD music plays from your own rips.
* Gamepad support (KhgPad: sensitivity, dead zones, aim assist, menus you can drive with a pad) and touch controls with touch-friendly menus on Android.
* Quick save and load, network games that work, and an Audio/Video menu with the renderer and menu size.
* Materials: relief and reflections on walls, floors, characters and weapons, made from the original's textures on your computer (`MATERIALS.md`).

## Installing

### Windows

Extract the zip anywhere and run `Klingon Honor Guard.exe`. The first start downloads OldUnreal's 227k_15 patch (about 118 MB) and sets it up beside the program, asks for your Klingon Honor Guard folder (the one with `System`, `Maps`, `Textures`, `Sounds` and `Avi`; only read), and then builds the game's data from it: the scripts rebuilt for 227k, the maps, and the videos converted. That takes a minute or two; the zip brings its own Python and ffmpeg. `--remake-data` builds it again, `--game-dir=<folder>` names the folder.

### Linux

Needs a few things from your distribution (Debian and Ubuntu names):

```
sudo apt install curl bzip2 python3 ffmpeg python3-numpy python3-scipy python3-pil
```

Extract the zip and run `KlingonHonorGuard.sh`, or make the AppImage executable and run that. The first start asks for your Klingon Honor Guard folder (only read, and remembered), downloads OldUnreal's 227k_15 patch (about 125 MB), sets it up and builds the game's data (ffmpeg is needed for the videos, NumPy, SciPy and Pillow for the materials). `--remake-data` builds it again, `--renderer=soft|gl|xgl` picks a renderer; `--game-dir=DIR`, `--choose-game-dir` and `--where` work as on the other ports.

### macOS

macOS 11 or newer, Apple silicon or Intel. Open the disk image and drag "Klingon Honor Guard" to Applications (or anywhere). The app isn't notarized, so the first time macOS refuses to open it: System Settings > Privacy & Security, scroll down to "Klingon Honor Guard", **Open Anyway**. That's once.

The first start downloads OldUnreal's 227k_15 patch for macOS (about 153 MB), builds the game's app from it in `~/Library/Application Support/KHG Engine` and signs it there, in a window with a progress bar. It then asks for your KHG folder (not if it sits beside the app, named `Klingon Honor Guard`) and only reads it. Then it builds the game's data, which takes a few minutes (the app brings its own Python and ffmpeg), and a notification says when it's done. `open -a "Klingon Honor Guard" --args --remake-data` builds it again. Settings, saves and logs are in `~/Library/Application Support/KHG`; `open -a "Klingon Honor Guard" --args --choose-game-dir` asks for the folder again.

### Android

Android 10 or newer on 64-bit ARM, or an Intel or AMD Chromebook; OpenGL ES 3 for the GPU renderers. The app needs a data folder made on a PC from your install: run `KlingonHonorGuard-Android-Data.sh` from the Linux zip (or `Klingon Honor Guard Android Data.bat` from the Windows one); `--push` copies the folder to a connected device (by default `/sdcard/KlingonHonorGuard`). Then install the APK, start the app and point it at the folder (**Choose folder...**; it asks for "All files access" so it can read it).

### RecompLauncher

[RecompLauncher](https://recomplauncher.com) can set the game up on Windows, Linux and macOS (`recomplauncher.json` in the packages). It asks for your Klingon Honor Guard folder, which is only read, and for a tick to download OldUnreal's 227k_15 patch under [OldUnreal's license](https://github.com/OldUnreal/Unreal-testing/blob/master/LICENSE.md). The patch is required: only OldUnreal may distribute it, so it comes straight from their GitHub page and is checked against the same pinned SHA-256. The game's data is then built as at a first start; on Linux that needs the packages named above. The game, its settings, saves and logs are in `recompdata/game` inside the launcher's folder for the game, and the saved games can go into the launcher's cloud saves.

RecompLauncher on Android can keep the app's saved games in its cloud saves too, wherever your data folder is; no other app can ask for them. Phone and computer keep separate copies.

### Updating

Extract a newer zip over the old one, drag the newer app over the old one, or install the newer APK over the app. Settings and saves stay.

## Building and docs

* `BUILD.md`: every package from a fresh clone, with one command.
* `MATERIALS.md`: normal maps and reflections from your own textures, and where they go.
* `docs/RENDERERS.md`: the renderers the packages carry.

## Licences

The port's own work is under `LICENSE` (noncommercial, attribution). OldUnreal's patch keeps its own terms; its notices arrive with the download. The renderer and engine sources we build carry their own licenses, which travel with them. No game content belongs in this repository, ever: not the original's files, and not anything made from them.
