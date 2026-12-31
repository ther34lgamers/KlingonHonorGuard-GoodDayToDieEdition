## Requirements

- Your own **Klingon Honor Guard**, patched to v1.1 (the patch is on the first CD): the folder with System, Maps, Textures, Sounds and the Avi folder of the second CD. No download contains game files. The desktop downloads contain none of OldUnreal's files either: the first start downloads OldUnreal's 227k_15 patch from OldUnreal (an internet connection, once). Only the Android app carries the engine.
- **windows-x64:** 64-bit Windows, also Windows on ARM under its x64 emulation; it brings its own Python and ffmpeg. There is no 32-bit Windows package any more.
- **linux-x64, linux-arm64, linux-x86** (zip or AppImage): Linux on x86-64, ARM64 or 32-bit x86 with Python 3; curl or wget, tar and bzip2 for the first start; ffmpeg for the videos and the music; NumPy, SciPy and Pillow for the materials. The 32-bit release needs 32-bit X11 and OpenGL libraries.
- **Android:** Android 10 or newer on 64-bit ARM, or an Intel or AMD Chromebook; OpenGL ES 3 for the GPU renderers.
- **macOS:** macOS 11 or newer on Apple silicon or Intel, an internet connection for the first start, and your Klingon Honor Guard folder (System, Maps, Textures, Sounds and the Avi folder of the second CD: the game installed from its CDs, copied from a PC).

## New: RecompLauncher

- [RecompLauncher](https://recomplauncher.com) can set the game up on Windows, Linux and macOS: choose your Klingon Honor Guard folder, tick the download of OldUnreal's patch, and it does the rest. It has the renderer, anti-aliasing and V-Sync among its settings.
- Cloud saves in RecompLauncher, on the desktop and on Android. Phone and computer keep separate copies.
- `KlingonHonorGuard-<version>-macos-universal.zip` is the Mac app as the launcher installs it. Without the launcher, take the disk image.
- On Linux the game folder may now be a symbolic link.

## Installation

### Windows

1. Download the Windows zip of this release (windows-x64).
2. Extract the zip anywhere and start `Klingon Honor Guard.exe`.
3. Follow the steps in the window; it needs an internet connection once. Later starts go straight into the game. The zip's `README.txt` has the details.

### Linux

1. Download the zip or the AppImage for your CPU.
2. Extract the zip (or make the AppImage executable) and start it.
3. Follow the steps in the window (or the terminal); it needs an internet connection once. The AppImage without FUSE: `--appimage-extract-and-run`. The zip's `README.txt` has the details.

### macOS

1. Download the disk image (`-macos.dmg`), open it and drag "Klingon Honor Guard" to Applications (or anywhere).
2. The first time, macOS says it cannot check the app for malicious software (it is not signed by a registered Apple developer): open System Settings > Privacy & Security, scroll to the message about "Klingon Honor Guard" and click "Open Anyway".
3. At the first start the app sets the game's engine up, once, in a window that shows each step: it needs an internet connection.
4. Then it asks for your Klingon Honor Guard folder (System, Maps, Textures, Sounds and the Avi folder of the second CD: the game installed from its CDs, copied from a PC), unless that folder is beside the app, named "Klingon Honor Guard". The folder is only read. The first start then makes the game's part from your install in the same window (about a minute on an M1: the scripts rebuilt for 227k, the maps, and the briefing and cutscene videos converted); the app brings its own Python and ffmpeg.

The disk image's `README.txt` has the details; `open -a "Klingon Honor Guard" --args --choose-game-dir` asks for the game folder again.

### Android

1. On the PC, make the data folder with a desktop release (README-Android.txt in the zips) and copy it to the device.
2. Install KlingonHonorGuard-<version>-android-arm64-x86_64.apk
3. Start Klingon Honor Guard; the setup screen asks for the data folder.

## Known issues

- **The Mac app was tested on one Mac,** an M1 with macOS 27, natively (arm64), not on an Intel Mac or under Rosetta, nor on macOS 11 to 26. Its Cancel button and an update from one release to the next were not tried on a Mac. Reports are welcome.
- **The setup in RecompLauncher** was run on Linux x64, on an M1 Mac and, under Wine, for Windows x64; not on an Intel Mac, a real Windows PC or Linux ARM64 or 32-bit x86 hardware.
- The Mac app is signed ad hoc, not notarized: macOS asks once (step 2 above).
- **The first start has not been run on a real Windows PC or on Linux ARM64 / 32-bit x86 hardware:** Windows was run under Wine, the Linux ARM64 and x86 packages are built the same way but were not started. The zenity and kdialog progress dialogs were not looked at (the terminal output was). Reports are welcome.
- **The download is from OldUnreal:** if their release page moves or changes a file, the first start stops at the checksum and says so; the package then needs an update.
- **Intel and AMD Chromebooks have not been tried:** the x86-64 build was checked on Android's x86-64 emulator and on a PC (see Changes), not on a real Chromebook. Reports are welcome.
- Pixel lighting was looked at in a few levels on three Android devices and on Linux x64, and its Windows x64 renderer under Wine, not through the whole game; the Linux ARM64 renderer has not been run on real hardware.
- The RENDERER row shows the new renderers by their library names, AXOPENGLDRV and XOPENGLDRVEX.
- The Windows zips have been tested under Wine only. The new Linux pad code was played with a real pad (8BitDo Ultimate 2 Wireless) on a Mac, which runs the same code, and checked with virtual pads on Linux, not yet with a real pad on Linux; on Windows pads have not been tried. Reports are welcome.
- The 32-bit Linux release needs 32-bit X11 and OpenGL libraries; without libXi the mouse may not turn the view (README.txt).
- Network games: every player needs the server's own build of the game's packages. Use the same release everywhere and copy `System/Klingons.u` and `System/KhgAVI.u` from the server's folder to the other PCs (and its data folder to Android devices).
- With 227's own XOpenGL, RELIEF changes the reach of the bump lights, which are the map's static lights, and applies from the next map for lights that were already set.
- The new relief and reflections of XOpenGL EX were checked in one Klingon Honor Guard level and in Unreal Gold, which has the same renderer, on Linux x64, not yet with the Windows and Linux ARM64 and x86 libraries. Klingon Honor Guard's levels are dark, and there the relief is faint at 100%.
