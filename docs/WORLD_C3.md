# The C3 world (World Concept C3)

The world is built from the concept painting `tools/reference/harta_c3.png` ("WILDBOUND – World Concept C3"),
stretched over the playable square x, z −4000…4000 (north = −z). It replaced the old map (harta_joc.png) on
2026-11-29; saves from the old world are refused (`SaveManager.SAVE_VERSION` 2, `WorldLayout.VERSION` 3).

## Pipeline

1. `tools/concept_c3.py` reads the painting: each pixel is snow, rock, forest, meadow, water, steppe (ochre, only
   in the steppe box), red rock (only in the badlands and canyon boxes) or sand (only on the Arun basin floor).
   Labels, emblems, the compass and the clouds are masked (`OVERLAYS`, `SNOW_BOX`) and filled from the ground
   around them. Named places are pixel positions (`PLACES`). `python3 tools/concept_c3.py out.png` writes a
   debug image of the classes.
2. `data/world_layout.json` (v3): places, rivers ([z, x] points, z rising: north to south), caves. The old keys stay
   for the code that reads them: `north` = Frosttusk, `stone` = Skyrang, `red` = Bloodleaf, `aruun` = the Ruins of
   Arun; `volcano` is off the map (none on C3), the coast lies beyond the map (no sea).
3. `tools/bake_reference_world.py` (`python3 tools/bake_reference_world.py`, ~40 s) bakes
   `assets/terrain/world_layout/`: `height.bin` (relief), `relief.png` (the in-game map, the concept's colours
   shaded by the relief), `biome_a.png` / `biome_b.png` (climate), `lakes.json`, `caves.json`, `coast.json`.
   Relief: mountains where the painting shows rock or snow, low where it is mostly forest, meadow, steppe, sand or
   water (`lowland` mask); the snowy plateau raised as a whole; the badlands and the canyon stepped mesas; the Arun
   basin a level floor; the swamp low with pools; a ring of mountains at the edge; rivers in gorges through the
   ranges; the lake's shore follows the painting.

## Climate (biome maps)

`biome_a` R snowy taiga (the plateau) · G jungle · B steppe · A red rock; `biome_b` R tundra (cold fringe round
the plateau) · G sand · B swamp · A painted forest. Read by `ForestWorld.*_at` (taiga, tundra, cold, jungle,
steppe, redrock, sand, swamp, painted_forest; `glacier_at` is 0) and by the shaders through the global uniforms
`biome_a` / `biome_b` (`biome.gdshaderinc`). The terrain shader colours steppe gold, red rock in strata, sand and
swamp muck; the grass is tall and dry on the steppe, sparse on rock and sand; `FarForest.grove_at` follows the
painted forest, opens the steppe and leaves red rock and sand bare.

## Regions (ids kept from the old map)

| id | C3 area | | id | C3 area |
|---|---|---|---|---|
| ossara | Temperate Valley (player start) | | steppe | Eastern Steppe Basin (Skyrang) |
| tavren | Ancient Dense Forest | | ilmar | Dry Badlands |
| kharum | The Stone Spine (flint) | | canyon | Rocky Canyon Corridor |
| meyra | Great Freshwater Lake | | varkai | South-eastern Jungle (Bloodleaf) |
| swamp | Swamp Basin | | aruun | Ruins of Arun |
| sakhal | Snowy Alpine Plateau (Frosttusk) | | tundra | North Pass |

## Settlements

Three rival clans (faction ids kept): `north` = Frosttusk (Клан Ледяного Бивня) on the plateau, `kharum` = Skyrang
(Клан Скайранг) in the steppe, `varkai` = Bloodleaf (Клан Кровавого Листа) in the jungle. The Ruins of Arun
(`Camps.RUINS`) are empty: architecture only, every building a ruin, no guards, banners, tower or smoke. The small
field camps (hunters, Neanderthal clan, gatherers) keep their old offsets from the player's camp. Caves: the Stone
Spine cave (`kharum_cave`, bear) at the spine's foot facing the valley; the grotto (`varkai_grotto`, smilodon) at
the jungle's edge under the canyon mountains. No fords, ocean or volcano.

Water near the start: the valley's river (WestRiver) runs ~125 m east of the player's camp (its painted course
winds through the valley); the starter flint lies on its bank (the river nearest the spawn), the reeds, clay and
birches along it. Brooks (`bake_streams`): valley_brook (from the western hills, ~150 m north of the camp, into the
valley river), spine_brook (off the Stone Spine into the same river), steppe_brook and jungle_brook (into the east
river). The field camps: hunters at (−3220, −560), the Neanderthal clan (−3353, −742), gatherers (−3306, −592).

## Tests

Map-dependent tests were rewritten for C3 (relief: no sea, a mountain rim, each clan in its biome, rivers hold
water; regional bases: three clans plus the empty ruins; climate: bison on the warm steppe, the plateau cold).
`tests/run_tests.sh` now waits up to 2400 s (the suite takes ~25–30 min). Still failing, as before the new map:
test_terrain_and_tree_textures, test_sleep_skips_to_morning, test_player_body, test_prey_flees_and_alarms_herd,
test_carcass_keeps_the_killing_blow…, test_herd_follows_leader_and_flees_together, test_chop_effects_sit_on_the_real_bark.

## Look pass (2026-11-29)

* Terrain: 10 CC0 Poly Haven layers (tools/blender/terrain_arrays.py): + rock_face_03 (ranges), cliff_side (red
  strata), dry_ground_rocks (Arun, mesa tops), rocks_ground_05 (scree), aerial_grass_rock (steppe soil). The bake's
  masks.png G/B hold gullies/ridges of the eroded relief: dark gullies holding scree and snow, pale crests, rock in
  big tone patches; alpine turf (olive, straw) on gentle mountain slopes.
* Relief: ranges are massifs (wide mask `range_xl`, ~120–210 m; plateau ~460 m, rim) with long foot slopes and
  jagged crests only on top; an erosion filter (`erode`) cuts gullies and spurs down the slopes.
* Forest climbs the ranges: `ForestWorld.treeline` (~270–330 m), `montane_at` (patches on the flanks), trees on
  slopes up to ~54° above 35 m. FarForest VERSION 10: after a rules change it rebuilds its placement for the whole
  map, which takes longer than a 300-frame AutoShot — use --shot-frames=1800 to see the far forest in shots.
* Understory: Vegetation._place_forest_floor (CC0: shrub_02, nettle_plant, periwinkle_plant, celandine_01,
  weed_plant_02, fir/pine saplings), own RNG; none on snow, red rock, sand, steppe or in settlements.
* Trees: 6 spruce / 4 pine / 4 alder variants, each spruce with its own crown width, lean and gaps; sizes 0.55–1.5×.
* Atmosphere (world/day_night.gd): denser day haze with aerial perspective, stronger sun scatter and volumetric
  shafts, softer shadows, cool shade / warm light grade, lighter forest floor under the canopy.

## Mountains pass (2026-11-30)

* Relief: the ranges had no drainage, only a crumpled field of 20–50 m cones (6-octave ridged noise + a stripe
  "erosion" filter). `bake_reference_world.hydraulic` now runs droplet erosion (gen_backdrop.erode, the backdrop's
  method) at half resolution on the ranges, then a thermal pass (talus 42°): branching valleys, spurs and long
  ridges. Ridge noise cut to 4 octaves. Bake ~1 min.
* Terrain shader: the rock layers (3, 6) are sampled truly triplanar; the old pick of one vertical plane left
  zigzag seams on every slope turning through 45°.
* Cliffs (world/cliffs.gd): CC0 Poly Haven scans (mountainside, namaqualand_cliff_01/02, coastal_cliff_04,
  rock_face_01/02; process_props.py category "cliffs", scanned side turned to +Z) set on slopes steeper than ~45°,
  facing downhill, leaning into the hill, bedded so the open back stays inside it; warm strata on the red rock.
  ~6.9k walls, MultiMesh per mesh per 256 m cell, visible to 900 m (at a distance they read as dark patches),
  toned lighter/greyer to sit with the terrain rock, snow overlay in the taiga; convex-hull collision within 180 m.
  Dev: CLIFFS_OFF=1 hides them (A/B shots), CLIFF_SAMPLES=1 prints some positions.
