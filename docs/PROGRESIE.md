# Progresia de la prima zi (contract)

Ce era rupt:
- Kitul primei nopți ascundea tot în afară de topor și bandaj, dar HUD-ul cerea cuțit de silex, jupuit și pat. O noapte pierdută lăsa listele ascunse pentru toată sesiunea.
- Capitolele IV–VIII așteaptă `Chapter.note_step(id)`, pe care nu îl chema nimeni: povestea se oprea la MQ19.
- Linia capitolului acoperea mereu pașii campaniei care au termen (semnalul, nopțile de apărare).
- Cărbunele, cuprul, argintul, aurul, diamantul, calcitul și fildeșul nu intrau în nicio rețetă.

## 1. Prima noapte (`game/`)

`FirstNightKit` permite tot ce cer HUD-ul și MQ01–MQ05:
- rețete: `stone_axe`, `bandage`, `flint_knife`, `torch`, `spear`, `club`, `rope`, `meat_skewer`, `fish_skewer`
- piese: `campfire`, `canopy`, `leaf_bed`

Primele două din fiecare listă rămân pe loc. `FirstNight.limits_lists()` e adevărat doar până la răsăritul zilei 2, indiferent dacă noaptea a fost câștigată sau pierdută.

## 2. Obiecte, stații și rețete noi (`data/`, `locale/`)

Trepte: piatră (ziua 1) → banc de lucru (ziua 2) → tăbăcit (ziua 3) → cuptor și cupru (după aceea).

Stațiile sunt piese din `building_pieces.json` cu `class: furniture`: `workbench`, `tanning_rack`, `kiln`. Se pun din inventar, printr-un kit, ca focul: `workbench_kit`, `tanning_rack_kit`, `kiln_kit` (`category: placeable`, `place` = id-ul piesei, `max_stack` 1, grup de rețete `camp`).

| Rețetă | Ingrediente | Unealtă / stație |
|---|---|---|
| `workbench_kit` | wood 6, stick 6, rope 2 | tool_axe |
| `tanning_rack_kit` | stick 8, rope 2, bone 2 | stație `workbench` |
| `kiln_kit` | clay 8, stone 12, stick 4 | stație `workbench` |
| `leather_tanned` → `leather` ×3 | hide 2, calcite 1 | stație `tanning_rack` |
| `charcoal` ×3 | wood 2 | stație `kiln` |
| `copper_ingot` | copper 2, charcoal 2 | stație `kiln` |
| `copper_ingot_coal` → `copper_ingot` | copper 2, coal 1 | stație `kiln` |
| `copper_axe` | copper_ingot 2, stick 1, leather_strips 1 | stație `workbench` |
| `copper_knife` | copper_ingot 1, stick 1, leather_strips 1 | stație `workbench` |
| `copper_spear` | copper_ingot 1, stick 2, sinew_cord 1 | stație `workbench` |
| `arrow_obsidian` → `arrow` ×8 | obsidian 1, stick 2, fiber 2 | tool_knife |
| `amulet_gold` → `amulet` | gold 1, sinew_cord 1 | stație `workbench` |
| `amulet_silver` → `amulet` | silver 1, ivory 1, sinew_cord 1 | stație `workbench` |
| `amulet_diamond` → `amulet` ×2 | diamond 1, leather_strips 1 | stație `workbench` |

Obiecte noi: cele trei kituri, `charcoal`, `copper_ingot`, `copper_axe`, `copper_knife`, `copper_spear`, `amulet`, `obsidian`. Uneltele de cupru au etichetele celor de piatră, dar daune și durabilitate mai mari. `copper_spear` păstrează eticheta `spear`. `amulet` e marfă de schimb: intră în `wants` la toate facțiunile.

Nod nou: `obsidian` (`tool_hammer`, dă `obsidian`).

## 3. Lumea (`world/`)

- `get_stations_near` întoarce și `workbench`, `tanning_rack`, `kiln`.
- Cele trei piese au model, stadii de construcție și coliziune.
- `obsidian` are înfățișare și câteva zăcăminte la care se poate ajunge.
- `Chapter.hud_line()` întoarce `""` cât campania are un pas cu termen, ca HUD-ul să îl arate.
- Pașii din capitolele IV–VIII se citesc din starea reală a lumii, în `world/chapter_steps.gd`:

| Misiune | Pas → condiție |
|---|---|
| mq19 | `site`: un foc al jucătorului și 3 piese construite la cel mult 25 m de el |
| mq20 | `homes`: 2 locuințe (hut, house, longhouse) |
| mq21 | `craft`: banc de lucru construit; `tools`: o rețetă făcută la banc |
| mq22 | `store`: ladă sau depozit; `keep`: uscătorie sau afumătoare |
| mq23 | `fangs`: un prădător ucis sau 4 piese de gard în jurul taberei |
| mq24 | `members`: oameni primiți în tabără; `grow`: 12 piese construite |
| mq25 | `ridge`: jucătorul trece pe creasta munților |
| mq26 | `mammoths`: ajunge lângă mamuți |
| mq27 | `contact`: vorbește cu un om dintr-o facțiune |
| mq28 | `marsh`: intră în mlaștină; `wild`: intră în tundră sau junglă |
| mq29 | `obsidian`: are obsidian |
| mq30 | `routes`: harta descoperită destul; `trade`: un schimb făcut |
| mq31–mq36 | urmele, clanurile, apărarea și conflictul, din `factions`, `raids` și `campaign` |
| mq37–mq42 | iarna: acoperișuri, pereți, hrană, turmă, lemne, foc, furtună, din piese, inventar și vreme |
| mq43–mq48 | starea taberei, oamenii, relațiile, apoi `Endings` |

Orice pas trebuie să poată fi făcut într-un joc normal, fără ordine ascunsă.

## 4. Săpat și spart piatra

Cerut de utilizator: se sapă cu o unealtă de săpat, nu cu un băț; piatra are unealta ei, iar pietrele se sparg.

| Obiect | Etichete | Rețetă |
|---|---|---|
| `shovel` (lopată dintr-un omoplat) | `tool_dig`, `equippable` | bone 3, stick 1, rope 1; `tool_knife`; ziua 2 |
| `stone_pick` (târnăcop de piatră) | `tool_pick`, `equippable`, `weapon` | stone 3, stick 1, rope 1; `tool_hammer`; ziua 2 |
| `copper_pick` (târnăcop de cupru) | `tool_pick`, `equippable`, `weapon` | copper_ingot 2, stick 1, leather_strips 1; stație `workbench` |

- Pământul se sapă doar cu `tool_dig` (`GroundDig.action_for`). `digging_stick` rămâne pentru semănat, rădăcini și lut (`tool_hoe`); lopata ia și lutul.
- Nodul `rock` are `hit_tag: tool_pick`, `hit_yield: {stone: 2}` și nu se reface. Numărul de lovituri crește cu mărimea bolovanului (3–8); cuprul sparge de două ori mai repede. La ultima lovitură bolovanul crapă: dispare cu tot cu coliziune, sar așchii și praf, și poate da silex, cărbune sau cupru (`hit_bonus`).
- Stâncile de pe versanți (`Outcrops` din `vegetation.gd`) se sparg la fel, cu starea salvată. Faleza și peretele peșterii nu se sparg.
- Cu altă unealtă: lovitura sună a piatră, nu dă nimic și apare `NEED_TOOL_PICK`.
- Chei: `ITEM_*`, `ITEM_*_DESC`, `NEED_TOOL_PICK`, `NEED_TOOL_DIG`, `ACT_HIT_ROCK`.
- Modele: `SM_Item_shovel`, `SM_Item_stone_pick` (convenția `tools/blender/gen_items.py`). `copper_pick` ia forma celui de piatră, cu capul de cupru, prin `HandModels.COPPER_OF`.
