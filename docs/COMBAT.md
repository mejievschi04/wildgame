# Combat & dismemberment

Inspired by survival-horror melee (e.g. The Forest): weighty, readable, brutal. The GDD originally asked for
"moderate violence"; the user chose realistic gore, so it is on by default with a toggle:
**Settings → Игра → «Кровь и расчленение»** (off = no severing, minimal blood).

## Player melee (`player/player.gd`)
| Input | Action |
|---|---|
| LMB click | light attack (style per weapon: axe chop, knife slash, spear thrust, fist) |
| LMB hold ≥ 0.4 s, release | **heavy attack**: ×1.8 damage, ×1.8 stamina, staggers, breaks guards |
| RMB (no spear) | **block**: −75 % damage from the front, costs stamina; 0 stamina breaks the guard |
| RMB just before a hit (≤ 0.25 s) | **perfect parry**: no damage, attacker staggered 1.2 s |
| RMB with spear / LMB | aim / throw the spear |
Hits resolve at impact time; a short **hit-stop** (time slows for 40–70 ms) sells the weight.
A blow caught on an NPC's raised guard **rebounds**: the axe jumps back toward the wind-up, the view jolts the other
way, no flesh sound, and the next blow comes 30 % later.

## Hit locations (`core/body_regions.gd`)
The region is the nearest bone segment to the impact point: head ×2.5, torso ×1, arms ×0.7, legs ×0.75
(animals: head ×2.2). Each human region has its own health.

## Dismemberment (humans, `world/human_npc.gd`)
- Only **cutting** weapons (axe) sever; spear and knife pierce/cut but don't take limbs off.
- Only a **heavy** (charged) blow severs anything on a living person; a light chop to the head hurts ×2.5 but
  does not decapitate. Through the skull (instant kill) also takes a heavy blow or a spear/arrow driven home.
  So a duel lasts: ~2 light head hits leave a raider at 10 % and he runs; one charged overhead to the head ends it.
- When a region's health hits 0 under a heavy blow: **head** → instant death; **forearm** → drops weapon, bleeds, flees;
  **shin** → falls and bleeds out. Corpses can be dismembered too.
- The skinned body hides the bone chain (`SeveredBones` skeleton modifier, runs after animation);
  a flesh cap + pulsing blood follows the parent bone; the severed part (rest-pose mesh with clothing
  and a flesh-capped cut, exported by `gen_humans.py` → `assets/models/humans/parts/`) flies off as a rigid body.

## Body reactions
- **Flinch** (`world/hit_flinch.gd`, a SkeletonModifier3D after the clip and look-at): every hit kicks a damped spring
  that bends spine → neck → head away from the blow (≈ 23° at full strength, one rock, back in ~0.25 s). The chain
  depends on the region: head hits snap the neck, gut hits fold the lower spine, arm hits twist the chest.
- **Ragdoll** (`core/ragdoll.gd`): at death the clip stops and 18 physical bones (capsules on cone joints) take over,
  carrying the body's own movement; the killing blow's momentum (`hit_impulse`, which arrives after `take_damage`)
  goes into the struck bone and the whole body by mass. Severed bones are left out, so the cut stays hidden. The spear
  falls from the hand as a pickup. Bones collide only with the world (layer 7) and not with each other; the corpse
  capsule follows the pelvis so butchering still finds the body. Cone limits are at least 40°: tighter cones under
  Jolt fight the ground contact and fling the body into the air. Loaded corpses still use the death clip.
- `--shot-scenario=duel` (AutoShot) films a raider fighting the player (SHOT_HEAVY=1 for charged blows, SHOT_EVERY,
  SHOT_WEAPON, SHOT_TRACE=1 prints the head's offset and the flinch bend per frame).

## Animals in a fight (`world/animal.gd`, `world/beast_posture.gd`)
- **Body language** (`BeastPosture`, a SkeletonModifier3D after the clip, on every species via the shared bone names
  head/jaw/thigh.L/R): squared up to a foe the head drops below the shoulders with a tremor of tension, a predator's
  jaw works on a slow snarl (growl voice), and neck and head stay turned toward the foe (up to ~75°) while the body
  goes round it. A blow snaps head and neck away on a damped spring.
- **Wolves and cats** (`circles()`: predators under 300 kg) dart in and out: before each strike they pick the move
  they mean to use and close to its reach (a leap from 3.5 m, a snap or a go at the legs from close in), gathering
  themselves on the way in instead of overrunning; after the bite lands they spring back still facing you, then circle
  just outside reach (a pack further out), and sometimes switch direction. A blow that lands also throws them back.
- **Bears, bulls and the like** stand their ground: between blows they sway and pace side to side in front of you,
  head low.
- **Alert is a gesture, not a loop** (`Animal.stance()`): the bought rigs' "alert" clips are one-off displays (lion and
  smilodon roar at the sky, the rhino throws its horn up, the bison rears its head, the mammoth holds its trunk out
  and curls the tip). Looped, they read as dancing. Now the gesture plays once when the animal takes notice (a THREAT
  display repeats it every 8 s at most), then it stands near-frozen on its idle (×0.12), head up (`lift`) and turned
  to what it watches. A grazing look-up is the still stance only. The mammoth displays head-up, never head-low.
- A lunge stops at the target's body (nose to it, never inside it) and a strike plants the feet (hard braking).
- `--shot-scenario=beast` (AutoShot) films one: SHOT_SPECIES, SHOT_DIST, SHOT_EVERY (player swings), SHOT_SIDECAM=1
  (side camera), SHOT_OX/SHOT_OZ (move away from camp fires, which make predators back off); use
  `--bench-off=grass,veg,meadow` for a clear view.

## Fights between beasts — each species its own style (`world/animal.gd` "fight styles", `data/animals.json`)
- **A fight is an exchange, not one blow**: beast-on-beast blows count ×0.7 and none takes more than 25 % of the
  victim's health (prey still dies to a hunt as before). A bite no longer breaks a bear's or a bull's swing — only a
  stagger does.
- **Morale**: with its own kind still fighting the same foe beside it, a beast holds on to half its flee line (a wolf
  in a pack hangs on, a lone wolf runs). A wolf or a cat bitten hard falls back to an 8 m ring for 1.5–3 s, then
  comes again.
- **Pack tactics**: at most 2 of a pack go in on one foe at once, the rest circle and wait their turn; the leader
  comes head on and holds the foe's eye while the others go round to its flank and rear.
- **Winning**: a rival that breaks and runs (and nobody else on the winner) is let go with a display — the roar, the
  horn thrown up — and the winner settles down instead of chasing it across the map or eating mid-fight.
- **Styles** (`"fight"` per species, extra keys per move):
  | | face-off | dodge | combo | counter | signature moves |
  |---|---|---|---|---|---|
  | wolf | — (rushes) | ×1.4 | 20 % | — | leap from range pins prey; hamstring from the flank cripples (limp 5 s); snap mauls the downed |
  | lion | 1.8 s | ×1.1 | 45 %, 2 | — | pounce pins (1.3 s), swipe chains, bite on the pinned |
  | smilodon | 1.4 s | ×0.6 | 25 % | — | pounce pins longest (1.8 s), the saber stab is kept for a foe that is down |
  | bear | 2.2 s | — | 35 % | 55 % | slam pins and sweeps everyone in front; wheels round on a bite from behind |
  | rhino | 1.2 s | — | — | 40 % | horns toss anything under 0.6× its mass (ram up to 6 m/s up) |
  | bison | 1.6 s | — | — | 45 % | hook and ram toss |
  | mammoth | 2.0 s | — | — | 50 % | trunk sweep tosses a whole pack; tusk thrust; stomps what is down |
  | megaloceros | — | — | — | 30 % | antler sweep tosses, hooves on the downed |
  Face-off: rivals close to ~6 m, stop for the display, then pace across each other's front, eyes locked, before
  the rush (ends early if one comes on). Dodge: a spring aside just before a blow it saw coming lands (likelier the
  heavier the attacker). Pin: borne to the ground (no fighting back, body pressed low) — only a foe no heavier than
  1.3× the attacker. Toss: a ballistic arc over the ground, then a hard landing.
- **Bodies are solid**: beasts block each other (creature layer in their mask); people block beasts while they
  fight or flee (in camp they slip past each other). Every distance in a fight is shape-true: a beast's body is a
  capsule along its length (`Animal.body_of`), a move's reach is measured from the attacker to the nearest part of
  the other's body (`reach_dist`: against a man it is the plain distance, against a mammoth it is its flank or rump,
  not its centre), a lunge carries the snout to the body's surface and stops there (`nose_gap`), and a blow lands
  only if the target's nearest part is inside the move's arc.
- **Physical falls** (`Ragdoll.beast_spec`, `core/pose_hold.gd`): thrown or borne down, a beast with a jointed rig
  goes limp — physical bones (pelvis, three spine, neck, head, two per leg) on cone joints, carrying the throw's
  momentum and a spin about its long axis. It lies where it comes to rest (the pack goes for the maul), then the body
  is stood where the ragdoll lies, turned along its spine, and the lying pose is held and faded (PoseHold, influence
  1 → 0 over ~0.7 s) into its fall clip played backwards: it gets up out of the very pose it landed in. Killed while
  limp it stays as it fell, and the carcass is moved there. The bison and rhino rigs hang every bone off the root (no
  joints), so they fall on their death clip with a scripted arc and cartwheel.
- **Beast Arena** (F9) now judges each match (a side with nobody fighting for 3 s has lost) and shows the result:
  time, health lost, blows landed/struck, dodges, and the fastest any body was thrown (a sanity check: anything over
  ~10 m/s is a bug). Matches 10–12 (keys 0, -, =): Mammoth vs Wolves x4, Rhino vs Wolves x3, Bear vs Smilodon.
  `SHOT_BENCH=1,2,5 … --shot-scenario=arena` (AutoShot) runs matches back to back and prints `ARENA BENCH` lines.
- **Fixed**: a hunter shoved by a beast kept the shove in its running velocity and had it added again every frame —
  a bear's blow sent people flying at 200 m/s, hundreds of metres. People now keep their own stride apart from shoves.

## Wounds & AI
- Leg wounds → limp (speed ×0.55); forearm wound → drops the spear (pick it up!).
- Bleeding drains health over time and leaves blood drops; wounded animals leave a **blood trail** for 2 min (tracking).
- Armed NPCs: circle you between attacks, raise their guard when they see you winding up (blocks 65 %,
  a heavy blow staggers through it), get staggered by heavy hits and parries, retreat below 40 % health. Every hit they take makes them warier: they raise the guard against your wind-up sooner.

## Tests
`tests/test_combat.gd` (7): region mapping, headshot ×2.5 + decapitation, axe vs spear severing + disarm + bleeding,
gore toggle, corpse dismemberment, block/parry/NPC guard, limp + blood trail.

## Limitations
- Severing is by region (head / forearm / shin), not arbitrary cuts; no upper-arm/thigh cuts yet.
- Ragdolls for humans only; animals still play a death clip. Lion, smilodon, bear, bison, rhino and megaloceros have
  one attack clip each (wolf and mammoth have four): more moves need clips authored in Blender. Detached parts are rigid bodies with box colliders.
- Animals take hit-location damage and bleed, but are not dismembered.

## Beast Arena scene (`scenes/arena.tscn`, main menu → «Арена»)
The arena on its own empty world (`world/arena_world.gd`: flat ground under a fixed midday sky; no terrain bake,
forest, grass, water, mountains or camps), so fights run at full frame rate. It opens straight into the spectator
camera on the arena's centre. **F9** hands control to the player (you step into the fight, the fighters stay), F9 again
back to watching; Esc is the pause menu. No saving. AutoShot: `godot --path . scenes/arena.tscn -- --autoshot=out.png
--shot-scenario=arena` with SHOT_MATCH / SHOT_BENCH as before.

## Contact (2026-12-01) — blows that touch, bites that hold
- **Live window**: a beast's blow is not one frame. From the measured instant of the clip (`STRIKES`) it is live for
  `STRIKE_WINDOW` (0.26 s) and lands the first frame any striking part — the leading one, else teeth/jaw/head, a paw
  or front hoof — touches the foe's body (`_touching`, `contact_gap`). A bear's swat used to be checked only when the
  paw was at its highest (1.3 m, above a wolf): 0 of 5 landed; now it lands when the paw comes down on the wolf. A
  sweep hits each body it passes through once. Nothing lands through air.
- **Grip** (`"grip": [min s, max s]` on bite moves: wolf bite/leap/hamstring, lion and smilodon bite/pounce/stab,
  bear bite): a bite that lands takes hold. The biter is kept on the spot it took (in the victim's frame, backed out
  to its skin), carried and swung round with the body, the clip held at the bite with a shaking worry, tearing every
  0.5 s (`GRIP_TEAR`). The bite drags instead of shoving (no `hit_impulse`). The held beast is slowed by the weight on
  it (`_held_drag`), cannot spring away, and after ~0.35 s wheels on whoever holds it (`_answer_hold`); a blow from it,
  any hard blow, a stagger, a throw, a fall or the victim wheeling faster than 10 m/s breaks the hold. Head-on lunges
  between beasts go past the face for the neck and shoulder (18–28° aside) so two cats do not meet skull in skull.
- **No pops**: bodies that end up inside each other (letting go of a hold, getting up where a ragdoll lay) pass
  through each other until clear (`_keep_apart`, `_update_apart`) instead of being prised apart in one frame. Beasts
  and people take speed only from the ground (`platform_floor_layers = 1`): a bison took 390 m/s off a cat rising
  beside it.
- **Ragdolls on the bought rigs** (×0.0095): the simulator read every bone back with the body offset in metres —
  each bone ~20 m off and ×105, a limp lion filled the screen. `RagdollUnscale` (after the simulator) puts the bones
  where their bodies are; `Ragdoll.freeze()` uses the same reading.
- Dev traces (AutoShot arena): SHOT_GAPS=n (snout gap, shove, grip, held), SHOT_LIMP=frame (force a ragdoll),
  SHOT_TRACE=1 (MISS lines, FLUNG with every fighter's state), SHOT_DIST (camera). Bench headless:
  `SHOT_BENCH=1,2,…,12 godot --headless --path . scenes/arena.tscn -- --autoshot=x.png --shot-scenario=arena
  --shot-frames=99999`.

## Falls that hold together (2026-12-01) — muscle tone on ragdolls
The user found falling bodies "gelatinous". Causes (and what games that look right do):
- Under Jolt, a PhysicalBone3D joint's softness / bias / relaxation are not used (Godot docs, "Using Jolt Physics":
  joint soft-limit properties unsupported), and cone limits under ~40° fight the ground contact (Ragdoll.MIN_SPAN).
  A passive ragdoll's spine bent up to 40° at every vertebra — a falling beast folded and wobbled.
- Euphoria / RDR2-style "active" or "powered" ragdolls drive the bodies toward a target pose instead of leaving them
  passive; muscles let go only in death.
Done (`core/ragdoll_tone.gd`, `RagdollTone`, a node under the simulator): every physics step each physical bone is
turned back toward its target angle to its parent's bone (velocity-level, gain 10/s), as firmly as its tone
(`Ragdoll.tone_of`: spine and pelvis 0.9, neck 0.65, head 0.5, upper legs 0.4, lower legs 0.28, paws 0.2). The target
starts as the pose it fell in and turns over 0.6 s into the **lying pose of its own death clip** (an animator's pose:
`Ragdoll._clip_end_pose`), so it lands and lies like an animal, not a crumpled bundle. Alive (knocked down) it keeps
its tone; dead (people) the tone fades over 1.2 s to 30 %. Measured on a forced lion fall: widest joint bend 39°
(stuck on the limit) → 22° with tone. `SHOT_NOTONE=1` turns it off for comparison.

## Going for the neck; cats on a back (2026-12-01)
- **Each move has a target part** (`AnimalAttackDefinition.target`, `AnimalAnatomy.target_point`): cats (lion,
  smilodon) and the bear's bite go for the **neck** (throat and nape); a running wolf for the **haunch** (it slows the
  runner) and the **legs** (hamstring), its snap on a downed animal for the **neck**. The lunge, the run-in and the
  running bite aim at that part; a bite in the neck tears ×1.4. A first throat bite on prey does at most ~55 % of its
  life (even counted as a head blow ×2.2): the hold kills, not the touch.
- **A leap on light prey bears it down** (a deer under a lion or a smilodon): the pin knocks it over and the cat holds
  its throat on the ground (`AnimalGrip.ground`, `_hold_down`): it stands over it, jaws on the throat, keeps it down
  (it cannot get up while held) and tears until it is still.
- **A leap on a big beast lands on its back** (move `mount`, `AnimalGrip._can_mount`: a non-predator at least 2× the
  cat's weight — megaloceros, bison, rhino, mammoth — reached from its side or rear): the cat rides it, jaws in the
  nape, carried with it. The beast cannot reach it (no answer, no turning at bay) and **bucks** (`_buck`): a heave of
  its whole body each time it is torn, and a chance to throw the cat off that grows with its weight against the cat
  (a mammoth throws a smilodon within a second or two); thrown, the cat goes off sideways and up, limp, and lands
  however it lands. No cat rides another predator.
- **Mirrored bones in ragdolls**: some bones of the bought rigs are mirrored; turning the physical bodies back into
  bones forced a plain rotation and turned the skin inside out (a fallen deer black and stretched, a dark patch on
  a lying lion). `Ragdoll.pose_of`: each bone is its pose at the fall turned by the body's turn since, so mirroring
  and scale stay as they were.
- Arena matches 15 "Smilodon hunts deer", 16 "Lion hunts deer" (bench). Traces: MOUNT / BUCKED / DISMOUNT.

## No swings at the air; falls that end (2026-12-01)
- **Blows that land** (user: "nu mai vreau atacuri pe lângă"). 67 of ~200 beast blows used to miss in a 14-match
  bench — mostly bears, mammoths and rhinos, the foe 30–180° off by the time the blow came (wolves circling).
  Now: through its windup the attacker turns 3× faster onto its foe and steps in so the blow arrives where the foe
  is (motion warping), and keeps stepping in through the live window (follow-through); a blow whose foe got well
  off to one side (> ~41°), behind or out of reach before it lands is **called off** (no swing at the air — it
  squares up again); contact tolerance 0.3 m (fur and hide). Testing each match on its own: 0–2 misses a match
  out of 10–30 blows — the foe leaping away at the last instant.
- **A fallen beast that rocked and could not get up** (a firm back on round capsules rolled like a log): once on the
  ground (1 s) its bodies are damped and its tone drops to 35 %; it comes to rest and gets up.
- **A risen bear trailing its tail and hind paws 4.7 m behind it**: getting up shifted the skeleton's root to keep
  the lying pose in place and no clip moves the root back. Every bone now returns to how it stood before the fall
  under the fading hold (`AnimalFalls._before`).
