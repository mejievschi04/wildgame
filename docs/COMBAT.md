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
