Klingon Honor Guard for Linux (OldUnreal 227k)
==============================================

Star Trek: The Next Generation: Klingon Honor Guard (MicroProse, 1998) on OldUnreal's 227k engine, for Linux on x86-64 (linux-x64), 64-bit ARM (linux-arm64) or 32-bit x86 (linux-x86; that one runs on a 64-bit PC with 32-bit libraries too, but take x64 there). You need your own copy of the game; there's no game file in here.

1. Install the game from its CDs (under Wine is fine), or copy System, Maps, Textures, Sounds and the second CD's Avi folder. It should be patched to 1.1 (the patch is on the first CD).
2. Extract the zip anywhere.
3. Run KlingonHonorGuard.sh (or the AppImage). The first start needs an internet connection and shows each step in a window (or in the terminal, if you started it from one):
     - it asks for your Klingon Honor Guard folder, the one with System, Maps, Textures, Sounds and Avi, and remembers it;
     - downloads OldUnreal's 227k_15 patch from github.com/OldUnreal (about 125 MB) and checks it against its checksum (OldUnreal's files can't be redistributed, so none are in here), unpacks it into ~/.local/share/KlingonHonorGuard/package, adds our files, takes OpenGLDrv out (XOpenGLDrv replaces it; ARM64 keeps both) and deletes the download;
     - builds the game's part from your install, once: the original's scripts rebuilt for 227k, the maps, textures and sounds, and the briefing and cutscene videos converted. Under a minute.
   Your game folder is only read.

Needed: curl (or wget), tar, bzip2, an internet connection (once), python3, and ffmpeg for the videos (without it the game runs and skips them; start again with --remake-data once it's installed). The materials (relief and reflections on walls, floors, characters and weapons, made from the original's textures; Audio/Video > MATERIALS switches them) also need NumPy, SciPy and Pillow (python3-numpy, python3-scipy, python3-pil). Without those the game runs without materials.

  ./KlingonHonorGuard.sh --game-dir=/path/to/KlingonHonorGuard     use that install
  ./KlingonHonorGuard.sh --remake-data                             build the game's part again
  ./KlingonHonorGuard.sh M02                                       start a map directly
  ./KlingonHonorGuard.sh --renderer=soft                           the software renderer (kept; --renderer=gl goes back to XOpenGL; on ARM64 gl is OpenGL, the default, and --renderer=xgl is XOpenGL)
The AppImage takes the same options.

The software renderer is the original Unreal one, ported to 227 for Linux, which has none of its own. It's there for machines without OpenGL 3.3 (which XOpenGL needs), or for the look. It has no materials. SoftDrv-source.zip holds its source and license, which asks for the source with every copy.

Settings: ~/.local/share/KlingonHonorGuard/game/System64/KHG.ini and KHGUser.ini (SystemARM64 on ARM, System on 32-bit x86). Saves in Save, the log beside the engine.

Music: the original's music was the CD's audio tracks (2 to 8), never part of the install. Rip them from your CD (any format, named by track number: "02 - ....ogg", "Track02.flac", ...) into the install's Music folder, or point KHG_MUSIC_DIR at their folder; the next start picks them up (converted to Ogg with ffmpeg unless they're Ogg already). Without them the game plays without music.

Audio/Video > MENU SIZE sets how large the menus are: AUTO, or 100% up to the largest the screen allows.
Audio/Video > RENDERER: XOpenGL (on ARM64 also OpenGL) or software; left and right choose, Enter twice restarts the game with it.

Videos: Space or Enter skips a clip, Escape the rest of the sequence.

The 32-bit package on a 64-bit PC needs the 32-bit X11 and OpenGL libraries. Without libXi the mouse may not turn the view (Debian, Ubuntu: libxi6:i386 libxrandr2:i386 libxcursor1:i386 libgl1:i386); the x64 package uses the usual 64-bit ones.

RecompLauncher can do all of this too: it asks for the same folder and downloads the same patch. Everything is then in recompdata/game in the launcher's folder for the game.

Android: ./KlingonHonorGuard-Android-Data.sh builds the Android app's data folder from your install (Android/KlingonHonorGuard; --push copies it to a device over adb). See README-Android.txt.

By the real gamers. The port's tools and scripts. OldUnreal: the 227k engine (XOpenGLDrv built from its SDK source, materials left out of mirrors). pl_mpeg (Dominic Szablewski, MIT): the video decoder.
