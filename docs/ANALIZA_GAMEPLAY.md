# Analiză gameplay — ce era slab și ce s-a reparat (2026-12-06)

Ținta: o buclă de supraviețuire jucabilă cap-coadă, în spiritul The Forest: aduni, construiești, mănânci,
te aperi noaptea, mori și te întorci, explorezi peșteri, iar tabăra ta contează.

## 1. Probleme găsite

| # | Problemă | De ce conta |
|---|---|---|
| 1 | **Moartea = doar „Încarcă salvarea" sau meniu.** `respawn_point` era salvat la fiecare somn, dar nu era folosit nicăieri. | Viziunea cere reapariție la tabără cu pierderea unei părți din resurse. Fără asta, o moarte ștergea progresul de la ultima salvare. |
| 2 | **Nicio armură, nicio haină.** Izolația era o constantă fixă (`INSULATION := 4.0  # clothing items later`). Pielea, tendoanele, fâșiile de piele și acul de os nu aveau la ce folosi. | Lupta cu raiderii și cu prădătorii nu avea nicio progresie defensivă; tundra rece nu putea fi pregătită. |
| 3 | **Cadavrele inamicilor nu puteau fi percheziționate** (ieșeau din grupul `interactable` la moarte). | Un raid bătut nu aducea nicio recompensă în afară de sulița scăpată. |
| 4 | **Peșterile erau goale** — doar adăpost de vreme. | Explorarea nu avea recompensă. |
| 5 | **Zidurile jucătorului erau invincibile la raiduri.** Raiderii doar le ocoleau; doar `_scar_the_camp` strica o singură piesă. | Palisada, reparația și apărarea bazei nu aveau miză. |
| 6 | **Mâncarea nu se strica niciodată.** | Stelajul de uscat și afumătoarea nu aveau niciun rost: carnea crudă/gătită ținea la nesfârșit. |
| 7 | **După primele două săptămâni de obiective, jocul nu mai dădea nicio direcție.** | Jucătorul nu știa ce urmează. |
| 8 | **Teste deja picate** înainte de orice schimbare: modul de lipire `face` al scării lipsea din validare; nume de variabile de mediu luate drept chei de traducere; testul de texturi ale copacilor nu știa de shaderul de scoarță; testul focului verifica căldura chiar în clipa aprinderii; testul corpului jucătorului citea animația înainte ca acesta să aterizeze. | Suita de teste nu mai putea semnala regresii reale. |

## 2. Ce s-a făcut

### Armură și haine (`core/inventory.gd`, `core/item_data.gd`, `player/player.gd`)
- Slot nou **„purtat"** (`Inventory.worn`), salvat în savegame; categoria de obiecte `clothing`.
- Câmpuri noi pe obiecte: `armor` (fracțiunea din lovitură preluată) și `insulation` (°C).
- `Player.take_hit` trece lovitura prin armură (`_armor_absorb`): armura preia partea ei, se uzează proporțional cu lovitura și se rupe când i se termină durabilitatea. Reduce și șansa de sângerare.
- Izolația hainelor intră în modelul de temperatură.
- Obiecte noi (se fac cu acul de os):
  - **Armură din piei** — 25% protecție, +3 °C (2 piei, 2 fâșii de piele, 1 sfoară de tendon)
  - **Armură din oase** — 45% protecție, +1 °C, grea (8 oase, 3 fâșii de piele, 2 frânghii)
  - **Mantie de blană** — 10% protecție, +9 °C (3 piei, 2 sfori de tendon)
- Inventarul arată obiectul purtat (eticheta „Надето"), cu butoanele Îmbracă / Dezbracă / Aruncă și barele Protecție / Căldură; HUD-ul arată armura purtată și uzura ei.

### Moarte și reapariție (`game/game_session.gd`, `ui/death_screen.gd`, `player/player.gd`)
- Ecranul de moarte are acum **„Trezește-te în tabără"** (opțiunea principală).
- Te trezești la ultimul pat în care ai dormit; dacă n-ai dormit nicăieri, lângă focul sau adăpostul tău; altfel, la start. Trec 4 ore.
- Armele, uneltele și hainele rămân la tine; **restul poverii rămâne unde ai căzut**, marcat pe hartă (waypoint). Raidul în curs se retrage.
- Revii cu 60% viață, fără sângerare și fără alte stări, cu un minim de foame și sete.

### Percheziționarea cadavrelor (`world/human_npc.gd`)
- Orice om căzut poate fi percheziționat o singură dată („Обыскать тело"): bunuri ale clanului său, fibre, tendoane, cremene și uneori un bandaj, carne uscată, frânghie sau piele. Raiderii poartă mai mult.

### Cache-uri în peșteri (`world/forest_world.gd`)
- În fundul fiecărei peșteri e o ascunzătoare. Peștera Kharum ascunde, printre altele, un **ac de os** (cu el poți coase armuri pe loc); grota Varkai ascunde o armură din piei. Prima ascunzătoare găsită adaugă o intrare în jurnal.

### Asediul raiderilor (`world/human_npc.gd`)
- Un raider care, în luptă, dă iar și iar de zidul, ușa sau gardul jucătorului îl lovește (9 daune la ~2 s) până îl dărâmă, în loc să-l ocolească la nesfârșit. O palisadă rezistă cam o jumătate de minut în fața unui grup: îți dă timp, nu siguranță — trebuie reparată.

### Alterarea mâncării (`core/inventory.gd`, `world/building_piece.gd`)
- Carnea și peștele cruzi sau gătiți se strică în timp (`spoil_days`: carne crudă 1,5 zile, pește crud 1 zi, carne gătită 3 zile, pește gătit 2,5 zile, frigăruile la fel). Cea mai veche bucată se strică prima, apoi celelalte, tot mai repede.
- Se transformă în **carne stricată** (85% șanse de otrăvire).
- **Carnea uscată nu se strică** — stelajul și afumătoarea au acum rost. În depozit mâncarea se strică de două ori mai încet.
- Inventarul arată „Prospețime" pentru mâncarea perisabilă; prima stricare adaugă un sfat în jurnal.

### Al treilea set de obiective: „Ține-ți tabăra" (`ui/hud.gd`)
După a doua săptămână: îmbracă o armură sau o mantie · fă un arc și 5 săgeți · ridică o palisadă (4 segmente) · găsește ascunzătoarea dintr-o peșteră · respinge un raid.

### Vocile raiderilor, ca în The Forest (`core/sound_synth.gd`, `autoload/sfx.gd`, `world/raids.gd`)
În The Forest canibalii se aud înainte să se vadă: își strigă unii altora prin pădure, chicotesc și latră scurt
cât te înconjoară, urlă când se reped și țipă când cad. Aici la fel:
- Patru sunete de voce sintetizate (puls glotal + formanți de vocale, câte 4 „oameni" diferiți fiecare):
  **chemarea** („hu-HOOO", se aude până la ~180 m), **pălăvrăgeala** (lătrături scurte cu clicuri), **strigătul de război**
  (urlet care urcă și se frânge), **țipătul** la moarte.
- Apropiere: unul strigă, altul răspunde (noaptea de la ~160 m, ziua de la ~90 m) + subtitrare „Перекличка в лесу".
- Pândă: chemări și pălăvrăgeală la 3–7 s. Atac: fiecare raider urlă, eșalonat. Fentă: un urlet. Retragere: o chemare.

### Cadavrele: cărate și arse, altfel boală (`world/corpses.gd`, `world/body_bundle.gd`, `player/player.gd`)
- Orice om căzut (R, ținut apăsat) se **ia pe umăr**: mers la 62%, fără sprint, fără arme. Ce avea la el vine cu el.
- Cu corpul pe umăr: **E pe un foc aprins = „Бросить тело в огонь"** (focul arde mai mult), sau **R = îl lași jos**.
  Corpul lăsat jos rămâne acolo și e salvat în savegame.
- Corpurile putrezesc: după o jumătate de zi apar muștele; cine stă la <14 m de unul putrezit poate lua
  **„Болезнь"** (7 minute, scade viața încet, rezistența se reface la jumătate). Leac: fiertură de ierburi sau cataplasmă.
- Raiderii căzuți lângă tabără nu mai dispar când pleci: rămân acolo și putrezesc până îi arzi.

### Vremea: ploaie mai rară, cer care se acoperă întâi (`world/weather.gd`, `world/day_night.gd`, `world/shaders/sky.gdshader`)
- Înainte: lanțul de stări ajungea în „ploaie" de câteva ori pe zi, iar norii și ploaia apăreau deodată în 90 s.
- Acum: vremea senină ține 5–12 ore, ploaia vine doar dintr-un cer înnorat, iar după o ploaie urmează
  **1–3 zile secetoase** (salvate în savegame). Ploaia începe doar când norii au acoperit cerul și se oprește
  înainte să se rupă norii; norii se adună încet (~2,5 ore de joc).
- Cer acoperit: stratul de nori se închide într-un plafon gri, cu burți mai întunecate; soarele și albastrul
  dispar, umbrele devin slabe și moi, lumina ambientală scade.

### Pini adevărați din scanări Poly Haven (`tools/blender/scan_tree.py`, `world/asset_lib.gd`)
- Pinii procedurali (`SM_Pine_0N`) aveau o coroană-„ghem" întunecată pe o tulpină goală.
- Acum pinii sunt cei din scanarea CC0 **pine_tree_01** (Rob Tuytel, Rico Cilliers): două exemplare (15 m și 20 m).
  Din fiecare s-a descărcat doar copacul respectiv (cereri parțiale, nu pachetul de ~1 GB). Trunchiul și crengile reale
  sunt simplificate (~5–6k triunghiuri), iar cele 4–7 milioane de triunghiuri de ace sunt înlocuite cu carduri puse exact
  unde stau acele în scanare, texturate cu un atlas copt din smocuri reale de la vârful crengilor. LOD-ul păstrează
  doar trunchiul (~800 tr.) și ~1,5–2,4k de carduri.
- Scanările brute stau în `art_source/` (ignorat de git și, prin `.gdignore`, de Godot). Modelele procedurale vechi
  rămân pe disc.

### Idoli din cadavre (`world/effigy.gd`, `player/player.gd`, `world/raids.gd`)
- Cu un corp pe umăr și 6 bețe: E ținut apăsat = **„Поставить идол"**. Corpul e legat pe o cruce de pari în fața ta.
  Idolul nu putrezește și se salvează.
- Cu o torță în mână îl poți aprinde: arde o jumătate de zi, apoi rămâne un schelet carbonizat care se poate reaprinde.
- Raiderii care se apropie de tabără (sub 45 m de tine): un idol **aprins** îi întoarce din drum (țipăt, subtitrare);
  fiecare idol **stins** are 25% șanse să-i sperie (cel mult 60%). Dacă trec pe lângă un idol aprins (sub 25 m), fug.
  Un raid întors de idol contează ca raid respins.

### Moralul raiderilor (`world/raids.gd`)
- Căpetenia (cel cu torța) cade: 60% șanse să fugă toți; altfel urlă și atacă furioși.
- Doi oameni căzuți la mai puțin de 15 s unul de altul (într-un grup de 3+): restul o rup la fugă.

### Colector de ploaie (construcție, tabăra)
- 4 bețe, o piele, o sfoară de tendon. Pielea întinsă strânge apă când plouă pe ea (nu sub acoperiș): se umple în
  câteva ore de ploaie (max. 4 porții). Umpli un burduf gol cu **apă curată** (nu trebuie fiartă) sau bei direct
  (+30 sete). Se leagă de noua vreme: ploaia e mai rară, deci apa strânsă trebuie păstrată.

### Teste
- Suită nouă `tests/test_survival_loop.gd` (8 teste): armură și haine, armura care absoarbe și se uzează, alterarea, reapariția cu povara lăsată pe loc, percheziționarea, cache-urile din peșteri, asediul, al treilea set de obiective.
- Reparate 4 dintre testele vechi picate (vezi punctul 8).

## 3. Ce rămâne (propuneri pentru pașii următori)

1. **Povestea din viziune** nu e încă în joc: Enar, supraviețuitorii Aruun, reaprinderea vetrei sacre, eliberarea avanposturilor, liderii clanurilor. Bucla de supraviețuire stă acum în picioare; următorul pas mare e primul arc narativ (prima noapte → urmele uneltelor → Enar → prima tabără).
2. **Pericol în peșteri**: un bârlog de urs sau de lupi în fundul peșterii, ca ascunzătoarea să aibă un preț.
3. **Fast travel / reapariție la avanposturi** — după ce avanposturile pot fi eliberate.
4. **Iconițele** armurilor, ale mantiei și ale cărnii stricate sunt desenate procedural (`tools/gen_clothing_icons.gd`); merită înlocuite cu iconițe pictate, ca restul.
5. **Corpul jucătorului** nu arată armura purtată (doar inventarul și HUD-ul).
6. Testul `test_waterfalls_feed_the_rivers` pică din cauza datelor de relief coapte (cascada râului principal nu cade în bazin) — se rezolvă din `tools/gen_terrain.py`, nu din cod.
7. Echilibrare din joc: daunele de asediu, durata de viață a cărnii și cât lași la moarte sunt valori de pornire.
