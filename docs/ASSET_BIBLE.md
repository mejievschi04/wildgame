# Asset Bible — WILDBOUND: Primal Age (GDD §13)

All current 3D/2D content is **PLACEHOLDER graybox** built from primitives in code
(`world/graybox.gd`, `player/hand_models.gd`, item icons = colour + initials). Every placeholder
is marked in code comments and in item tooltips (`[временная модель]`).
No third-party models are imported. Third-party CC0 audio is listed below; any future import
must list its source + licence here.

## Pipeline
Blender 5.x → **glTF 2.0 (.glb)** (Godot-native; FBX only if a DCC requires it) → `assets/` → import
→ collision → LOD → in-game test with `tests/run_tests.sh` + an AutoShot screenshot.

## Naming
| Prefix | Use | Example |
|---|---|---|
| `SM_` | static mesh | `SM_Tree_Pine_A.glb` |
| `SK_` | skinned mesh | `SK_Hunter_Male_A.glb` |
| `T_` | texture (`_D` albedo, `_N` normal, `_ORM` occlusion/roughness/metal) | `T_Rock_Granite_ORM.png` |
| `M_` / `MI_` | master material / material instance (`.tres`) | `MI_Bark_Pine.tres` |
| `AN_` | animation | `AN_Deer_Flee.res` |

## Scale, origin, orientation
- 1 Blender unit = 1 m (Godot); authoring reference in **centimetres** — apply scale before export.
- +Y up, −Z forward (Godot); in Blender export with "+Y Up".
- Origin at ground contact, centred (trees: trunk base; items: centre of mass; doors: hinge).

## Collision
- Simple primitives preferred (`-col` / `-colonly` suffix convention on glTF import).
- Trees: trunk cylinder only, canopy none. Rocks: convex hull. Structures: boxes per module.
- Layers: 1 world · 2 player · 3 soft interactables (bushes, piles, pickups) · 4 water (ray-only).

## LOD / performance
- LOD0 hero character 35–60k tris (GDD, benchmark-adjusted); props ≤ 3k; trees LOD0 ≤ 8k + impostor at distance.
- Use Godot auto-LOD on import + visibility ranges; MultiMesh for grass/small rocks.

## UV & materials
- UV0 non-overlapping for unique textures; UV1 lightmap only if baked lighting is adopted.
- PBR metal/rough; texel density ~512 px/m props, 1024 px/m hero; dirt/wear via detail masks.

## Rigs & animation
- Humans: one shared humanoid skeleton (Godot `SkeletonProfileHumanoid` retarget compatible).
- Animals: per-species skeleton; required clips: idle, walk, trot/run, graze, alert, flee, attack (predators), hit, death.
- Root motion off by default; locomotion blendspaces driven by speed.

## Replacing a placeholder
1. Export `SM_*.glb`, drop into `assets/models/...`.
2. In the relevant builder (e.g. `ResourceNode._build`) swap the Graybox primitives for `preload("res://assets/...glb").instantiate()`; keep collision shapes.
3. Set `"placeholder": false` for the item in `data/items.json` and bake its icon
   (`tools/ui/item_icons.tscn`, `ONLY=<id>`).

## Audio
Every name in `Sfx.FILES` plays a recording; `core/sound_synth.gd` is only the fallback for a file that went missing.
Sources and licences of the current set: `docs/SUNETE.md`. Rules:
- Format: WAV 16-bit, 44.1 kHz; mono for positional sources and ambience loops.
- Naming: `SFX_<Category>_<Name>_<NN>.wav`; every number found is a variant of that sound (no code change needed).
  Beds are `AMB_<Name>_Loop.wav`, seamless, at -20 dB; music `MUS_*`.
- One-shots start at once (no silence in front) and are mastered per kind (`level()` in `tools/audio/cook.py`).
- Every imported sound lists its source and licence (CC0, public domain, own recordings, or a short cut from the Sonniss GDC royalty-free bundle).

### Kept from the first set
- `assets/audio/music/MUS_*.ogg` — original, synthesised by `tools/blender/gen_music.py`; no samples. Played by `world/music.gd`.
- `assets/audio/animals/wolf_howl_01.wav`–`wolf_howl_04.wav` — U.S. Fish & Wildlife Service, “Wolf howls”, public domain; four phrases cut from the 28 s pack recording. Source: https://commons.wikimedia.org/wiki/File:Wolf_howls.ogg
- `assets/audio/animals/deer_call_01.wav` — U.S. Fish & Wildlife Service, “Elk bellow”, public domain, trimmed. `reindeer_call_01.wav` and `megaloceros_call_01.wav` are the same recording pitched down 3 and 5 semitones. Source: https://commons.wikimedia.org/wiki/File:Elkbellow.ogg
- `assets/audio/animals/bear_growl_01.wav`–`bear_growl_02.wav` — U.S. Fish & Wildlife Service bear growls, prepared by AntumDeluge, CC0 1.0. `bear_roar_01.wav` is `bear_02` pitched down 2 semitones. `bear_attack_01.wav` is `bear_growl_02` pitched up 1.5 semitones, used on the bite. `bear_hurt_01.wav` — Gamemaster Audio, “bear pain hurt groan”, from the Sonniss GDC 2018 bundle. Source: https://opengameart.org/content/bear-growls and https://sonniss.com/gameaudiogdc/
- `assets/audio/animals/horse_call_01.wav` — Jack Powell, Shetland Pony Vox, heavy whinny. `horse_call_02.wav`, `horse_alarm_01.wav`–`02.wav`, and `horse_hurt_01.wav` — G4F SFX, Horses, distant whinny and snorts. Sonniss GDC 2017.
- `assets/audio/animals/roe_call_01.wav`, `roe_alarm_01.wav`–`02.wav` — Ivo Vicic, roe deer barking, Sonniss GDC 2018. `deer_alarm_01.wav`–`02.wav`, `reindeer_alarm_01.wav`–`02.wav`, and `megaloceros_alarm_01.wav`–`02.wav` are the same two barks pitched down 2, 4, and 5 semitones.
- `assets/audio/animals/fox_call_01.wav`–`02.wav`, `fox_alarm_01.wav`–`02.wav`, `fox_hurt_01.wav`, `fox_death_01.wav` — Ivo Vicic, red fox winter screams, short phrases, Sonniss GDC 2020.
- Original downloaded files are preserved in `assets/audio/source/`; runtime copies are mono, 16-bit, 44.1 kHz.
