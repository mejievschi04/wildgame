# First-person viewmodel (held items)

Work plan: `arme.md`. This file records the audit, what has been done and what is left.

## References

* The YouTube / GameSpot videos in `arme.md` (Far Cry Primal) could **not** be watched from this environment: no
  frame of them was analysed. The holds were judged against what those games are generally known to show (fist and
  forearm low in the corner, the back of the hand and the thumb toward the eye, the item crossing toward the
  centre). Screenshots of the reference poses would allow a real comparison.
* The Godot repositories listed were not imported or copied; the architecture below follows the usual
  resource-per-item pattern of such systems.
* Godot version: 4.7.2. APIs used: `Resource`, `ResourceSaver`, `Basis`/`Quaternion`, `RayCast3D.force_raycast_update`.

## Audit (before this work)

Hierarchy (kept): `Player → Head → Camera3D → ViewRoot (sway, bob, sprint, tuck: ViewmodelMotion) → hand_root
(fixed anchor right of and below the eye, scale 0.75) → item root (blow pose turned round the elbow: Player.MOVES)
→ Model (hold) → Hand (skinned forearm and hand, Grip / Open / Fist poses)`.

Problems found, with their causes:

| Problem | Cause | Status |
|---|---|---|
| Knives, sickle, digging stick and fishing spear showed the **palm** to the camera, fingers looking open, thumb hidden | The item was placed first and the hand turned round its handle afterwards to point the forearm "toward the lower right": for a right hand on a near-vertical handle that always shows the palm | **Fixed at the cause**: holds are now built from the hand (see ViewmodelProfile); the six items re-posed |
| Hold data spread over six constant tables (HOLD, AIM, FOREARM_DIR, HAND_TILT, FEEL, Player.move_for) in code | – | **Fixed**: one `ViewmodelProfile` resource per item |
| Elbow pivot of the blows used the *intended* forearm direction, not the real one | `swing_pivot` read FOREARM_TOWARD | **Fixed**: uses the profile's real forearm |
| Wall tuck (anti-clipping) never ran and printed an error every frame | `RayCast3D.force_raycast()` does not exist in Godot 4 (it is `force_raycast_update()`) | **Fixed** |
| Torch held upright in the middle of the view | hold pose | **Fixed**: held to the side, leaning out |
| Slash blows (knives, sickle, torch) did not reach the crosshair with the new holds | poses tuned for the old hold | **Re-tuned** in the lab (knives, sickle); torch still ends right of centre |
| Stone (thrown / hammer) floated with no hand | listed in NO_HAND; a 19 cm rock does not fit the handle grip | **Fixed**: `grip_point` (fist off the handle axis) added to the profile; the stone is held in the fist at fist size (item_scale 0.45) and strikes forward (`punch`) |
| Torch blows went off screen / ended right of centre; flame beside the head | slash / thrust tuned for knives and spears; flame offset not rotated with the new hold | **Fixed**: own `jab` move (low draw-back, jab forward and in); flame on top of the head |

## What exists now

* `player/viewmodel_profile.gd` — **ViewmodelProfile** resource (Inspector-editable):
  hold (`grip_position`, `handle_direction`, `forearm_direction`, `handle_roll`, `wrist_bend`, `grip_offset`,
  `item_scale`, `show_hand`, `finger_pose`), aim hold (same set, `aim_time`), moves (`light_move`, `heavy_move`),
  feel (`mass`, `sway`, `bob`, `sprint`, `breath`, `length` = obstacle clearance), equip pose and time.
  The item's orientation is derived from the hand frame (forearm square to the handle, thumb toward the head), so a
  profile cannot twist the wrist or turn the palm to the eye unless `wrist_bend` says so.
* `data/viewmodel/<item>.tres` — one profile per item (10 items; bow and empty hands keep their own code). They were
  generated from the old tables with **0.000° difference** (checked per item), then six were re-posed.
* `HandModels.profile(id)`, `apply_hold(id, root, aim_w)`, `shows_hand(id)`, `feel(id)`; the player's aim blend
  and blow selection read the profile.
* `scenes/viewmodel_test_lab.tscn` (`game/viewmodel_lab.gd`) — **ViewmodelTestLab**: every item in the player's own
  hierarchy without loading the world; poses rest / windup / strike / heavy_* / block / aim / `raw:` trial poses;
  hold variants side by side (`--lab-variants`); FOV; wall at a distance; contact sheets; `--lab-measure` prints where
  each model's handle really is (all handles are on +Y through the origin; radii 0.017–0.028 m; the stone is 0.19 m
  wide).
* `tools/set_viewmodel_profile.js` — sets profile fields from the command line.
* `debug/viewmodel_editor.gd` (autoload `ViewmodelEditor`, debug builds only) — **Viewmodel Editor**: F8 opens it in
  the game or in the lab, F7 toggles mouse look. Pick any item; sliders for the fist position, handle and forearm
  direction (yaw/pitch), handle roll, wrist bend, fist along the handle, scale; the aim hold (checkbox); mass, sway,
  bob, sprint drop, breath, clearance; FOV. Buttons preview a blow, heavy blow, guard, aim, equip. Gizmos: grip
  (white), handle (green), forearm (blue), item X (red), elbow pivot (yellow). Save writes the .tres with
  ResourceSaver, Reset restores the profile as first opened, Reload file re-reads it from disk.
* Already in the project before this work (kept): `player/viewmodel_motion.gd` (critically damped look lag scaled by
  mass, speed-driven bob, breathing, sprint lowering, landing dip, airborne offset, water damping, wall tuck).

## Calibration still needed (manual or next step)

* **Stone**: the fist is the handle grip closed round a small rock; a dedicated finger pose for a rock (Blender) would look better.
* **Torch**: the jab ends at the target post, slightly right of the crosshair.
* **Bow**: placed by `bow_view_transform` (own code); not moved to a profile yet.
* **Spear / fishing spear aim**: unchanged from before; check the throw transition.
* Club: checked in the lab, its blows reach the crosshair like the axe.

## Not done yet (from arme.md)

* Left-hand support grip for two-handed holds (no item is two-handed yet; the bow has its own left hand).
* Per-item walk / sprint / crouch / inspect / unequip poses (sprint and the rest are still shared in
  ViewmodelMotion; the profile has equip only).
* AnimationTree-based transitions (blows are still tweened poses, which already avoid snapping).
* Separate viewmodel FOV (the viewmodel uses the world camera; `VIEW_Z_CLIP` keeps it over walls).
* Visual pass at other aspect ratios (only 16:9 at FOV 80 was rendered).
