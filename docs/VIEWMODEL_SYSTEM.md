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

## Hands and holds after the holding guide (2026-11-29)

Checked against a first-person holding guide (stone axe, spear, torch, bow; hand anatomy; do / don't): fingers wrapped
round the handle with no gap and the thumb over them, wrist straight (0–15°), the tool leaning 20–30° to the right,
fist low and right of centre, centre of the view clear, a strong weathered forearm with a fur sleeve.

What was wrong and why:

* **Loose grip.** `gen_fp_hand.py` placed the handle under the base of the fingers (1.2 cm behind the knuckle line),
  so the fingers' first segments hit it at once and the collision closing stopped them at ~120° of total curl: the
  handle lay in front of half-open fingers. Then `wrist_bend` turned the rigid hand round the handle, which pushed the
  handle through the fingers on one side and opened a gap on the other.
* **Fix in the generator.** The fingers now take the joint angles of a power grip (`GRIP_CURL` × `--curl` 0.75, the
  little finger curled most) and the handle is fitted into the hole they leave: a circle through the knuckle, middle,
  end joints and tip of the middle and ring fingers gives the handle's axis (`fit_handle`). The handle crosses the palm
  diagonally (`GRIP_DIAG` 0.45 = 24°), so the tool leans away from the forearm with the wrist straight. `--collide 1`
  restores the old collision closing. Body: MPFB muscle 1.0, weight 0.8, age 0.6 (thicker hand and forearm).
* **Skin.** Darker (`--tone` 0.86), uneven sun patches, larger dirt patches, denser dark forearm hair (also on the back
  of the hand), raised veins on the forearm, mid-scale skin folds, stronger bump.
* **Fur sleeve** instead of the leather wrist wrap (`make_sleeve`): a lumpy pelt shell from 5.5 cm behind the wrist and
  1600 hair cards (the player's mantle strands, `M_FP_Sleeve_Fur` → alpha-scissor, two-sided via
  `Animal._fix_materials`), lying back along the arm, the cuff's hanging forward over the wrist.

Holds (`data/viewmodel`): axe, club, digging stick, torch, knives, sickle and stone are re-posed with the wrist straight
(`wrist_bend` 0): the palm side toward the eye, so the curled fingers and the thumb over them are what is seen, the
forearm across to the lower-right corner, the tool leaning right.

**Combat hold.** Player.MOVES were tuned from the old holds; with the new rest holds the blows swung the tool away from
the target. Each of these profiles now has `has_combat` and `combat_*` (the old hold, copied from commit 2e63638) and
`swing_forearm` (the old forearm): as a blow, a wind-up or the guard starts the item eases into the combat hold in
`combat_time` (0.1 s) and back out after (Player `_combat_w`, `HandModels.apply_hold(id, root, aim_w, combat_w)`); the
swing pivot is taken from the combat hold. The lab poses blows from it (`--lab-debug=1` prints where the item is).
Checked in the lab: axe, club, digging stick, sickle and knives land on the target post again; the torch flame
follows the hold (`TORCH_HEAD`).

## Whole arm, elbow IK, palm bones, Partial (2026-11-29)

After studying a 2015 open-source "FPS ARMS RIG" (Blender; MakeHuman arms from the shoulder, IK on the forearm to a
hand control, metacarpal bones, fingers curled from one bone by Copy Rotation; its mesh and 1k diffuse texture are
below ours, nothing of it was copied):

* `gen_fp_hand.py` keeps the **upper arm** (`upperarm_r` is the root; `UPPER_KEEP` 0.2 m above the elbow) instead of
  carrying the forearm on straight (`--short-arm` restores that). The skin under the fur sleeve is cut away before the
  UVs (the texture goes to the hand); the sleeve keeps the arm's weights and bends at the elbow, its 2600 hair cards
  follow the shell vertex they grow from.
* **Palm bones** `palm_{index,middle,ring,pinky}_r` (the base skeleton has none): from near the wrist to each knuckle,
  the finger hung from it, weights shared out of `hand_r` by distance along and across the metacarpals. In the grip
  the palm cups (`PALM_CUP`: ring 8°, little finger 14°), which leaves the handle more room in the fist.
* **Partial** pose (ready, fingers half closed, `PARTIAL_K` 0.6) beside Grip / Open / Fist; empty hands rest in it.
* `player/arm_ik.gd` — **ArmIK** (SkeletonModifier3D on every first-person hand, mirrored for the left): the hand
  bone stays at its rest (the fist on the handle), the shoulder is fixed in camera space (`SHOULDER`, behind and
  below on its side), the elbow is solved between them pointing `POLE` (down and out). Lab: `--lab-ik=0`,
  `--lab-shoulder=x,y,z`, `--lab-pole=x,y,z`. The arm bones' poses are written as local poses each frame from the
  rest (the pose clips key their rotations but not their positions).
* Spear and fishing spear aim hold moved up beside the head (`aim_grip_position` 0.1, 0.45, 0.35): the old one held
  the hand far in front, so the raised arm crossed the whole view.

## Rule: tools are always held tight (2026-11-29)

* The generator closes the fingers (all joints in `GRIP_CURL`'s proportions) by bisection until their inner skin lies
  on a `HANDLE_R` haft (`close_to_handle`, `finger_hole`): 16 mm in the hand's own units, which is 19 mm on the items
  (the game draws the hand `HAND_SCALE` 1.18 larger). It prints `grip curl` and `finger hole`.
* In the game every hold is fitted to its own handle: `HandModels.handle_radius(id, point)` cuts the item mesh across
  its handle at the fist and takes the outline's median radius; `grip_curl(id)` turns the difference from
  `HAND_HOLE_R` (17.5 mm) into extra curl for every finger (FingerAdjust, `CURL_PER_M`: 0.85 mm per degree).
  Lab: `--lab-handles` prints each item's handle radius along its length and the curl it gets.
* Two bugs that made the fist look open were fixed: MPFB's non-bone "body" group (weight 1 on every skin vertex) was
  folded into the forearm, so every hand vertex followed the forearm by half and the fist bent open with the elbow;
  and the pose clips keyed the arm bones' rotations (they fought ArmIK). Arm bones are no longer keyed.
* Godot's headless `--import` can keep a stale import of the hand: after regenerating it, delete
  `.godot/imported/SM_FP_Hand_R.gltf-*` and `T_FP_Hand_*` before importing.

## Two-handed spear (2026-11-29)

* `ViewmodelProfile.left_hand`, `left_grip_offset` (model units along the haft), `left_forearm`, `left_roll`: a second
  hand, the right one mirrored (`HandL` under the Model), its forearm pointed toward `left_forearm`, ArmIK on the
  left side, its fingers closed onto the haft's own thickness there (`HandModels.grip_curl_at`). It lets go while
  aiming (a throw is one-handed). The body's left arm is hidden for such items (`HandModels.shows_left_hand`).
* Spear and fishing spear: right fist near the butt (`grip_point` y −0.4), left hand 32 cm further up, the shaft
  running forward and left to the target post, both hands low in the view.
* ArmIK shoulder lowered to (±0.22, −0.6, 0.0), pole (0.6, −1, 0.3): with the old shoulder (−0.36 high, 0.14 behind)
  the left upper arm and its sleeve covered the lower half of the view.
* Lab variants take a left hand: `...,gpx,gpy,gpz,scale,left_offset,lfx,lfy,lfz[,left_roll]`.
* Not in the Viewmodel Editor (F8) yet: the left-hand fields are set in the .tres.

Fur sleeve (same day): the hair cards use the bear's fine strands (`T_Bear_fur.png`) instead of the mantle's coarse
ones; the pelt under them is its own texture `T_FP_Sleeve_pelt.png` (the dense strand rows, brightened), since glTF
does not carry a node mix. Nails darker with grime under the free edge.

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

## The hero's arms (27 December 2026)

`tools/blender/rig_fp_arm.py` puts the arms made in Tripo (`SM_FP_Arm_Hero`, `HeroHide`, `HeroBone`) on the skeleton of
`SM_FP_Hand_R.gltf`, which stays as the source of the bones and clips. The grip is closed on a 17.5 mm haft finger by
finger there. `HandModels.wear()` swaps the arms with the clothes (`PlayerBody.WORN_ARMS`). `ArmIK` turns the forearm
with the hand; a hold whose handle is close to square with the real forearm keeps the wrist straight.
