# Animal combat — Stage 1 audit (2026-12-01)

Audit of the existing wildlife and combat code against the "Advanced Animal Combat & Wildlife Interaction System"
spec (stages 1–10). Status: **have** = works today, **part** = exists but short of the spec, **none** = missing.

## Where things live today
| Area | File(s) | Notes |
|---|---|---|
| Animal body, states, movement, attacks, fights | `world/animal.gd` (~2800 lines) | one class does controller, brain, combat, animation and grip; the spec's split is not there yet |
| Needs / temperament / fear / memory | `world/animal_mind.gd` | hunger, thirst, fatigue, fear, bold/curious/aggressive, grudges, danger spots |
| Species habits (stalk, ambush, freeze, forage, drag, ring) | `world/animal_behavior.gd` | per-species overrides of think/desired/animate |
| Spawning, population, director | `world/wildlife.gd` | habitat, cooldowns, `enabled` |
| Simulation LOD | `world/sim_bubble.gd` | beasts > 120 m from the player stop processing (except while hunting) |
| Posture, flinch, head look | `world/beast_posture.gd` (SkeletonModifier3D) | procedural: head low, snarl, watch foe, hit snap |
| Impact physics | `core/hit_physics.gd` | momentum → push by mass, stagger threshold, MAX_PUSH 7 m/s |
| Ragdolls | `core/ragdoll.gd`, `core/ragdoll_unscale.gd`, `core/pose_hold.gd` | jointed rigs go limp when thrown/borne down and get up from the pose |
| Species data | `data/animals.json` | stats, `fight` style, per-move `attacks` (clip, windup, lunge, pin, toss, grip …) |
| Test arena | `scenes/arena.tscn`, `world/arena_world.gd`, `debug/beast_arena.gd` | empty flat world, 12 matches, bench, judged result |

## Species and clips on the rigs
| Species | Clips (s) | Missing for the spec |
|---|---|---|
| deer | alert 2.0, attack 1.1, death 1.5, graze 10.7, idle 5.3, run 0.5, walk 1.0 | hit reactions, kick/antler defence, fawn |
| megaloceros | as deer + x/attack_antler 1.1, x/attack_hooves 1.2 | hit reactions |
| wolf | alert, attack 0.9, attack_hamstring 0.8, attack_leap 1.2, attack_snap 0.6, death, graze, idle, run, walk | hit reactions, strafe/circle walk, shake-off, limp, pant, lie/rest |
| lion | alert, attack 1.0, death, graze, idle, run, walk, x/attack_pounce 1.3, x/attack_swipe 1.0 | hit reactions, crouch/stalk walk, strafe |
| smilodon | as lion + x/attack_stab 1.1 | hit reactions, crouch/stalk walk |
| bear | alert 4.0, attack 1.7, death, graze, idle, run, walk, x/attack_bite 0.9, x/attack_slam 1.6 | **rear up on hind legs**, hit reactions, strafe |
| rhino / bison | alert, attack 1.4, death, graze, idle 15.8, run, walk, x/attack_hook 1.1, x/attack_ram 1.0 | hit reactions; rigs have no joint hierarchy (no ragdoll) |
| mammoth | alert, attack 1.3, attack_stomp 1.8, attack_thrust 1.2, attack_trunk 1.0, death, graze, idle, run, walk | hit reactions, calf |
| crocodile | — | **species does not exist** (model, rig, clips, water AI) |

Missing on every rig: directional hit reactions (front/left/right/rear), stagger/stumble, get-up (we play `death`
backwards), turn-in-place, strafe/circle locomotion, limp, exhausted/panting idle, lie-down rest, drink, eat at a
carcass, paired (attacker+victim) clips. The `x/` clips are authored in `tools/gen_animal_attacks.gd`; wolf and
mammoth extras come from `tools/blender/rig_wolf.py` via fauna_lib.

## Spec checklist
| § | Requirement | Status | What exists / what is missing |
|---|---|---|---|
| 2 | 21 behaviour states | part | 23 states, but no explicit Circling/Dodging/Defending/Staggered/Injured/Retreating/Exhausted/Dying states: they are flags and timers (`_orbit`, `_dodge_t`, `_stagger_t`, `_limp_t`, `_regroup_t`, `_tumble`) |
| 2 | Utility AI + HSM | part | flat FSM + weighted move choice (`_move_weight`); needs/fear in AnimalMind; no utility scorer for fight / threaten / flee / avoid |
| 2 | Stamina | **none** | AnimalMind has fatigue (sleep need), no fight stamina |
| 2 | Protect young / territory | part / none | no young animals; `territory` only a spawn radius |
| 3 | Pre-fight behaviour | part | face-off display, pacing, head watch, snarl, threat display, outmatched rival runs (`_challenge`); no feints, no weighing of odds |
| 4 | Attacks by position/distance | part | moves chosen by `when` (down/flank/far) and where the measured strike lands; combos, counters, dodges, pins, tosses, hamstring cripple, sweep |
| 5 | AnimationTree / blending | part | AnimationPlayer with cross-fades, procedural posture/flinch modifiers; no AnimationTree, no BlendSpace, no root motion, no foot IK |
| 5 | Damage only in the active contact window | **have (new)** | each attack clip is measured per species (`STRIKES`); the blow is live for 0.26 s from that instant and lands only if teeth/paw/horn/hoof touch the body |
| 6 | Attacker/victim sync, paired animations | part (new) | **grip**: a landed bite takes hold, the biter is carried with the victim's body, worries it, tears every 0.5 s, victim slowed and answers; no paired clips |
| 7 | Mass, inertia, impact by mass | part | `HitPhysics` push by mass, stagger, toss by mass ratio, pin by mass ratio; turn rate per species; no per-species stability/acceleration profile |
| 7 | Ragdoll | **have (fixed today)** | lion/smilodon/bear/wolf/mammoth rigs; the bought rigs (×0.0095) rendered 100× too big while limp — fixed by `RagdollUnscale` |
| 8 | Anatomical hitboxes, Area3D/ShapeCast | part | analytic body (trunk segment + head/neck + leg capsule, `contact_gap`) and bone-based hit regions (`BodyRegions`); no Area3D/ShapeCast, no line-of-sight check for blows |
| 8 | No overlapping bodies | part (new) | creature capsules collide; grips and getting-up keep bodies apart until clear (`_keep_apart`) instead of a one-frame pop |
| 9 | Species behaviour | part | per-species `fight` styles; habits in AnimalBehavior; bear never rears up (no clip), no crocodile |
| 10 | Pack coordinator | part | max 2 strikers, leader holds the eye, others flank, `_waiting` turn-taking; no role reservation, no blocking the escape |
| 11 | Wounds and fatigue | part | limp after hamstring, flee line by health and pack morale; no stamina, no injured locomotion |
| 12 | Terrain / environment | part | ground alignment, slide on slopes; no foot IK, no obstacle check before special moves, no water fighting, no dust/splash |
| 13 | Independent ecosystem | part | hunting, rival fights, feeding, herd alarm, wildlife director |
| 14 | Performance | part | think every 0.1 s, SimBubble distance LOD; no animation LOD, no spatial partitioning (group scans every think), no pooling |
| 15 | Modular architecture, Godot Resources | **none** | single class, JSON data |
| 16 | Debug overlay, test arena | part | arena label (state, hp, target distance, fall state), AutoShot traces; no in-world overlay of hitboxes, roles, LOD, decision reasons |

## Plan (spec §17), adapted
1. **Audit** — this file.
2. **Architecture** — split `animal.gd` without changing behaviour: `AnimalCombat` (attacks, live window, grip,
   contact), `AnimalStamina`, species/attack data as `Resource`s (`AnimalSpeciesProfile`, `AnimalAttackDefinition`)
   generated from `animals.json` so the Inspector can edit them. Each split verified by the arena bench.
3. **Wolf vs deer** — hunt, chase, deer evasion and fatigue, grip on the haunch, drag down.
4. **Contact and sync** — started: live window, grip, keep-apart; next: victim reaction by impact direction,
   line-of-sight for blows, obstacle checks before leaps.
5. **Impact, wounds, stamina** — stamina pool per species, injured locomotion, exhaustion.
6. **Pack** — role reservation (lead, flanks, chaser, cut-off), slot positions round the prey.
7. **Big beasts** — bear rear-up (needs a clip), mammoth charge and group defence, rhino/bison.
8. **Ecosystem** — territory, young, reaction to other animals' sounds.
9. **VFX/audio** — dust, splash, impact sounds by attack (the user supplies sounds).
10. **Optimisation + soak tests** — spatial grid, animation LOD, 30-minute arena soak for leaks and FPS.

Needs art (cannot be made well in code): directional hit reactions, bear rear-up, strafe/circle walks, limp,
panting, lie-down, paired clips, a crocodile model and rig.

## Stage 2 — architecture (2026-12-01, in progress)
Done, behaviour unchanged (all 12 arena matches benched headless after each step; profiles checked key by key
against the JSON):
- **Species data as Resources**: `core/animal_species_profile.gd` (`AnimalSpeciesProfile`: body, mass, senses,
  temperament, combat, fight style, ecology, habits) and `core/animal_attack_definition.gd`
  (`AnimalAttackDefinition`: clip, windup, reach, arc, weight, when, timing, lunge, bleed/pin/toss/cripple, sweep,
  combo, grip). One file per species in `data/species/<id>.tres`, edited in the Inspector. -1 / empty = not set
  (the code's default applies). `ItemDB` loads them (`ItemDB.profiles`, and `ItemDB.animals` as before through
  `to_def()`); body mass now lives in the profile (`HitPhysics.species_mass` reads it).
- `data/animals.json` stays for the Blender tools: after editing a profile run
  `godot --headless --path . -s tools/animal_profiles.gd -- --to-json`; with no argument the tool only checks that
  both agree (`test_data::test_species_profiles_match_json` checks it too).
- **`world/animal_anatomy.gd`** (`AnimalAnatomy`, static): body and strike measurement per species (BODY, STRIKES),
  `contact_gap`, `body_of`, `facing_of`, `body_radius`. Animal keeps thin wrappers for the three public ones.
- **`world/animal_grip.gd`** (`AnimalGrip`, one per animal as `Animal.grip`): taking hold, hanging on, tearing,
  the held clip, the victim's drag and answer, keeping overlapping bodies apart.

- **`world/animal_combat.gd`** (`AnimalCombat`, `Animal.combat`): move choice (`pick_attack`, `ready_to_strike`,
  `pick_engage`, `max_reach`), the attack and its live window (`update`, `strike_body`, `touching`), what a landed
  blow does (`on_landed`: pin, toss, cripple, combo, grip), counters, seeing a blow coming (`see_strike`), where a
  strike lands (`strike_point`, `strike_landing`). The fight state (`_attack`, `_windup`, `_lunge`, cooldowns) stays
  on the Animal, which movement, animation and the brain also read. `animal.gd`: 2904 → 2166 lines.

- **`world/animal_locomotion.gd`** (`AnimalLocomotion`, `Animal.locomotion`): `desired` (where it wants to go and
  how fast, by state), `move` (turn rate, moving where it faces, braking, shoves), obstacle and herd steering, ground.
- **`world/animal_falls.gd`** (`AnimalFalls`, `Animal.falls`): ragdoll falls, lying, getting up out of the pose,
  thrown arcs and rolls for jointless rigs. `knock_down`, `toss`, `stagger` stay on Animal as the entry points.
- `animal.gd`: 2904 → 1723 lines; the rest is the brain (states, `_think_*`, herd life), damage, perception,
  presentation and persistence. A one-off split tool (tokenizer that prefixes the owner's members, checks name
  clashes) did the mechanical moves; every step was benched and tested.

- **`world/animal_stamina.gd`** (`AnimalStamina`, `Animal.stamina`): per-species pool and rates (profile group
  "Stamina"); running, blows, dodges and holds spend it, walking and standing win it back. Tracked and shown in the
  arena label (`st %`, `WINDED`); no effect on behaviour until stage 5.
- **`world/animal_brain.gd`** (`AnimalBrain`, `Animal.brain`): `think` and the prey / predator / threat / defensive
  decisions, hunting and the pack call, rivals (find, challenge, let go), herd routine, flee line, turn-taking
  (`may_strike`). Queries other code shares (leader, herd, fire, water, prey, perception) stay on Animal.

Stage 2 is done: `animal.gd` 2904 → 1137 lines (body setup, perception, damage and death, shared queries, physics
loop, presentation, persistence). Components reach the animal through `a`; the fight and fall state stays on the
Animal so every component reads the same truth.

## Stage 3 — wolf vs deer (2026-12-01)
Diagnosis (arena match 3, 3 wolves on 4 deer): 69 of 77 bites missed by 2–3 m — the wolf stopped for its windup
(0.4–0.6 s) while the deer ran on at 9.5 m/s; the deer, faster than the wolf (8.2), never tired; hunts broke off at
90 s with no kill.
Done:
- **Fatigue slows** (`AnimalStamina.speed_factor`): below 40 % stamina the top speed falls to 60 % when empty; a
  wounded animal spends 1.5× running. Replaces the old prey-only "tire" timer. Deer (7/s) are spent in ~12–14 s,
  wolves (4/s) last twice as long — so the pack closes in on a herd that outran it at first.
- **Running bites** (`AnimalLocomotion.desired`, ATTACK): on a target moving over 2.5 m/s the attacker keeps running
  through its windup, aimed where the body will be when the teeth land; a leap keeps pace with a runner but no leap
  goes faster than 1.4× the animal's run. No spring-back off running prey.
- **Dragged down** (`AnimalGrip._pulls_down`): prey held long enough goes down when the weight hanging on it is
  ≥ 70 % of its own (two wolves on a deer) or it is below 40 % health; then the "down" moves finish it.
- Arena camera follows the fight (biting, holding, held, down), not the middle of a scattering herd.
Result: hunts end in a kill in 19–36 s; the pack lands 5–13 of 8–24 bites (was 2–9 of 54–77); fastest body 11.5 m/s.
Still for later stages: pack roles and cutting off the escape (stage 6), the deer kicking or turning at bay,
herd mates scattering wider (stage 7/8), a dedicated hamstring-from-the-side approach.

## Stage 4 — contact and sync (2026-12-01)
Already in place from the contact pass: damage only in the live window when a striking part touches the body, one
hit per body per blow, the grip (attacker carried with the victim), bodies kept apart instead of popping.
Added:
- **Nothing through obstacles** (`AnimalCombat.clear_line`): a blow lands only if the line from the attacker's chest
  to the touching point is open (the ground and other animals do not block; rocks, trunks and buildings do).
- **Leaps and charges checked first** (`AnimalCombat._leap_clear`): a move with a lunge over 1 m is not chosen when
  its path is blocked at chest height or climbs more than 1.2× the animal's height; it picks another move.
- **Victim reacts to the side of the blow** (`Animal._recoil_v`): besides the head snap (BeastPosture) and the shove
  by mass, the body twists ~11° away from the side the blow came from, then squares up again.
- Arena: **O** puts seven boulders across the middle (SHOT_ROCKS=1 in AutoShot). Bench with boulders: 5 leaps refused
  for a blocked path (bear, smilodon, wolf), fights go on round the rocks. Cats' pounces reach ~12.5 m/s (plausible
  for a big cat; the trace's 12 m/s line was set for wolves).
Not done (needs clips): paired attacker+victim animations; directional hit-reaction clips (front/left/right/rear).

## Stage 5 — impact, wounds, stamina (2026-12-01)
- **Fatigue in a fight** (`AnimalCombat`): time between blows × (1 + 0.9 × how far below half its pool it is, + 0.3
  when below half health); blows hit softer when tired (to 70 %); spent or hurt it avoids long leaps (× 0.3); a winded
  beast cannot dodge; after a blow, winded against a beast, a wolf or a cat draws off to its ring for 1.5–3 s and a
  bear or a bull stands off another second.
- **Panting** (`BeastPosture.pant`): winded, or getting its breath back standing, the jaw opens on quick breaths and
  the head nods with them.
- **Wounds** (`Animal.wound_factor`): below half health its running falls to 70 % near death (fleeing too); stamina
  already costs 1.5× when wounded.
- **Impact by build** (`Animal.hit_impulse`, profile `stability`: deer 0.8 … mammoth 2.0): the shove (m/s) ÷ stability
  gives the reaction — under 0.5 a recoil; 0.5–1.2 a stumble (0.1–0.22 s); 1.2–4 a stagger (as before, breaks its own
  windup); 4 and over it is bowled over (ragdoll or collapse, then gets up). A blow carries the attacker's speed too
  (`strike_momentum`: mass × (1.6 + 0.25 × speed)): a charge or a running leap hits harder than a blow from a stand.
- Seen in the arena: the bear's swat bowls a wolf over; wolves hang on its legs; the bear, at ~40 % stamina, strikes
  less often. Bench: all 12 matches end normally; fastest bodies are the cats' own pounces (12–13 m/s).
Needs clips for a finished look: limp walk, exhausted idle, directional stumbles.

## Stage 6 — the pack (2026-12-01)
- **`world/animal_pack.gd`** (`AnimalPack`, static coordinator): the members of a pack on one foe get roles every
  0.4 s — nearest free place to each, keeping its last role unless another place is 2.5 m nearer; spent or badly hurt
  members are RECOVER (hang back, never go in). Each member keeps its own AI.
  - On running prey: LEAD on its heels, FLANK_L / FLANK_R alongside its haunches, CUTOFF 12 m ahead on its line to
    turn it, extra members CHASER. On the way out the flanks fan out to their own side (a V, not a bunch).
  - On a beast that stands: LEAD in front (the pack's leader preferred, holding its eye), flanks at its sides,
    CHASER at its rear. At most two go in at once (as before, `may_strike`).
- **One prey for the pack** (`AnimalPack.pack_prey`): members run down the animal their leader is on (the weakest,
  from the `pack_select` habit) instead of splitting over the herd.
- **Prey flees from every hunter on it** (`AnimalLocomotion._away_from_hunters`), the nearest most: a wolf ahead
  turns it back into the others.
- Arena label shows each member's role (`[lead]`, `[flank L]` …).
Result: in the deer hunt all three wolves take one deer, lead + both flanks; kills in 16–25 s (33–36 before) with
fewer bites; in the fights with big beasts all roles appear (lead, flanks, chaser, cut-off, recover).

## Stage 7 — big beasts and species behaviour (2026-12-01)
- **Weighing the fight** (`AnimalBrain._not_worth_it`, `give_up`): against a foe several times the whole pack's
  weight (×3), a predator breaks off when the foe is still above 60 % after 25 s (35 % after 45 s), or it is below
  half health against a foe above half; when the pack's leader breaks off, the pack goes with it. It runs, then
  leaves that foe alone for 90 s. Mammoth vs 4 wolves and rhino vs 3 wolves now end with the wolves giving up at
  ~32–34 s (were 90 s stand-offs); 3 wolves give up on the bear when it is clearly winning.
- **The lead feints** (`AnimalBrain.may_strike`): in front of a beast over 4× its weight that is watching it, the
  pack's lead does not go in: it holds the foe's eye while the flanks bite.
- **Prey at bay** (`AnimalBehavior._at_bay`, habit `at_bay`, now on deer too with `bay_s`): fleeing prey that is
  winded, held or below half health, with its attacker within 4 m, turns on it — any attacker, not only the player —
  for a few seconds (antlers, hooves), then runs again; not again for 8 s.
- Fights with any attacker no longer assume attack data a species may not have (deer): defaults for
  attack_windup / attack_range / attack_cooldown / damage.
- Arena judge: a side is beaten when all of it is dead or running; one standing its ground holds the field; if no
  one fights and no one runs for 6 s, they broke it off.
Already there per species (data habits): wolf pack_select; smilodon ambush + pounce bonus + drag; lion
crouch_stalk + sprint_limit + day_rest; bear forage + mock charges; rhino blind/straight charge; bison trample;
mammoth ring; deer freeze + zigzag; megaloceros at bay.
Needs art: bear rearing on its hind legs (no clip; a procedural lift would read as fake), deer kick clip, a
crocodile (model, rig, clips — the species does not exist).

## Stage 8 — an ecosystem without the player (2026-12-01)
- **Voices carry** (`Animal._carry`, `AnimalBrain.hear`): a roar, growl, cry of pain, attack, stamp or the sound of
  eating reaches every animal within its hearing × the voice's reach (roar ×2 … eating ×0.45). Prey looks up at a
  predator's voice (or one of its own kind crying out) and bolts when it is under 18 m; a hungry predator goes to see
  an animal in pain or one eating (a kill to take); a herd's bulls turn to a predator they hear.
- **A fight over a kill** (`AnimalBrain._take_kill`): a predator that comes for a carcass another kind is eating
  challenges them if its pack weighs at least 0.8× theirs, else leaves it; a pack defending a kill against a beast
  3× its weight gives it up at once (a kill is not worth dying over).
- **Territory** (`find_rival`): a bear, lion or smilodon (data `territory`) challenges another predator it can see
  within 4× that radius of its home ground, not only one that walks right up to it.
- Fixed on the way: the stage-2 brain/locomotion/combat split had loop variables named `a` shadowing the owner `a`
  (find_rival never found a rival in the open world, herd alerts, separation, foes around a sweep, retargeting).
- Arena (bench only, SHOT_BENCH=13,14): "Bear takes the wolves' kill" — a hungry bear 22 m off smells it, challenges,
  the wolves give the kill up within ~4 s; "Herd hears a fight" — 4–5 of 5 deer grazing 35 m off are alarmed or run.
The player is weighed by the existing perception (sight, smell, hearing, fire, grudges); a beast fighting another
still turns on the player when the player hurts it (take_damage sets its threat).

## Stage 9 — dust, splashes, impact sounds (2026-12-01)
- **Impact sounds**: new animal events `bite` (teeth going in, each tear of a grip), `strike` (paw, horns, tusks or
  hooves landing), `fall` (a body hitting the ground), `step` (the big beasts' stride at a run). Drop
  `<species>_<event>_NN.wav` into assets/audio/animals (README updated); until then stand-ins from the game's own
  sounds play, pitched down for heavier animals (`Sfx.IMPACT_STAND_IN`).
- **Dust** (`world/dust_fx.gd`, `DustFx.puff`): one pool of 14 one-shot emitters per world, reused round-robin
  (nothing created mid-fight), only within 70 m of the camera, at most 3 a frame; earth-coloured, lit, fading. On
  falls (when the limp body reaches the ground, a collapse, a landing from a toss), feet planted at the end of a
  leap, and under mammoths, rhinos, bison and bears at a run.
- **Dust is OFF** (`DustFx.ENABLED = false`): the user found the puffs exaggerated and ugly. The pool and the calls
  stay; only splashes over water play.
- **Splashes**: the same call over water makes a splash (WaterFx.disturb) — animals running through water, falls in
  it.
- Grass already parts round animals (meadow_grass "movers").
To check in stage 10: a limp lion lying on its side looked darker than it should on part of its body (shadow, or the
ragdoll's bone bases).
