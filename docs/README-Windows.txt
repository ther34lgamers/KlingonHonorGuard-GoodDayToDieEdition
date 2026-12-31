Klingon Honor Guard for Windows (OldUnreal 227k)
================================================

Star Trek: The Next Generation: Klingon Honor Guard (MicroProse, 1998) on OldUnreal's 227k engine, for Windows @ARCH@. You need your own copy of the game; there's no game file in here.

1. Install the game from its CDs, or copy System, Maps, Textures, Sounds and the second CD's Avi folder. It should be patched to 1.1 (the patch is on the first CD).
2. Extract the zip anywhere, but not into the game's folder: the engine gets set up beside "Klingon Honor Guard.exe".
3. Start "Klingon Honor Guard.exe". The first start needs an internet connection and shows each step in a window:
     - it downloads OldUnreal's 227k_15 patch from github.com/OldUnreal (about 118 MB) and checks it against its checksum (OldUnreal's files can't be redistributed, so none are in here),
     - unpacks it next to the .exe, adds our files, takes OpenGLDrv out (XOpenGLDrv replaces it) and deletes the download,
     - asks for your Klingon Honor Guard folder, the one with System, Maps, Textures, Sounds and Avi, and remembers it,
     - builds the game's part from it, once: the original's scripts rebuilt for 227k, the maps, and the briefing and cutscene videos converted. A minute or two.
   Your game folder is only read. Later starts go straight into the game.

Nothing else to install: the zip brings its own Python (Kit\python) and ffmpeg (Kit\ffmpeg).
Materials (relief and reflections on walls, floors, characters and weapons, made from the original's textures at the first start; Audio/Video > MATERIALS switches them) need nothing else installed.

  "Klingon Honor Guard.exe" --game-dir=D:\Games\KlingonHonorGuard     use that install
  "Klingon Honor Guard.exe" --remake-data                             build the game's part again
  "Klingon Honor Guard.exe" M02                                       start a map directly

Settings are in @BIN@\KHG.ini and KHGUser.ini, saves in Save, the log beside the engine (the first start's is System\KHGData.log).

Music: the original's music was the CD's audio tracks (2 to 8), never part of the install. Rip them from your CD (any format, named by track number: "02 - ....ogg", "Track02.flac", ...) into the install's Music folder, or point KHG_MUSIC_DIR at their folder; the next start picks them up (converted to Ogg unless they're Ogg already). Without them the game plays without music.

RecompLauncher can do all of this too: it asks for the same folder and downloads the same patch. Everything is then in recompdata\game in the launcher's folder for the game.

Android: "Klingon Honor Guard Android Data.bat" builds the Android app's data folder from your install (Android\KlingonHonorGuard; --push copies it to a device over adb). See README-Android.txt.

Audio/Video > MENU SIZE sets how large the menus are: AUTO, or 100% up to the largest the screen allows.
Audio/Video > RENDERER: left and right choose, Enter twice restarts the game with it.
The software renderer (SOFTWARE) is our port of the original Unreal one, used instead of 227's SoftDrv.dll, which shows no videos. It has no materials. SoftDrv-source.zip: its source and license (which asks for the source with every copy).

Videos: Space or Enter skips a clip, Escape the rest of the sequence.

By the real gamers. The port's tools and scripts. OldUnreal: the 227k engine (XOpenGLDrv built from its SDK source, materials left out of mirrors). pl_mpeg (Dominic Szablewski, MIT): the video decoder. Kit\ffmpeg: FFmpeg (LGPL 2.1) with libvorbis and libogg (BSD); its sources and build are in Kit\ffmpeg (BUILD.txt, source). Kit\python: the Python Software Foundation's embeddable Python.
