Klingon Honor Guard for Android (OldUnreal 227k)
================================================

Star Trek: The Next Generation: Klingon Honor Guard (MicroProse, 1998) on OldUnreal's 227k engine, for 64-bit ARM Android devices (Android 10 or newer). You need your own copy of the game: the app carries the engine, not the game. Its data folder is built on a PC from your install, with the Linux or Windows package of this port.

1. Install the game on the PC from its CDs (or copy System, Maps, Textures, Sounds and the second CD's Avi folder), patched to 1.1 (the patch is on the first CD). For music, rip the CD's audio tracks 2 to 8 into the install's Music folder (any format, named by track number: "02 - ....ogg", "Track02.flac", ...).
2. Build the data folder with the desktop package:
     Linux:   ./KlingonHonorGuard-Android-Data.sh [--game-dir=DIR]
     Windows: "Klingon Honor Guard Android Data.bat" [--game-dir=DIR]
   It takes a minute or two and writes Android/KlingonHonorGuard in the package's folder (about 1.3 GB): the original's packages rebuilt for 227k, the maps, the videos, the music and the materials. The Windows x64 and Linux packages make the materials (on Linux with NumPy, SciPy and Pillow installed).
3. Copy that folder to the device as KlingonHonorGuard in its main storage (/sdcard/KlingonHonorGuard): over a USB cable with the device's file transfer, or with --push in step 2 (adb, USB debugging on; with several devices connected, set ANDROID_SERIAL).
4. Install the APK, open "Klingon Honor Guard", grant "All files access", tap "Save location and check data" (you can type in another location), then Play. "Play (software renderer)" is for devices whose graphics driver struggles with the GPU renderer.

Controls: the on-screen sticks and buttons (FIRE, ALT, USE, JUMP, DUCK, ITEM; MENU and SCORE at the top), keyboard and mouse, or a gamepad (Main menu > GAMEPAD: the pad's layout and button mapping). Start opens the menu.
Menus by touch: tap a row to use it, tap the left or right half of a value to change it, slide off a row to leave it alone; or use the arrows, OK and BACK at the bottom. KEYS opens the device's keyboard (names, addresses, the console). Tapping needs a data folder made with version 0.1.2 or newer; the buttons work with any.
Saved games live in the data folder (KlingonHonorGuard/Save), so they survive reinstalling or updating the app; the app keeps the settings. Audio/Video > MATERIALS switches the normal maps on and off; Audio/Video > MENU SIZE sets how large the menus are (AUTO, or 100% up to the largest the screen allows); Audio/Video > RENDERER switches between the GPU and the software renderer (left and right choose, Enter twice restarts the game).

If the settings leave the game unplayable (gamepad switched off, controls messed up): quit the game, long-press the app's icon, choose Setup, then "Reset controls and settings to defaults". Saved games and server profiles stay.

RecompLauncher on Android can keep the saved games in its cloud saves, wherever the data folder is. No other app can ask for them.

Updating: install the newer APK over the old one. A newer desktop package can build the data folder again; copy it over the old one (Save is kept).

By the real gamers. The port's tools and scripts. OldUnreal: the 227k engine. The app's glibc userland: the GNU C Library (LGPL). pl_mpeg (Dominic Szablewski, MIT): the video decoder.
