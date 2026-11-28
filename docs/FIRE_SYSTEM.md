# Fire system

Realistic, reusable fire for WILDBOUND (Godot 4.7): campfires, torches, settlement fires, kilns, ceremonial
bonfires and burning buildings share one component, one set of materials and one level-of-detail manager.

## Architecture

| Part | File | Role |
|---|---|---|
| `FireFX` | `world/fire/fire_fx.gd` | Look, light and sound of one fire. No game logic: its owner sets `target_intensity`, `ember_heat`, `wetness`, `steam`, `char_amount`, `logs_shown`; the fire eases toward them (nothing pops). Presets in `FireFX.PRESETS`. |
| `FireManager` | `world/fire/fire_manager.gd` | One node for all fires, ticking every 0.2 s: LOD from camera distance, global shadow budget, stepping far fires, wind. Created on demand under the tree root. |
| `FireMaterials` | `world/fire/fire_materials.gd` | Shared resources built once: shaders/materials, noise texture, meshes (quads, spark streak, ember heap), particle process materials cached per (preset, size). Per-fire values go through instance uniforms. |
| `Campfire` | `world/campfire.gd` | Game logic: fuel, ignition, state machine, rain/shelter, wet wood, coals, warmth, cooking, burns, save/load. Owns a `FireFX`. |
| Shaders | `world/shaders/fire_flame.gdshader`, `fire_smoke.gdshader`, `fire_embers.gdshader`, `fire_heat_haze.gdshader` | Procedural flame tongues, lit soft smoke, coals/charred logs with live cracks, screen-space heat shimmer. |
| Test scene | `scenes/fire_test.tscn` + `game/fire_test.gd` | Close-up look (day/night/dusk, every state and preset) and the benchmark/soak runner. |
| Tests | `tests/test_fire.gd` | State machine, coals, relighting, rain/drowning, wet wood, tended fires, saves, burns, LOD and shadow budget. |

## Visual layers (FireFX)

* **Flames** – GPU particles drawing upright quads with `fire_flame.gdshader`: two layers of scrolling noise sway,
  distort and erode a tapered body; colour from a temperature ramp (white-yellow core near the root, orange body,
  deep red edges). Premultiplied alpha (adds light like fire, a little opacity so it reads in daylight), soft
  against logs and ground (depth fade), billboard about the world up axis turning into a full billboard when
  looked at from above.
* **Base flames** – short broad tongues on a ring at the foot of the logs.
* **Sparks** – crossed thin quads aligned to velocity (streaks, never dots), HDR colour ramp cooling yellow → red,
  light turbulence, carried by the wind.
* **Smoke** – lit (sun by day, the fire from below at night), translucent, soft billows turning slowly, growing as
  they rise, leaning downwind; denser from wet wood or smouldering coals, white steam mixed in under rain; fades
  out near the camera so walking through it never fills the screen.
* **Ash** – a few grey flakes (LOD 0).
* **Embers** – a heap of coal lumps (`fire_embers.gdshader`): char with breathing cracks of heat that shrink and
  redden as `ember_heat` falls; they glow on after the flames.
* **Logs** – same shader in log mode: bark toward the ends, char toward the heart, glowing cracks.
* **Heat haze** – screen-texture refraction above the flames (LOD 0 only, only while the fire is strong).
* **Light** – `OmniLight3D`, energy/range/colour/position modulated by `FastNoiseLite` (slow breathing + small
  flutter, no sine flicker); redder when low, whiter when roaring.
* **Sound** – `AudioStreamPlayer3D` crackle loop (volume and pitch by intensity), random pops (7 synthesized
  variants + the recorded crackle, random interval/pitch/loudness), steam hiss loop when rain hits the fire.

### Presets (`FireFX.PRESETS`)

`campfire`, `torch`, `kiln`, `ceremonial`, `building`. Each sets particle counts, flame size, lifetimes, light,
haze, embers/logs and sound level; `size` scales everything. Exposed in the Inspector (`FireFX` and
`Campfire.fx_preset` / `fx_size`): intensity, size, fuel-driven state, wetness, steam, smoke and spark amounts,
light scale/colour/shadows, sound offset, LOD bias and forced LOD.

## States (Campfire.FireState)

`EXTINGUISHED → IGNITING → BURNING_LOW / NORMAL / HIGH → DYING → EMBERS → EXTINGUISHED`

* IGNITING grows to the burning level over `IGNITE_TIME` (6 s).
* Burning level by fuel left (`FUEL_NORMAL` 150 s, `FUEL_HIGH` 700 s), one step lower in rain or with wet wood.
* DYING over `DYING_TIME` (10 s) when the fuel runs out or rain drowns the fire.
* EMBERS: no flames; warmth (40 % at full heat), cooking at a slower rate, animals still keep away; cools over
  `EMBER_TIME` (900 s), faster in rain. Fuel added to live coals catches again by itself.
* `lit` (kept for the rest of the game) is true in IGNITING … BURNING_HIGH.
* Eternal (tended settlement) fires stay NORMAL (LOW in heavy rain) and never drown.

## Environment and survival

* **Wind** (Weather.wind / wind_dir) leans flames, smoke and sparks (shared process materials, updated once).
* **Rain** uses `Weather.rain_at`, so roofs and shelters protect the fire: burns fuel faster (as before), lowers the
  fire a level, wets the wood, adds steam and hiss. Heavy rain (≥ 0.7) on an exposed fire for `DOUSE_TIME`
  (150 s, sooner when soaked) drowns it.
* **Wet wood** (fuel laid in rain, or rain on the fire): duller, redder flames, much more and paler smoke, fewer
  sparks; dries while burning.
* **Warmth** scales with the state (`Campfire.heat()`), and the warm radius grows with it; coals keep warming.
* **Cooking** as before, speed by heat; possible on hot coals.
* **Fuel** consumption and all logic run on a 0.25 s tick (`Campfire.TICK`), time skips in 10 s chunks.
* **Burns**: standing in a lit fire (0.55 m) costs `BURN_DPS` × heat per second, death cause `burn`.
* **Animals**: unchanged mechanism (they fear `get_warmth_at`), so coals keep them off too.
* **Save/load**: state, fuel, ember heat, wetness, cooking; saves from before load as burning/cold.
* Clothing drying: the project has no clothing wetness system yet, so nothing to hook.

## Level of detail and performance

| LOD | Distance (m) | What is drawn |
|---|---|---|
| 0 | 0–15 | everything, heat haze, ash, shadows (if in budget), sound |
| 1 | 15–40 | ~60 % particles, no haze/ash, light range 80 %, no shadows, sound |
| 2 | 40–80 | ~40 % flames, no base flames/sparks, no shadows, coals/logs, light at half range, no sound |
| 3 | 80–150 | a few flames and the smoke plume, no light |
| 4 | > 150 | nothing drawn, no processing; the Campfire simulation carries on |

* Distances: `FireManager.LOD_DISTANCES` (or `FireManager.configure()`), per fire `lod_bias`; 3 m hysteresis.
* Shadows: at most `FireManager.MAX_SHADOW_LIGHTS` (1) fire light casts shadows – the nearest fire within LOD 0 (`SHADOW_MAX_LOD`).
* Cold fires and fires inside hidden nodes (sleeping settlements, a torch not in hand) are LOD 4 at any distance.
* All GPU particles; `amount_ratio` scales counts without reallocating; `emitting = false` lets live particles
  finish (no popping).
* Materials, meshes, noise and process materials are shared; per-fire values are instance uniforms pushed only when
  they change; no allocation per frame.
* Only LOD 0–1 fires run `_process`; LOD 2–3 are stepped by the manager at 5 Hz.
* Overdraw: flame quads are narrow and few (22 for a campfire at LOD 0), smoke fades near the camera, haze only at
  LOD 0.
* Compatible with `sim_bubble.gd` (settlement fires hidden with their base become LOD 4) and the existing
  structure save/load.

Benchmark: `godot --path . res://scenes/fire_test.tscn -- --fire-bench=1,10,30,100 --bench-seconds=20
[--soak-minutes=20] [--bench-out=user://fire_bench.txt]`. Results of the runs made so far are at the end of this
file.

## Known limitations

* **No photographic fire flipbook.** The flames are procedural (noise-eroded tongues). There were no Fire Flipbook
  textures in the project; the shader is written so a flipbook can replace the procedural body later (sample it
  in `fire_flame.gdshader` instead of the `body`/`erode` terms). A flipbook would have to be found under a licence
  that allows commercial use (CC0 packs such as Kenney's exist, but stylised) or rendered in-house (e.g. a Blender
  or EmberGen simulation baked to a sprite sheet); none was added here.
* The headless (no GPU) test renderer does not support instance uniforms on particles: tests skip them and the
  headless console shows harmless `material_get_instance_shader_parameters` messages; with a GPU there are none.
* The opening cinematic's beacon fires still use the old `Campfire.make_flames()` particles.
* Torch fire in the player's hand is not z-clipped like the rest of the viewmodel: very close to a wall the flame can
  dip into it.

## Measured results (2026-11-28, Windows 11, 1920×1080, fire test scene at night, VSync off)

Benchmark (`--fire-bench=0,1,10,30,100 --bench-seconds=15`, camera orbiting at 14–34 m, fires 9 m apart: a worst
case, far denser than play), after the light/shadow optimisation:

| Fires | Frame ms (avg / p99) | Δ vs no fire | Draw calls | RAM MB | VRAM MB | LOD 0/1/2/3/4 | Shadowed |
|---|---|---|---|---|---|---|---|
| 0 | 13.24 / 13.64 | – | 17 | 256.4 | 347.0 | – | 0 |
| 1 | 14.43 / 14.81 | +1.2 | 41 | 262.0 | 396.6 | 1/0/0/0/0 | 1 |
| 10 | 15.68 / 18.06 | +2.4 | 110 | 264.4 | 397.1 | 1/9/0/0/0 | 1 |
| 30 | 19.25 / 21.22 | +6.0 | 156 | 269.9 | 399.6 | 8/21/1/0/0 | 1 |
| 100 | 20.09 / 22.22 | +6.9 | 297 | 285.8 | 402.6 | 9/34/54/3/0 | 1 |

Cost split for 30 fires (before the optimisation, same scene): shadows of 2 fire lights ≈ 3 ms, 30 unshadowed
lights ≈ 2.4 ms, all particles + meshes ≈ 1.6 ms. One shadowed light still costs ~2 ms here mostly because the
existing stone ring model (`SM_StoneFirePit_01`, ~74k triangles) is drawn six times into the omni shadow; a lower
poly ring or a LOD for it would cut that.

Soak, 20 minutes with 30 fires (`--fire-bench=30 --soak-minutes=20`): no errors; RAM 272.2 → 272.7 MB, VRAM
constant at 402.3 MB, node count constant at 680 (no accumulation of particles, nodes or resources). Caveat: the
benchmark fires were not tended, so they burnt out after ~8 minutes and the rest of the soak measured cooling coals
(frame time fell from ~19 ms to ~15 ms when the flames went out). The stability figures hold; the frame time of
30 fires burning for 20 minutes was not measured.
