# Cave lion — advanced combat (2026-12-01)

Lion only. The wolf and every other species keep the shared fighting code unchanged: the lion's behaviour lives in
its own component, `Animal.lion` (`world/lion_fighter.gd`). It is created only for `species == &"lion"`; for every
other animal `lion` is `null`, and each hook in the shared code is a single `if a.lion` line.

## Where it lives

| File | What |
|---|---|
| `world/lion_fighter.gd` | `LionFighter`: move choice, the leap, rearing, holds and takedowns, dodges, circling, reactions, contact |
| `world/lion_body.gd` | `LionBody` (SkeletonModifier3D after BeastPosture): shoulder blades, spine, tail, ears, breathing, tension |
| `tools/lion_clips.gd` | the lion's 39 clips as key poses (built by `tools/gen_animal_attacks.gd --only=Lion_Textured`) |
| `assets/models/animals/AN_Lion_Textured_attacks.tres` | the built clip library (library `x` on the lion) |
| `data/species/lion.tres` | the lion's moves (`attacks`); `data/animals.json` is regenerated from it |
| `scenes/lion_combat_arena.tscn`, `game/lion_arena_session.gd`, `debug/lion_arena.gd` | Cave Lion Combat Arena |
| `tools/clip_sheet.gd` | contact sheets of clips (side + ¾ front), for checking poses by eye |
| `tests/test_lion_combat.gd` | the lion's tests |

Hooks in shared files, all lion-gated: `Animal` (`lion` field and setup, `physics` / `after_pose` each frame, `animate`
before the shared animation, `react` in `hit_impulse`), `AnimalCombat` (`drives` at the top of `update`, `weigh` at the
end of `_situation`, `touching`, `see_strike`), `AnimalLocomotion` (`move`; the leap height in `snap_ground`),
`AnimalGrip._can_mount`, `AnimalFalls.get_up` (the lion's own get-up clip), `AnimalBrain` (no "it ran, I won" while the
lion is mid-move or running prey down).
Two shared changes affect every species, and both fix defects: `AnimalCombat._choose_move` skips moves whose situation
weight is 0 (a zero total used to hand the draw to the first move in the list); `BeastArena` has an overridable
`matches` list (defaults to `MATCHES`) and a `player` match mode.

## What the lion does

- **Paws.** It has separate left and right swipes. Each clip is keyed through the eight phases: weight onto the
  supporting legs, paw raised with the shoulder blade riding up, drawn back with the chest turned away, shoulder and
  trunk turning into it, the strike, contact, retraction, rebalance. The blow goes live at 0.46 s, while the paw is
  still on its own side, and the 0.26 s window covers the sweep across. It picks the swipe on the side the foe is on.
  Right after a swipe, while stamina is above 45 %, the other paw is three times as likely (left-right / right-left).
  There is also a double swipe (two windows, left then right paw).
- **Jaws.** Bites to the front, left and right (picked by side), a bite with paws out of a run (only when it is
  moving above 5 m/s), and the throat bite on a downed foe.
- **The leap.** It gathers for 0.5 s (0.22 s out of a run). The landing is placed where the foe will be after the
  crouch and the flight, and the path is checked at chest height (rocks, banks). Takeoff is at 19° with
  v₀ = √(d·g / sin 2θ), capped at 8.6 m/s from a stand plus 45 % of its run-up, never above 12.5 m/s. A leap that is
  too far falls short. In the air the arc is pure gravity: no steering, no homing. If the paws or jaws touch the foe in
  the air, the blow lands and the lion stops on the body, sharing momentum by mass (`pounce_land`). A deer it bears
  over is pinned by the throat, a bison or giant deer is ridden (the shared mount, which bucks), and another predator
  is struck and shoved, not pinned. Otherwise it skids to a stop and recovers (`pounce_miss`, about 1 s exposed).
- **On the hind legs.** Only against a foe it can box (another lion, a smilodon, a bear, a person), only within
  2.4 m and with stamina above 40 %. It rears (0.55 s), then does one or two of: swipe left / right, a two-paw shove
  (a foe no heavier than itself is knocked down, a heavier one pushed) or, against another lion, the **clinch**. The
  other lion rears too, and both box on matching clips: the one true paired animation here. It comes down on the
  forelegs (`rear_land`). Never more than 2.3 s up.
- **Holds and takedowns.** A grapple is only tried on a foe up to 1.6× its weight (deer, wolf, lion, person), more
  readily from the flank or rear or on a spent or wounded foe. When the grab lands, the shared grip carries the lion
  with the body (`grapple_hold`). After 0.7–1.2 s it rolls the takedown:
  0.45 + 0.35·(1/mass ratio − 1) + 0.25·(foe's spent stamina) + 0.25·(foe's lost health) + 0.15 from the side,
  − 0.2 if it is winded itself, − 0.15 against another lion, clamped to 5–92 %. On success the foe is wrenched down
  (ragdoll) and pinned by the throat (`takedown` → `ground_pin`). On failure it lets go (`grapple_release`).
  Mammoths and rhinos are never held, ridden or taken down; bison are only ridden.
- **Moving.** It does not stand in reach. Between blows it circles crabwise, the body going where it walks while the
  back bends so the chest and head stay on the foe (`strafe_left/right`). When the next blow is ready it stalks in
  low (`crouch_approach`) or rushes from further out. It also feints in and out, switches direction, and gives ground
  when pressed chest to chest. It never pushes its head or chest into the foe's body.
- **Getting out of the way.** It reads a charge coming (a beast 1.5× its weight closing at over 6 m/s, or winding up
  a long lunge) and springs off the line (`dodge_left/right`). It may also spring aside or hop back (`jump_back`) from
  a blow it sees coming that would land, more readily the heavier the attacker.
- **Taking blows.** The reaction goes by the shove, divided by its stability, and the side:
  - under 0.5: head and neck flinch (and `hit_front/left/right` when it is not striking);
  - to 1.2: a stumble (`hit_*`, 0.4 s);
  - to 2.6: `heavy_stagger` (0.85 s);
  - to 4: falls on its side (`fall_left/right`), lies, then `get_up` / `get_up_right`;
  - above 4 (a rhino): the shared ragdoll, then up with its own clip from the side it lies on.

  After a stagger it is steady for 0.9 s, so a flurry cannot stun-lock it. A wolf bite shakes it about 0.3; a lion's
  swipe 1–2.5; a rhino's charge bowls it over.
- **Expression.** The shared BeastPosture (head low, snarl, watching the foe, panting) runs together with LionBody:
  - the shoulder blades turn at 0.4 of each foreleg's swing, with the arm kept where the clip put it;
  - the back bends into turns and flexes with bursts and stops;
  - the tail is a spring: it swings against turns, rises in the air, goes down when reared and lashes when roused;
  - the ears go back in a fight and flick when calm;
  - breathing quickens and deepens as it tires;
  - a fine shiver runs along the back while it gathers for a strike.

  Voices: roar on rearing (and the rig's roar on the face-off), growls on stalks, strikes and holds, and the shared
  attack, hurt, bite, strike and fall sounds.

## Choosing a move

`LionFighter.weigh` multiplies the shared weight (`AnimalCombat._situation`: fit of where the blow lands, the foe's
windup, size, repetition) by:
- distance;
- the foe's side (left/right swipes and bites);
- both speeds (running attack, leap at running prey);
- size and kind (rear only at boxers; grapple ≤ 1.6×; leap ≤ 5.5×, so not at mammoths or rhinos; fewer bites near
  horns);
- stamina (no leap, rear or grapple when spent; the double swipe only with breath);
- a charge coming (no leap: it dodges);
- obstacles (the leap path, shared `_leap_clear`);
- the last moves (×0.35 for the one just used, ×0.7 for the one before).

The reason is shown in the arena (`why:`).

## Contact

BoneAttachment3D nodes on `hand.L`, `hand.R`, `jaw` and the ribcage each carry an Area3D with a sphere: paws 0.11 m,
jaw 0.10 m, chest 0.26 m. A blow lands only in its live window, and only if the leading sphere's path since the last
frame (swept in 4 steps) comes within fur distance of the foe's body (the existing analytic trunk, head and leg
capsules). One hit per window; nothing lands through rocks (shared line check).

Warping during a windup is limited per move: 0.35–0.9 m and 20–40°. Each move's reach and side is measured on the
rig at its contact time, from the leading part (paw for swipes, jaw for bites), not from whichever bone sticks out
furthest.

## Animation library: what exists and what it is

All "x/" clips were built for this pass with `tools/lion_clips.gd`. They are **key poses set by hand in code** (or key
poses laid over the rig's own walk, idle and alert clips). They have the right phases and were checked on contact
sheets and in-game screenshots. They are **not** motion capture or an animator's work, and they do not reach Far Cry
Primal quality. Treat them as a playable blockout to replace clip by clip.

| Required | Clip | How it is made | Status |
|---|---|---|---|
| Combat_Idle | `x/combat_idle` | rig idle + stance + tail lash | blockout |
| Combat_Walk | `x/combat_walk` | rig walk + low head | blockout |
| Combat_Strafe_Left / Right | `x/strafe_left/right` | rig walk + back bent toward the foe (crab circling) | blockout; **no true sideways step** |
| Crouch_Approach | `x/crouch_approach` | rig walk + deep crouch | blockout; feet may slide (no foot IK) |
| Swipe_Left / Right | `x/swipe_left/right` | key poses, 8 phases | blockout |
| Double_Swipe | `x/double_swipe` | key poses | blockout |
| Bite_Front / Left / Right | `x/bite_*` | key poses | blockout |
| Running_Attack | `x/running_attack` | key poses (blends from the run) | blockout |
| Pounce_Start / Air / Land / Miss | `x/pounce_*` | key poses; the height is the runtime arc | blockout |
| Rear_Up, Rear_Swipe_Left / Right | `x/rear_*` | key poses (body turned about the pelvis) | blockout; extra: `rear_shove`, `rear_land` |
| Grapple_Start / Hold / Release | `x/grapple_*` | key poses, lion side only | blockout; **no victim clips** |
| Takedown, Ground_Pin | `x/takedown`, `x/ground_pin` | key poses, lion side only | blockout; the victim falls as a ragdoll |
| Dodge_Left / Right, Jump_Back | `x/dodge_*`, `x/jump_back` | key poses | blockout |
| Hit_Front / Left / Right, Heavy_Stagger | `x/hit_*`, `x/heavy_stagger` | key poses | blockout |
| Fall_Left / Right, Get_Up | `x/fall_*`, `x/get_up`, `x/get_up_right` | key poses | blockout |
| Roar | `x/roar` (and the rig's `alert`) | the rig's own authored roar | **authored** (from the bought model) |
| Exhausted_Idle | `x/exhausted_idle` | rig idle + head low, jaw open, heaving | blockout |

**Missing, needs art:**
- paired victim clips (a deer, wolf or person being grappled and taken down; other species were left untouched by
  request, so those victims go down as ragdolls);
- a true lateral strafe step;
- foot IK (feet can slide when the clip's speed and the body's do not match);
- mocap-grade versions of everything above;
- recordings for the lion's breathing and effort sounds (only the shared voices exist).

## Cave Lion Combat Arena

Open `scenes/lion_combat_arena.tscn` (F6 in the editor). Matches: 1 lion vs lion, 2 lion vs wolf, 3 lion vs deer,
4 lion vs player (you get the controls at once), 5 lion vs bison, 6 lion vs rhino, 7 lion vs two hunters.

| Keys | What |
|---|---|
| `T` | speed 1× / 0.5× / 0.25× / 0.1× |
| `P` | pause |
| `N` | one physics frame while paused |
| `H` | hit spheres (yellow idle, green live, red landed) and the planned leap line |
| `Q` / `E`, wheel | camera |
| `F9` | step in yourself |

The right-hand panel shows for each lion: what it is doing (act, leap phase, clip, leading part, movement tactic),
**why** (distance, side, stamina), its last moves and counters (swipes, bites, leaps hit/missed, rears, clinches,
grapples, takedowns, broken holds, dodges, hops, blows landed, hits taken, falls).

Headless bench (prints a result line per match with the lion's counters; add `SHOT_TRACE=1` for every decision and a
once-a-second state line):

    SHOT_BENCH=1,2,3,5,6,7 godot --headless --path . res://scenes/lion_combat_arena.tscn -- \
        --autoshot=C:/tmp/x.png --shot-scenario=arena --shot-frames=99999999

## Verification done (2026-12-01)

- Contact sheets of every new clip (side and ¾ front), checked by eye. Fixed from them: the rear-up drove the rump
  into the ground (the body now turns about the pelvis), the lying pose sank 10 cm, the swipe's follow-through folded
  the paw into the chest, and the stance head was too low (BeastPosture already lowers it).
- In-game windowed screenshots: both lions in the air mid-leap (bodies clear of their shadows), landing, strafing
  with the front turned in. Fixed from them: heads sank into the other body at close range (movement now stops
  short of that).
- Headless benches (several rounds per match): lion vs lion ends in 16–29 s with a winner, using leaps (hit and
  miss), swipes, bites, double swipes, rears and clinches, grapples, dodges, falls; lion vs wolf ends in 7–17 s (the
  wolf killed or driven off, takedowns seen); lion vs deer is a kill in 24–34 s (the first leap at a fleeing deer
  usually misses, then it runs it down); bison and rhino beat the lion (it dodges the rhino's charges); two armed
  hunters are an even fight. Fixed on the way:
  - a zero-weight move still being picked;
  - "it ran, I won" ending the leap at fleeing prey;
  - a leap pinning an equal lion flat;
  - stun-lock from repeated staggers;
  - a stand-off where both lions pressed too close to strike;
  - acts surviving a ragdoll fall.
- `tests/test_lion_combat.gd` (6 tests) passes.
- **Not verified by a person yet:** how it all looks and feels in motion at full speed and in slow motion, and lion vs
  player (it needs someone at the controls). That is the next step: open the arena, press `H` and `T`, and watch.
