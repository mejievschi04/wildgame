# Third-party assets: the underground

This file covers what the caves (`world/cave/`, `assets/caves/`, `assets/textures/cave/`) use. The full credits for
the rest of the game are in [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md). Every third-party entry has its licence
checked for commercial use; anything not listed here is the project's own work.

## Cave rock and floor textures

All **CC0 1.0** (public domain, commercial use allowed, no attribution required) from Poly Haven, downloaded with
`tools/polyhaven.py texture <id> 2k` into `art_source/textures/` (git-ignored). `tools/blender/cave_arrays.py`
stacks them into three atlases that Godot imports as `Texture2DArray`:
`assets/textures/cave/T_Cave_albedo.jpg` (2k per layer), `T_Cave_normal.jpg` (2k, OpenGL normals),
`T_Cave_arm.jpg` (1k, AO / roughness / metal). Mipmaps and VRAM compression are set in their `.import` files.

| Layer | Use in the cave | Poly Haven asset | Authors | Licence |
|---|---|---|---|---|
| 0 | limestone walls | [marble_cliff_05](https://polyhaven.com/a/marble_cliff_05) | Amal Kumar | CC0 1.0 |
| 1 | calcite, flowstone | [rock_boulder_dry](https://polyhaven.com/a/rock_boulder_dry) | Dimitrios Savva, Rico Cilliers | CC0 1.0 |
| 2 | dark wet rock | [dark_rock_02](https://polyhaven.com/a/dark_rock_02) | Amal Kumar | CC0 1.0 |
| 3 | sedimentary rock | [worn_rock_natural_01](https://polyhaven.com/a/worn_rock_natural_01) | Rob Tuytel, Dimitrios Savva | CC0 1.0 |
| 4 | mud floors | [brown_mud_02](https://polyhaven.com/a/brown_mud_02) | Rob Tuytel | CC0 1.0 |
| 5 | gravel floors | [river_small_rocks](https://polyhaven.com/a/river_small_rocks) | Rob Tuytel, Rico Cilliers | CC0 1.0 |
| 6 | sand, silt | [dense_sand](https://polyhaven.com/a/dense_sand) | Dimitrios Savva | CC0 1.0 |

The mouths reuse the terrain's own material (credited in docs/ASSET_CREDITS.md), so the hillside and the cave's
lip are the same ground.

## The project's own work (no third-party source)

| Asset | Files | Made by |
|---|---|---|
| Cave geometry | `assets/caves/three_fires/*.bin`, `grids.bin`, `water.bin`, `meta.json` | baked by `tools/gen_cave.py` from the authored plan `data/caves/three_fires.json` and its seed |
| Cave paintings | `assets/textures/cave/paintings/T_Painting_*.png` | drawn procedurally by `tools/gen_cave_paintings.py`, original motifs; no photograph or existing rock art traced |
| Formations, bones, tusk, hearth, bedding, rope, old torches | built in code (`world/cave/cave_formations.gd`, `cave_dressing.gd`) | the project |
| Cave sounds (drips, stream, fall, sump, wind, bats) | synthesised at load by `world/cave/cave_audio.gd` with `core/sound_synth.gd` | the project |
| Rock, water and light-shaft shaders | `world/shaders/cave_rock.gdshader`, `cave_water.gdshader`, `light_shaft.gdshader` | the project |

## Animals in the caves

The cave bear is the game's bear (`assets/models/animals/SK_Bear_Textured.glb`, a bought rig per
`world/animal.gd`) at a larger scale. **Its seller and licence are not recorded anywhere in the repository yet**:
fill them in here and in docs/ASSET_CREDITS.md before release.
