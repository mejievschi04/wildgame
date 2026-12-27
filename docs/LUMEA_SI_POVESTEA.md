# Каменная Чаша: lumea și povestea

O singură lume: un tărâm închis între munți, cam 3,3 × 3,3 km de umblat. Nu e insulă și nu e o vale. Sunt bazine
mici, despărțite de creste și legate prin treceri. Afară nu se iese.

## Lumea

| Loc | Regiune (id intern) | Unde (x, z) |
|---|---|---|
| Lunca râului, tabăra jucătorului | `ossara` | -650, 620 |
| Pădurea Bătrână, lupi, Peștera Ursului | `tavren` | -1020, -260 |
| Lacul din mijloc | `meyra` | 150, 90 |
| Platoul înzăpezit, Colții Albi | `sakhal` / clan `north` | -120, -1010 |
| Podișul cioplitorilor în piatră | `kharum` | 1010, -330 |
| Pământul Roșu, obsidian | `ilmar` | 930, -1130 |
| Stepa mamuților | `steppe` | 170, 1010 |
| Pădurea caldă, Cenușiii, peștera „Чрево” | `varkai` | 1080, 640 |
| Tabăra Moartă | `aruun` | -1090, 1190 |

- `tools/bake_realm.py` scrie `data/world_layout.json` și `assets/terrain/realm/`. După bake: `--headless --import`.
- `tools/move_caves.py` a mutat o singură dată cele trei peșteri, cu dealul lor (`tools/reference/cave_hills.npz`).
  Nu se rulează a doua oară.
- `data/animal_ranges.json`: unde trăiesc turmele și haitele.
- Salvările de dinainte (`SAVE_VERSION` sub 3) nu se încarcă: hărțile lor nu mai există.

## Povestea

`data/story.json` spune pașii, `locale/strings.json` cuvintele, `world/story.gd` îi joacă în ordine. Felurile de pași
și cheile de text sunt descrise la începutul lui `world/story.gd`.

Clanul Tua e prins de o avalanșă. Noaptea vin Cenușiii, oameni care s-au hrănit cu oameni într-o iarnă fără sfârșit, și
o iau pe Nua, fata de șapte ani a fratelui mort. Jucătorul adună supraviețuitorii, câștigă două triburi și coboară după ea.

1. `white` tabăra, focul, prima noapte
2. `traces` urmele, Borg
3. `wolves` Pădurea Bătrână, Seia
4. `bear` desenele din Peștera Ursului
5. `night` Cenușiii atacă noaptea
6. `ashes` Tabăra Moartă; **alegere**: fugarul Tăcut
7. `tusks` Colții Albi, tigrul cu colți-sabie
8. `stone` cioplitorii, Pământul Roșu
9. `council` triburile la foc
10. `jungle` pădurea caldă, totemurile
11. `belly` peștera; **alegere**: Cel-care-hrănește
12. `home` acasă

Cele două alegeri dau patru finaluri. După final jocul merge mai departe. Cei salvați stau în tabără și dau ceva o dată pe zi.

Un capitol nou: un rând în `data/story.json`, cuvintele lui în `locale/`, apoi `TEST_ONLY=test_story`, care joacă toată
povestea și verifică fiecare loc.
