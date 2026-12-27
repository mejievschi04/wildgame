# Grafica WILDBOUND — audit, benchmark și revizie (2026-12-06)

Toate cifrele de aici sunt măsurate, nu estimate. Unealta folosită este turul `SHOT_TOUR` din AutoShot (`game/auto_shot.gd`).
O singură pornire a jocului trece prin mai multe locuri și ore. La fiecare oprire așteaptă 300 de cadre să se încarce
regiunea, apoi măsoară 150 de cadre: FPS, ms pe cadru, percentila 95, timpul GPU și CPU, draw calls, primitive.
Pentru un cost per efect, opririle `nume:same|efect` stau în același loc și opresc câte un singur element
(umbre, SSAO, iarbă, vegetație, copaci, teren etc.).

```
SHOT_TOUR="camp:save,0,0,10;c_veg:same|veg;forest:-2343,-2834,0,11;river:river,-1800,0,10" SHOT_WEATHER=clear \
godot --path . res://scenes/game.tscn -- --autoshot=/abs/out.png --shot-save=/abs/copie_salvare.json
```

`--shot-save` pornește dintr-o **copie** a unei salvări; AutoShot nu o scrie niciodată. Shaderele se verifică fără
ecran, cu `godot --headless --path . --script res://tools/_shcheck.gd`.

Hardware de referință: mașina utilizatorului, 1920×1080 pe tot ecranul, calitate medie, randare la 77 % (FSR2 la audit),
vsync pornit.

## 1. Audit: de ce jocul nu arăta profesionist

### Performanță (punctul de plecare: salvarea „slot1”, ziua 10, 147 de construcții)

| loc | FPS | GPU ms | CPU ms | primitive |
|---|---|---|---|---|
| tabăra jucătorului, 10:00 | 20,1 | 41,8 | 4,6 | 1,70 M |
| tabăra, apus 18:36 | 28,6 | 33,7 | 4,0 | 1,66 M |
| pădurea Tavren, 11:00 | 24,8 | 39,1 | 3,4 | 2,83 M |
| zona lacului | 59,5 | 15,9 | 3,0 | 0,76 M |
| zona nordică | 40,4 | 23,9 | 2,5 | 3,44 M |
| tabăra, noapte 23:00 | 31,7 | 30,6 | 3,7 | 1,40 M |

Jocul era limitat **în întregime de GPU**. Procesorul lucra 3–5 ms pe cadru. La sub 20 FPS, însă, motorul rula
până la 3 pași de fizică pe cadru (`max_physics_steps_per_frame=3`), așa că și scriptul se tripla. De aici cele
~11 FPS raportate în joc.

Cost măsurat per componentă (ms GPU economisite când elementul lipsește):

| element | tabără | pădure |
|---|---|---|
| Vegetation: tufișuri de pădure, ferigi, urzici, flori, puieți | ~9 | **~22** |
| copaci (TreeNode) | ~3,5 | ~8,5 |
| gazonul GPU (MeadowGrass) | ~4,5 | ~3 |
| SSAO | ~1,5 | ~2,6 |
| tufișurile adunabile (ResourceNode), după limitarea distanței | ~0 | ~0,8 |
| teren, cer, glow, NPC și animale | sub 0,5 fiecare | — |
| SSIL, dacă e pornit | — | +1,3 |
| SSR, dacă e pornit | — | +0,9 |

Cauzele găsite:

- **Tufișurile adunabile** (peste 6000 de ResourceNode, fiecare cu MeshInstance propriu de ~2000 de triunghiuri)
  se desenau până la 160 m, cu umbre: ~16 M de triunghiuri pe cadru, majoritatea sub ceață.
- **Plantele de pădure** erau un MultiMesh per bucată de 48 m. Godot decupează și alege LOD-ul unui MultiMesh
  dintr-o bucată, după punctul cel mai apropiat. Dacă o bucată atingea jucătorul, toate cele câteva sute de tufișuri
  (1300–3000 de triunghiuri, frunze cu alpha-cut, la înălțimea capului) se desenau la detaliu maxim până dincolo de 100 m.

### Imagine (capturile `before_*`)

- **Iarba pe grilă**: smocurile apăreau ca buline pe pământ gol, bej-kaki. Textura scanată „iarbă” este pământ uscat
  și rămânea 45 % vizibilă, iar zona întunecată de sub smocuri ținea doar 3–9 m.
- **Albastru de afiș**: cerul era cobalt la zenit și albastru saturat la orizont. Ceața de distanță lua 65 % din albastrul
  zenitului, așa că munții ieșeau albastru-cobalt saturat, în loc să pălească spre gri-albăstrui.
- **Umbre negre**: sub molizi, trunchiurile și solul erau negre. Contrastul era aplicat de două ori (AgX 1,36 plus
  ajustare 1,1, peste un LUT), iar SSAO avea intensitatea 1,7.
- **Ploaia nu lăsa urme**: solul se usca instant odată cu ultima picătură și nu existau bălți.
- Arinii (foioasele) par pătați și pixelați de aproape (cardurile de frunze au rezoluție mică). Rămâne de rezolvat.
- Iluminarea de noapte și apusul arată credibil. Apa are deja curgere, unde la intrare, refracție și spumă.
  Mâinile la persoana întâi au deja balans, inerție, respirație și reacție la aterizare.

## 2. Rezultat (turul `final3`, aceeași salvare, aceleași locuri)

Setări implicite noi: preset Mediu, SMAA, FSR 1.0 la 77 %, rezoluție dinamică pornită.

| loc | înainte FPS (GPU ms) | după FPS (GPU ms) | p95 după |
|---|---|---|---|
| tabăra, 10:00 | 20,1 (41,8) | **56,5** (15,6) | 22,2 ms |
| pădurea Tavren | 24,8 (39,1) | **48,1** (17,5) | 33,3 ms |
| tabăra, apus | 28,6 (33,7) | **57,7** (15,6) | 18,1 ms |
| râul | — | **51,1** (17,8) | 21,4 ms |
| tabăra, ploaie | — | **52,0** (16,7) | 20,4 ms |
| tabăra, noapte (`final1`) | 31,7 (30,6) | **60,0** (14,1) | 17,4 ms |
| zona nordică (`final1`) | 40,4 (23,9) | **60,0** (15,2) | 16,7 ms |
| tabăra, rezoluție fixă 77 % | 20,1 | 45,6 (20,5) | 23,6 ms |

Presetările superioare, măsurate în tabără la rezoluție fixă (`final1`): High 31,2 FPS, Ultra 27,5 FPS.
Acestea sunt pentru plăci video mai puternice. 60 FPS se atinge noaptea, la apus și în zonele deschise. În pădurea
deasă și lângă râu, jocul ajunge la 48–51 FPS: ținta de 60 **nu este atinsă peste tot** pe placa de referință.

### Ce s-a schimbat, pe etape

| etapă | problemă | soluție | fișiere |
|---|---|---|---|
| Benchmark | nu exista o măsurătoare repetabilă | tur `SHOT_TOUR` cu comutatoare per efect; `AutoShot.active()` blochează orice salvare în timpul turului | game/auto_shot.gd, game/game_session.gd, tools/_shcheck.gd |
| Lumină și atmosferă | cer cobalt, umbre negre, contrast dublu | cer pal, perspectivă aeriană spre gri-albăstrui, AgX 1,24, ambient mai luminos, radianța cerului incrementală la 128 (−1,8 ms) | world/day_night.gd |
| Teren | bej-kaki, „buline” de iarbă, sol uscat lucios | sward măsliniu sub raza gazonului, bălți după ploaie (umezeala se usucă treptat), specular uscat 0,12, normal/ARM citite doar sub 70 m | world/shaders/terrain.gdshader, world/weather.gd, project.godot |
| Vegetație | MultiMesh pe bucăți de 48 m desenat integral, 6000 de tufișuri până la 160 m cu umbre | celule de 16 m, distanțe per tip, plante mici la 60 % din raza ferigilor, puieți cu model complet de aproape, boabe cu LOD grosier | world/vegetation.gd, world/resource_node.gd, world/asset_lib.gd, world/tree_node.gd, world/far_forest.gd, world/meadow_grass.gd |
| Apă | — | deja avea curgere, refracție și spumă; doar SSR devine opțional | autoload/settings.gd |
| Vreme / particule | fumul devenea roz ziua | lumina focului colorează doar fumul tânăr; numărul de particule ține de setări; umbrele focului se opresc ziua | world/shaders/fire_smoke.gdshader, world/fire/fire_fx.gd, world/weather.gd etc. |
| Post-procesare | efecte fără opțiune | DOF și granulație opționale (implicit oprite); SSAO pe jumătate de rezoluție la Low/Medium. **Motion blur nu există în Godot 4.7** și nu a fost inventat | world/day_night.gd, world/shaders/film_grain.gdshader |
| Setări | o singură calitate | 4 presetări + umbre, distanță, vegetație, texturi, GI (SSAO/SSIL/SDFGI), ceață volumetrică, SSR, particule, DOF, granulație, upscaler (FSR 1.0/FSR2/MetalFX/biliniar), rezoluție dinamică | autoload/settings.gd, ui/settings_menu.gd, core/dynamic_resolution.gd, locale/strings.json |

Câștiguri măsurate, nu estimate:
- FSR2 → FSR 1.0: −5,4 ms.
- TAA → SMAA: −3,3 ms.
- SSAO scos din Mediu: −3,7 ms.
- Rezoluția dinamică: −5…−7 ms pe scenele grele. Nu urcă niciodată peste scara aleasă de jucător și nu coboară sub 62 % cu FSR 1.0.
- Fișierele de setări vechi care aveau exact vechile valori implicite (TAA, FSR2) trec la noile valori. Orice altă alegere a jucătorului se păstrează.

### Ce rămâne, sincer
- Pădurea deasă: ~17,5 ms GPU, iar p95 trece de 33 ms la încărcarea regiunilor. Costul principal rămâne fill-rate-ul frunzelor cu alpha-cut.
- Arinii au carduri de frunze de 1024×256 și par pătați de aproape. Trebuie un asset nou, cu licență verificată.
- Smocurile de iarbă încă se văd ca model repetat pe pajiște.
- Animalele, personajele și mâinile la persoana întâi nu au fost refăcute. Erau deja animate (balans, inerție, respirație).
- Testul `test_waterfalls_feed_the_rivers` pică, la fel ca înainte de această revizie.

## 3. Revizia II (Visual Polish & Performance Pass II)

Măsurătorile din această secțiune vin din același tur `SHOT_TOUR`. Turul are acum două unelte noi:

- Opriri `walk,x0,z0,x1,z1`: jucătorul aleargă cu 7 m/s pe o linie, cu încărcare reală de zone.
- Linia `TOURX`: mediană, P99, 1 % low, numărul de cadre peste 33,3 ms, cel mai lung cadru, cel mai lung pas al vegetației (cu numele lui), RAM, VRAM și numărul de noduri.

Jurnalul `perf_log.csv` înregistrează acum, în fiecare secundă:

- `veg_step_max`: cel mai lung pas de construcție a vegetației, cu numele lui;
- `over33`: numărul de cadre peste 33,3 ms.

`PERF_LOG=0` oprește scrierea jurnalului, ca verificările paralele să nu-l suprascrie pe al unei sesiuni de joc.

### TASK 08: cascada și râul principal (defect funcțional)

**Cauza exactă.** `assets/terrain/world_layout/height.bin` nu conține albia râului principal la izvor. Calculul
offline, făcut direct pe fișierul de înălțimi cu aceeași interpolare ca `ForestWorld.bake_height`, arată:

- la baza cascadei solul este la +6,35 m, iar apa la 0 m;
- pe linia râului, primii ~80 m au solul la 0…+7 m;
- canalul existent e deplasat ~15 m spre vest și se reface abia după ~100 m.

Râurile de vest și de est sunt săpate corect (−1,65 m). Unealta de bake (`tools/bake_reference_world.py`,
`cut_features`) descrie albia corectă de la izvor. Fișierul livrat nu corespunde însă cu ea. Cel mai probabil a fost
rescris de `tools/lay_mountain_paths.py` dintr-o copie mai veche (`/tmp/height.bin.bak`). Ipoteza nu poate fi
confirmată, pentru că pe mașină nu există Python. Testul avea deci contractul corect, iar implementarea era greșită.

**Corecția.** `ForestWorld._cut_river_heads()` rulează la încărcarea terenului, înainte de coliziune, vegetație și
cascade. Aplică profilul transversal al albiei din `cut_features` pe primii 160 m ai fiecărui râu:

- doar coboară terenul, niciodată nu-l ridică;
- se îmbină cu malurile între 10 și 38 m de la mal;
- se estompează pe ultimii 50 m.

Hash-ul terenului include o revizie, ca forma copacilor îndepărtați și harta să se recalculeze. Testul nu a fost
modificat.

**Teste noi** (`tests/test_world.gd`):

- `test_rivers_run_on_from_every_waterfall`: pentru fiecare râu, albia rămâne sub apă pe 600 m de la cascadă,
  peste mai multe chunk-uri de teren; fiecare bazin al cascadei este apă deschisă.
- `test_river_heads_are_deterministic`: tăierea rulată a doua oară nu schimbă nimic, iar o cascadă reconstruită
  aterizează pe aceeași buză și aceeași bază. Testul nu folosește un seed fixat.

Simularea offline pe terenul real arată cel mai înalt punct al albiei în primii 600 m:

| râu | înainte | după |
|---|---|---|
| MainRiver | +6,42 m | −1,65 m |
| WestRiver | −1,65 m | −1,65 m |
| EastRiver | −1,65 m | −1,65 m |

### TASK 02: sacadări la încărcarea zonelor

**Cauza exactă**, din jurnalul unei sesiuni reale de 24 de minute:

- 6,1 % din secunde au avut un cadru de peste 50 ms;
- 58 din 86 dintre ele coincid cu construcția vegetației, restul subsistemelor rămânând constante;
- instrumentarea pe pași (`veg_step_max`) a arătat vinovatul: `_place_forest_floor`, adică tufișurile, urzicile,
  florile și puieții unei bucăți de 48 m, care dura **137–147 ms** dintr-o bucată, oricât de mic era bugetul pe cadru.

**Soluția** (`world/vegetation.gd`):

- `_place_forest_floor` poate fi reluat: lucrează cel mult 2 ms, apoi își pune continuarea în coadă, cu același
  RNG, aceleași încercări, aceleași plante și aceleași ID-uri;
- fiecare MultiMesh construit în timpul streamingului e un pas separat;
- bucățile spre care merge jucătorul (1,5 s înainte) sunt cerute și ordonate de la punctul în care va fi;
- o bucată se eliberează abia când e la o bucată întreagă în afara ferestrei (histerezis);
- construcția imediată (pornire, teleport, teste) rămâne neschimbată.

Plasarea și ID-urile salvate sunt identice: RNG-ul pasului e propriu fiecărei bucăți, iar MultiMesh-urile nu
folosesc RNG.

| traversare pădure, 600 m la 7 m/s, rezoluție fixă 77 % | înainte | după |
|---|---|---|
| cel mai lung pas al vegetației | 147 ms (`_place_forest_floor`) | 18 ms (`_place_ground_cover`) |
| mediană | 23,3 ms | 24,5 ms |
| P99 | 57,7 ms | 51,2 ms |
| 1 % low | 16,2 FPS | 17,7 FPS |
| cadre > 33,3 ms | 227 / 3395 | 210 / 3358 |
| RAM / VRAM la final | 1212 / 2566 MB | 1063 / 2509 MB |

Cadrele peste 33 ms rămase în traversare nu mai vin din vegetație: cel mai lung pas e 18 ms. Ele vin din limita GPU
la rezoluție fixă (~22 ms medie). La întoarcere, pe aceeași linie (bucățile deja eliberate și refăcute),
cifrele sunt aceleași: P99 51,8 ms, 222 de cadre peste 33 ms. Rezultatul cu rezoluție dinamică e mai jos.

### TASK 01: pădurea deasă, costul pe straturi

Aceeași poziție în pădurea Tavren, la 11:00, rezoluție fixă 77 %. GPU-ul variază ±2 ms între rulări.

| ascuns | GPU ms |
|---|---|
| nimic | 20,9 |
| coroanele detaliate (< 34 m) | 23,1 (în zgomot) |
| coroanele LOD (34–105 m) | 19,2 |
| umbrele copacilor | 18,2 |
| toți copacii (alt tur) | 13,0 |
| vegetația, inclusiv copacii (alt tur) | 9,8 |

Niciun strat al copacilor nu domină. Costul e suma frunzelor cu alpha-cut de la toate distanțele, plus umbrele.
Cu rezoluția dinamică (setarea implicită), aceeași poziție dă **51,5 FPS** (GPU 16,5 ms). Ținta de 60 FPS în pădurea
deasă **nu este atinsă** pe placa de referință fără a reduce vizibil densitatea pădurii. Asta ar schimba
gameplay-ul (acoperire, vizibilitate), deci n-am redus-o.

Cu rezoluția dinamică, adică setarea implicită din joc (turul `p2c`):

| loc | FPS | GPU ms | mediană | P99 | 1 % low | > 33 ms |
|---|---|---|---|---|---|---|
| pădurea deasă, pe loc | 47,7 | 17,7 | 20,5 | 31,0 | 29,1 | 1 / 150 |
| traversare pădure, dus | 45,2 | 18,3 | 20,8 | 49,6 | 18,4 | 157 / 3873 |
| traversare pădure, întors | 46,0 | 18,0 | 20,0 | 48,2 | 18,8 | 155 / 3947 |

Ținta P99 ≤ 25 ms **nu e atinsă** în traversarea pădurii dese. Cel mai lung pas al vegetației e acum 16 ms. Restul
cadrelor lungi vin din GPU: rezoluția dinamică are nevoie de ~0,5 s ca să reacționeze când intri într-un desiș.

Alte opriri (rezoluție fixă 77 %, turul `p2`):

| loc | FPS | P99 ms |
|---|---|---|
| poiana de la tabără | 46,3 | 24,7 |
| lacul cu arini | 60,0 | 18,1 |
| cascada | 59,1 | 21,9 |
| așezarea nordică | 59,8 | 18,7 |

Lupta cu animale, explorarea continuă și sesiunea de 30 de minute nu au fost rulate ca tururi automate. Pentru ele,
singura sursă e jurnalul sesiunii tale de 24 de minute, de dinainte de aceste corecturi. Cifrele lui sunt în
secțiunea TASK 02.

### TASK 03: arinul

**Diagnostic.** Frunzele arinului foloseau `T_LeavesCard_D.png`, o textură generică de frunze de 1024×256: fără normal
map, fără roughness, fără formă de frunză de arin. Ca import, ea era necomprimată și fără mipmap-uri.

**Soluția.** Un atlas original, procedural, pentru *Alnus glutinosa*, generat de `tools/alder/gen_alder_atlas.js`
(seed fix, determinist), la 4096×1024 (numărul de pixeli al unui 2048²):

- frunze obovate, cu vârful retezat, margine dublu serată, nervură mediană și 6–8 nervuri laterale drepte;
- frunze mature verde închis, câteva tinere galben-verzui, câteva cu margini brunificate sau găuri de insecte;
- crenguțe cu lenticele.

Hărți: `T_AlderLeaves_D` (BC7 de calitate înaltă, mipmap-uri, margini alpha corectate), `T_AlderLeaves_N` (normal map
OpenGL), `T_AlderLeaves_ORM`. Shaderul frunzelor ajustează pragul alpha după mipmap, ca să nu se subțieze coroanele
la distanță. Normal map-ul și roughness-ul sunt citite doar sub 35 m.

Imaginile folosite: niciuna descărcată. ambientCG LeafSet001 (CC0) a fost evaluat și respins, pentru că specia nu e
precizată. Creditul e în `docs/ASSET_CREDITS.md`; proiectul nu are un fișier `THIRD_PARTY_ASSETS.md`.

**Verificare vizuală.** Captură la 9 m, sub cer înnorat cu ploaie (vremea salvării): coroane fără halouri sau găuri
de alpha, cu silueta de frunze rotunjite. Frunzele individuale nu au fost judecate în lumină directă.

### TASK 04: poiana

**Cauza aspectului de grilă.** Fiecare smoc își alegea forma după locul lui în câmpul mobil de ±20 m din jurul
camerei, deci modelul se repeta la fiecare 40 m.

**Soluția** (`world/shaders/grass_cards.gdshader`):

- **identitate fixă în lume:** fiecare smoc are o cheie de identitate legată de poziția lui reală, plus un decalaj
  aleator de 0,9× spațierea;
- **densitate pe trei scări de zgomot:** câmpuri, pâlcuri și petice de sol gol;
- **măști:**
  - pantă: pe pantă iarba e mai rară și mai scundă;
  - umiditate: lângă apă iarba e mai înaltă și mai verde;
- **șase forme de smoc:** normal, îngust și înalt, lat și jos, aplecat, rar și mic;
- **culoare și vânt:** nuanță per smoc și un val de vânt coerent în direcția vântului.

Totul rămâne în shader, pe același MultiMesh, fără noduri per smoc.

**Verificare vizuală.** Captura de la tabără: fără repetare vizibilă, cu petice de sol gol și smocuri de forme
diferite.

### TASK 05: animale

**Ce s-a schimbat:**

- **Inerție după masă** (`animal_locomotion.gd`): accelerație și frânare scalate cu (90/masă)^0,2, mai puțin la
  feline. Mamutul are 0,45, rinocerul ~0,54, bizonul 0,65, ursul ~0,70; lupul, cerbul și felinele rămân la fel.
  Atacurile nu sunt afectate.
- **Strat de viață** (`beast_posture.gd`, sub 45 m de cameră):
  - respirație pe piept, cu perioada după masă;
  - coadă cu undă întârziată, mai amplă în mers și cu o lovitură periodică;
  - urechi care tresar la 2–8 s și se ciulesc când animalul e alert.

**Audit și modele de înlocuit manual:**

- **Rinocer:** o singură textură de 512².
- **Mamut:** 64 000 de triunghiuri, fără LOD separat.

Toate rig-urile au oase pentru coadă, urechi, picioare și maxilar, plus 7–10 animații.

### TASK 06: oameni

Corpurile sunt sculptate (generate în Tripo) și puse pe scheletul lui `SK_Human_SapiensM`, cu toate clipurile lui:

| Model | Cine |
|---|---|
| `SapiensM` | Борг, nordicii; foaia `white`: Хольм |
| `SapiensF` | Сейа, nordicele (foaia `second`) |
| `NeanderthalM`, `NeanderthalF` | Kharum, Тихий, Ирса |
| `Grey` | Cenușiii (varkai) |
| `Chief` | Кормящий |
| `Ura`, `Nua` | Ура, Нуа |

- `tools/blender/rig_tripo_people.py`: exportul brut din `art_source/tripo/` (în afara git) → corp de 16–22 mii de
  triunghiuri, greutăți, clipuri, părți tăiate, texturi. Articulațiile fiecărui corp sunt în tabelul `PEOPLE`.
- `tools/blender/paint_people.py`: a doua foaie (alt păr, alte piei), ca un trib să nu fie o singură față.
- `HumanNPC.BODY_STYLES` alege model, scară, nuanță și foaie. Materialele sunt partajate între cei îmbrăcați la fel.

**Limitare:** fețele nu au forme de expresie (`expr_*`); `wanted_expression()` rămâne pentru corpuri care le vor avea.

### TASK 07: mâini și arme

Exista deja:

- profiluri de prindere per armă (`data/viewmodel/*.tres`: cuțite, bâtă, sulițe, topor, torță, secera, piatra);
- arcul, cu poziționare proprie;
- inerție, balans, respirație, sprint, echipare, retragerea lângă perete, ținere cu două mâini, ochire și recul la
  impact.

Nou (`player.gd`, `_material_of` și `_after_impact`): lovitura reacționează diferit după suprafața lovită.

| suprafață | reacție |
|---|---|
| lemn | lama mușcă, rămâne prinsă și e smulsă, ca înainte |
| carne | se înfundă, mai mult la lovitura mortală |
| piatră și teren | lama nu intră: brațul se izbește și ricoșează, imaginea tresare (respectă „reduce motion”) |
| tufișuri | lama trece prin ele aproape fără oprire |

Gameplay-ul nu se schimbă: daunele, uzura și cooldown-urile rămân aceleași, doar animația urmării diferă.
