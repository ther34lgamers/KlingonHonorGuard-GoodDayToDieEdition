# Materials

"Materials" here means relief (normal maps) and reflections, drawn by the renderers on level textures and, where the port supports it, on the skins of characters, weapons and pickups. Every normal map is computed from the original's textures, so it can't ship with a release: you make them on your own computer, for your own use. **Don't commit them and don't share them**; they're derived from other people's art.

## How it works

`tools/gen_materials.py` reads the textures and sorts each one into a kind of material (fabric, metal, stone, plastic, painted, graphic and so on) from its colours and structure; the lists of textures and their kinds are in `src/materials/`. It then writes a normal map per texture, compressed as DXT5 (which both the 227 and 469 renderers read), plus the reflection values, and packs them into script packages the engine loads. `tools/material_maps.py` holds the recipes per kind, `tools/bcn.py` does the compression.

It needs python3 with NumPy, SciPy and Pillow:

```
sudo apt install python3-numpy python3-scipy python3-pil
```

## Making them

The first start of the Windows x64 zip and of the Linux zips and AppImages makes them, along with the rest of the converted game, from your install: with the Python the Windows zip brings, or the system's on Linux (when it has NumPy, SciPy and Pillow; without them the game runs without materials). The Windows x86 zip makes none, as SciPy has no 32-bit Windows build. To remake only the materials:

```
python3 -I tools/make_game_data.py --install "<your Klingon Honor Guard folder>" --engine "<the unpacked zip's folder>" --materials
```

Inside a zip the script is `Kit/games/khg/tools/make_game_data.py`. `tools/gen_materials.py generate --game <install> --out <folder>` is the generator on its own: it writes `NabNrm_<package>/` sources, which `make_game_data.py` compiles with the engine's `ucc` into `System/NabNrm_*.u` and `.int`.

## Installing them

* **Windows and Linux:** nothing to copy; they land in the converted game. `--remake-data` remakes everything, materials included.
* **Android:** `KlingonHonorGuard-Android-Data.sh` (or `Klingon Honor Guard Android Data.bat`) builds the app's data folder, materials included; `--push` copies it to a connected device.

In the game, **Audio/Video > MATERIALS** switches them on and off.
