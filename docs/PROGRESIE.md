# Progresia de la prima zi (contract)

Povestea și capitolele vechi au fost scoase; cea de acum e în `LUMEA_SI_POVESTEA.md`.

Ce era rupt:
- Kitul primei nopți ascundea tot în afară de topor și bandaj, dar HUD-ul cerea cuțit de silex, jupuit și pat. O noapte pierdută lăsa listele ascunse pentru toată sesiunea.
- Cărbunele, cuprul, argintul, aurul, diamantul, calcitul și fildeșul nu intrau în nicio rețetă.

## 1. Prima noapte (`game/`)

`FirstNightKit` permite tot ce cer HUD-ul și primul capitol:
- rețete: `stone_axe`, `bandage`, `flint_knife`, `torch`, `spear`, `club`, `rope`, `meat_skewer`, `fish_skewer`
- piese: `campfire`, `canopy`, `leaf_bed`

Primele două din fiecare listă rămân pe loc. `FirstNight.limits_lists()` e adevărat doar până la răsăritul zilei 2, indiferent dacă noaptea a fost câștigată sau pierdută.

### Primele 30 de minute

| Minut | Ce se întâmplă | Unde |
|---|---|---|
| 0–1 | Noaptea atacului: jucătorul e la pământ, Серые o iau pe Нуа. `E` sare peste. Nu se salvează. | `game/opening.gd`, pornit de `Game.new_game()` |
| 1–5 | Ora 16:00: Ура, toporul, focul | `data/story.json`, misiunea `white` |
| 5–10 | Серый rănit: `spare` (spune unde e tabăra, minte în 40% din cazuri), `end` (lasă o bâtă), `flee` | `story.gd` `_on_judged` |
| 10–20 | Noaptea: `spare` = lupul, `end` = 2 oameni, `flee` = 3 oameni | `story.gd` `_mind_first_night` |
| 20–30 | Fumul de la apus, tabăra (3 oameni; 4 după `flee`; 5 dacă a mințit), Дар liber | misiunea `smoke`, `world/smoke_sign.gd` |

Cât țin `white` și `smoke` (`Story.leads()`), lista de treburi din HUD tace și nu pornesc atacuri la întâmplare. După `smoke` șansa atacurilor scade la 60%. Дар e un `Companion` (`world/companion.gd`): urmează, luptă, cade fără să moară, e salvat în `story.mates`.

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

## 4. Săpat și spart piatra

Cerut de utilizator: se sapă cu o unealtă de săpat, nu cu un băț; piatra are unealta ei, iar pietrele se sparg.

| Obiect | Etichete | Rețetă |
|---|---|---|
| `shovel` (lopată dintr-un omoplat) | `tool_dig`, `equippable` | bone 3, stick 1, rope 1; `tool_knife`; ziua 2 |
| `stone_pick` (târnăcop de piatră) | `tool_pick`, `equippable`, `weapon` | stone 2, stick 1, rope 1; `tool_hammer`; ziua 2 |
| `copper_pick` (târnăcop de cupru) | `tool_pick`, `equippable`, `weapon` | copper_ingot 2, stick 1, leather_strips 1; stație `workbench` |

- Pământul se sapă doar cu `tool_dig` (`GroundDig.action_for`). `digging_stick` rămâne pentru semănat, rădăcini și lut (`tool_hoe`); lopata ia și lutul.
- Nodul `rock` are `hit_tag: tool_pick`, `hit_yield: {stone: 2}` și nu se reface. Numărul de lovituri crește cu mărimea bolovanului (3–8); cuprul sparge de două ori mai repede. La ultima lovitură bolovanul crapă: dispare cu tot cu coliziune, sar așchii și praf, și poate da silex, cărbune sau cupru (`hit_bonus`).
- Stâncile de pe versanți (`Outcrops` din `vegetation.gd`) se sparg la fel, cu starea salvată. Faleza și peretele peșterii nu se sparg.
- Cu altă unealtă: lovitura sună a piatră, nu dă nimic și apare `NEED_TOOL_PICK`.
- Chei: `ITEM_*`, `ITEM_*_DESC`, `NEED_TOOL_PICK`, `NEED_TOOL_DIG`, `ACT_HIT_ROCK`.
- Modele: `SM_Item_shovel`, `SM_Item_stone_pick` (convenția `tools/blender/gen_items.py`). `copper_pick` ia forma celui de piatră, cu capul de cupru, prin `HandModels.COPPER_OF`.

## Oameni cu treabă

Cerut de utilizator: nimeni nu stă degeaba, iar dușmanii din drum sunt și ei prinși cu ceva.

- **Ocupații** (`world/chore_pose.gd`, `ChorePose`): 16 feluri (`chop`, `knap`, `scrape`, `cut`, `pound`, `roast`, `sharpen`, `eat`, `warm`, `drink`, `dig`, `fish`, `pick`, `haul`, `watch`, `search`), fiecare cu unelte în mână, sunet și obiecte pe jos. Mâinile sunt mutate prin IK peste clipul de bază, ca la `BowPose`.
- **Tabere** (`world/human_npc.gd`): cine șade, lucrează sau culege are o ocupație; paznicul din turn scrutează zarea. Un om ocupat observă mai greu (`BUSY`), iar arma stă lângă el.
- **Oamenii din poveste**: câmpurile `chore` și `chore_seated` din `data/story.json`. Se opresc din lucru când vorbești cu ei.
- **Cete întâlnite pe drum** (`world/bands.gd`, `Bands`): taie lemne, tranșează un cerb, stau la foc (uneori cu un prizonier), cară, pescuiesc, sapă sau se bat cu alt trib. Una singură odată, la 78–104 m în față, după 130 m de mers și 150 s de pauză; niciodată lângă casă, așezări, peșteri sau locul misiunii. Când unul te vede, lasă toți lucrul.
- Un om nou în `Bands` primește treaba prin `errand`: o listă de opriri făcute cu `Bands.stop(at, face, chore, time, carry)`.
