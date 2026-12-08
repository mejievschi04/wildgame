# Peșteri

Sistemul subteran pornește de la o singură peșteră demonstrativă, **Peștera celor Trei Focuri** (`three_fires`), cum
cere vertical slice-ul (§22). Nu sunt generate alte peșteri până nu e validată aceasta în joc.

## Arhitectura

Geometria e „coaptă” dinainte dintr-un plan scris de mână și dintr-un seed. Nu există o grilă voxel globală și nimic
nu se generează la rulare.

| Componentă (specificație) | Unde e |
|---|---|
| CaveDefinition | `world/cave/cave_definition.gd` + `world/cave/defs/three_fires.tres` (Resource) |
| CaveGenerator | `tools/gen_cave.py`: SDF deformat (tuneluri, camere, puțuri, coloane, pod natural) → surface nets pe 0,5 m, bucăți de 16 m |
| Planul peșterii (camere, conexiuni, recuzită) | `data/caves/three_fires.json` |
| CaveManager | `world/cave/cave_system.gd`: interogări (podea, apă, cer, temperatură, umezeală), salvare, construcții, marcaje |
| CaveStreamingManager | `world/cave/underground_cave.gd`: bucăți decodate pe fire de lucru, cel mult 2,5 ms/cadru pe firul principal, preîncărcare la 140 m, descărcare la 420 m |
| CaveVisibilityManager | `underground_cave.gd` (`update_visibility`): ce camere se văd din camera curentă (PVS calculat la bake) |
| CaveRoom / CaveConnection | `meta.json`: camere cu PVS, reverb, temperatură; traseul principal și traseele laterale |
| CaveMaterialLibrary | `world/cave/cave_materials.gd` + `world/shaders/cave_rock.gdshader` (7 straturi PBR) |
| CaveLightingController | `world/day_night.gd` (`_apply_underground`) + lumini din `cave_dressing.gd` |
| CaveAudioZone | `world/cave/cave_audio.gd`: reverb pe cameră, surse poziționale, atenuare între camere, pași pe podea |
| CaveWaterSystem | lac, pârâu, cascadă (`cave_dressing.gd`), `water.bin`, curent în `forest_world.gd` |
| CavePopulationManager | rezidenții din definiție (`cave_dressing.gd`), comportamentul de vizuină în `world/animal_behavior.gd` |
| CaveResourceSpawner | recuzita din plan: ocru, calcită, silex, fildeș, oase, torțe vechi (`CaveFind`) |
| CaveSaveState | `CaveSystem.save_state()`: peșteri descoperite, animale ucise, marcaje, ocrul rămas; lucrurile luate prin `save_id` |
| Efecte | `world/cave/cave_fx.gd`: praf în raza de lumină, picături, ceață pe lac, respirație în frig, pietricele |

## Ce s-a făcut în această rundă

- **Teste** (`tests/test_underground.gd`, 22 de teste): planul, camerele, toate traseele (căutare pe grila podelei, cu
  trepte urcate cu pull-up sau cu frânghie), roca de sub traseu, jucătorul pus pe traseu, două ieșiri, întunericul
  din adânc, temperatura, apa, cascada, formațiunile pe rocă, streamingul repetat, vizibilitatea pe camere,
  vizuina, salvarea, construcțiile, pull-up-ul, ursul și torța, marcajele cu ocru.
- **Defecte găsite de teste și reparate în geometrie** (planul refăcut și peștera recoaptă):
  - crawl-ul spre sanctuar avea 1,12 m de rocă deasupra într-un loc, iar corpul ghemuit are 1,15 m: sanctuarul nu
    se putea atinge;
  - crawl-ul se oprea înaintea sanctuarului, cu un perete de rocă între ele;
  - nicio trecere între sanctuar și camera de înmormântare (s-a adăugat pasajul `burial_way`);
  - `fall_way` (deasupra cascadei) era la 15 m deasupra cavernei, fără niciun drum: are acum o frânghie.
- **Stalagmite**: unele aveau baza îngropată în podea la baza cascadei (generatorul o lua de pe alt nivel al grilei).
  `CaveDressing.mite_base` le pune pe podeaua reală.
- **Construcții în peșteri**: nimic prin tavan sau prin pereți, nimic în apa peșterii, podea plană sub tot, focul
  cere loc pentru fum, iar fundația se așază pe podeaua peșterii, nu pe dealul de deasupra.
- **Urcare pe margini** (pull-up): ținut săritura și înainte lângă o margine între 0,55 m și 1,95 m. Fiecare punct al
  mișcării e verificat liber pentru un corp ghemuit, deci camera nu trece prin rocă. Ieșirea de pe frânghie nu mai
  sare dintr-un cadru în altul.
- **Roca udă alunecă** pe pantă, cu avertisment pe ecran înainte să conteze.
- **Vizuina**: ursul mârâie înainte să atace, se retrage în fața torței cât are loc în spate și atacă prin torță
  când e încolțit.
- **Pași** pe piatră, pietriș, noroi și nisip, după podeaua camerei.
- **Marcaje cu ocru** pe pereți (o bucată de ocru face 4), păstrate în salvare.
- **Lumina la gura peșterii**: ambientul lumii nu mai e tăiat cât timp camera vede o deschidere (roca își ia oricum
  ambientul după bake), deci afară rămâne luminos privit dinăuntru.
- `THIRD_PARTY_ASSETS.md`: sursele și licențele texturilor peșterii.

## Runda din 8 decembrie 2026: capturi din joc și benchmark

Peștera a fost parcursă în joc (`SHOT_TOUR` pe `scenes/game.tscn`, 24 de opriri și traseul principal mers de la un
cap la altul), la ora 13 și la ora 23. Capturile sunt în `docs/caves_captures/` (cele cu `before_` sunt dinaintea
reparațiilor).

### Defecte găsite în capturi și reparate

| Ce se vedea | Cauza | Reparația |
|---|---|---|
| Ieșirile păreau „noapte” din interior; din afară intrarea A nu se vedea deloc (`before_mouthA_look_out`, `before_roof_terrain_wall`) | Masca găurii din teren e 0/1 în bake, citită ca textură L8 (1 → 1/255); shaderul taie doar peste 0,5, deci heightmap-ul nu era tăiat niciodată: dealul trecea prin ambele guri și peste horn | `CaveSystem._set_terrain_hole` scrie 255 și lărgește masca cu 2 celule (copia dealului din bake acoperă 6) |
| Obiecte care luminau singure în întuneric (oase, piei, apa, cascada, ceața) | Ambientul cerului tăiat global doar 45% cât timp camera „vede cerul”, iar soarele rămânea aprins în caverna cu horn | O sondă de interior întunecată pe fiecare cameră (`CaveDressing._darkness`); ambientul lumii nu mai e tăiat când se vede o deschidere; recuzita peșterii e pe un strat pe care soarele și luna nu îl luminează (`SUNLESS_LAYER`) |
| Lacul verde-albastru în beznă | Apa adâncă avea culoare proprie emisivă (`deep_color`) | Apa adâncă nu emite nimic: e neagră, lucește doar unde o atinge o lumină |
| Torța ardea pereții apropiați (`before_crawl_torch`) | Adaptarea la întuneric (×2,3) se aplica și luminii torței | Ochii se închid la loc când e o flacără aproape (torța în mână, un foc la sub 9 m) |
| Afară, noaptea, privit din peșteră, părea zi | Aceeași adaptare ×2,3 peste noaptea jocului | Adaptarea depinde de lumina zilei: noaptea nu se adaugă nimic |
| Raza de lumină din horn nu exista | Shaderul e `unshaded` și scria în `EMISSION`, care nu se folosește fără iluminare | Scrie în `ALBEDO`; conul pornește 10 m în horn, cu margini moi |
| Pătrate și „piramide” tari în ceață și praf (`before_cavern_glow`) | Particulele foloseau textura de zgomot pătrată | Textură moale, rotundă (`CaveMaterials.puff_texture`) și estompare lângă rocă |
| Ceață albăstruie luminoasă în tuneluri | Culoarea ceții de adâncime se întuneca după tăierea ambientului, nu după adâncime | Se întunecă după cât de adânc e ochiul |
| Mii de `SCRIPT ERROR` în timpul turului | `AnimalBrain` lucra cu o amenințare deja eliberată | Amenințarea eliberată se uită la începutul lui `think()` |

### Optimizare

Fiecare bucată de peșteră are acum un `OccluderInstance3D` făcut din roca ei, iar occlusion culling e pornit în
proiect. Din interior, roca ascunde pădurea, dealurile și taberele, în afară de ce se vede printr-o deschidere.
Măsurat A/B, aceleași opriri:

| Oprire | fără occlusion | cu occlusion |
|---|---|---|
| Afară, pădure (referință) | 27,1 ms | 26,9 ms |
| Joncțiunea (vede gura A) | 28,5 ms, 760 draw calls | 27,3 ms, 499 |
| Spre gura B | 27,3 ms, 1058 draw calls | 23,4 ms, 415 |
| Spre gura A | 1009 draw calls | 351 |

Ce mai costă lângă guri e vegetația și copacii de afară (ascunse, cadrul coboară la plafonul de 60 Hz). E problema
generală a pădurii, nu a peșterii: în pădure, afară, cadrul e la fel de scump.

### Benchmark final (Apple M4, Metal, fereastră 1600×900, vsync la 60 Hz)

| Zonă | Mediană | P99 | 1% low | Cadre > 33,3 ms |
|---|---|---|---|---|
| Afară lângă gura A (referință) | 22,9 ms | 23,3 ms | 42,9 FPS | 0 |
| Afară lângă gura B (referință) | 33,8 ms | 34,6 ms | 28,9 FPS | — |
| Gura A privită din interior, tunelul, amurgul | 16,7 ms | 16,7–17,0 ms | 59–60 FPS | 0 |
| Joncțiunea / spre gura B | 22,5 / 23,3 ms | 22,7 / 23,6 ms | 42,8 / 41,5 FPS | 0 |
| Toate camerele din adânc (vizuina, crawl, sanctuar, înmormântare, coborârea, inundata, caverna, raza, cascada, urcarea, galeria de sus) | 16,7 ms (plafonul vsync) | 16,7 ms | 60 FPS | 0 |
| Traseul principal mers cap-coadă, cu torța (8076 de cadre) | 16,7 ms | 35,2 ms | 27,2 FPS | 94 (1,2%), maxim 38,1 ms |

RAM ~0,9 GB, VRAM ~2,8 GB, constante pe tot turul. Timpul GPU nu se poate citi pe Metal (raportat 0); fără vsync
(o rundă anterioară, plafon 145 Hz) camerele din adânc mergeau la 6,9 ms. Cadrele peste 33 ms din traseu apar lângă
guri, unde se vede pădurea.

### Teste

`test_underground.gd`: 24 de teste (4 noi: gurile taie heightmap-ul, întunericul camerelor, adaptarea ochilor,
raza din horn), toate trec rulate singure. În suita completă, pe `main` erau deja 13 eșecuri, toate în afara
peșterii (wildlife, animal_ai, trees, combat, farming, survival_loop) și `test_bear_den_fits_a_bear`, care număra și
urșii din lumile testelor anterioare, încă neeliberate. `test_wolf_head_guards` pică și pe `main` când rulează după
primele 14 fișiere: e o dependență de ordine, nu o regresie.

## Determinism

`tools/gen_cave.py` a rulat pe Windows (Python-ul din Blender 5.3, numpy 2.3) peste același plan: geometria,
`meta.json` și `water.bin` ies identice cu bake-ul făcut pe macOS, iar culorile vârfurilor diferă cu cel mult 1/255
(rotunjire între platforme). Cu alt seed (9241), generatorul face o peșteră validă: 97 de bucăți, 152 937 de
triunghiuri, 1014 stalactite, 346 de stalagmite.

## Ce nu e făcut

- **Peșterile de gheață** și celelalte familii ca peșteri separate: există o singură peșteră, care combină calcar,
  râu, vizuină, urme umane și cavernă mare. Gheața are nevoie de un plan nou, de materiale de gheață (texturi cu
  licență verificată) și de o trecere artistică.
- **Generare procedurală pentru mai multe peșteri** în lume: generatorul merge pentru orice plan și orice seed, dar
  planurile se scriu de mână.
- Lilieci vizibili, rozătoare, insecte, NPC-uri în peșteri (liliecii sunt doar sunet).
- Obsidian, sare: geologia acestei peșteri (calcar) nu le justifică.
- LOD pe mesh-urile peșterii: întreaga peșteră are ~154k triunghiuri, iar camerele nevăzute nu se desenează.
- Sunetele sunt sintetizate (placeholder). Au nevoie de înregistrări și de o trecere audio făcută de un om.
- Lângă guri cadrul rămâne la costul pădurii de afară (~23 ms): optimizarea vegetației ține de pădure, nu de peșteră.

## A doua rundă din 8 decembrie: forma pasajelor, picturile, caverna mare

Problemele găsite în capturile primei runde, rezolvate și verificate în joc:

- **Pasajele nu mai sunt țevi** (`climb.jpg`, `twilight_in.jpg`, `descent.jpg`). Fiecare tunel se umflă și se
  strânge pe lungime, se abate de la linia desenată, iar pereții se înclină: mai lat la tavan (un tub peste canionul
  lui) sau la podea (o fisură). Câmpul `irregular` din plan reglează cât; implicit 1 la tuneluri și 0,5 la guri.
  Relieful pereților e pe măsura pasajului: stratele de calcar adâncite 30 cm sunt o poliță într-o sală, dar un tavan
  pătrat într-un crawl de 1 m, așa că scad în pasajele mici. Pungile de dizolvare cresc în pasajele mari.
- **Camera de înmormântare nu mai e o cutie** (`burial.jpg`, `burial_inside.jpg`). Pasajul spre ea face un cot și e
  mai jos, iar camera are nișe și umflături (`irregular` la camere). Văzut drept, prin pasajul drept, conturul lui
  încadra o „ușă”.
- **Picturile se văd** (`sanct_paint.jpg`, `sanct_signal.jpg`, `sanct_hands.jpg`). Panoul turmei e redesenat în
  felul picturilor paleolitice: contur de cărbune dintr-o mișcare, mai gros pe spinare și întrerupt pe alocuri, ocru
  frecat, burta umbrită cu negru. Sunt un cerb uriaș cu coarne palmate și cocoașă, cai cu coamă, un bizon cu barbă.
  Săgeata, semn modern, a devenit un șir de puncte roșii și un chevron. Pigmentul e mai opac. Cauza principală era
  însă alta: panoul de 3 m stătea pe un perete curb și doar 21% din rocă era în adâncimea decalului. Generatorul caută
  acum, în jurul locului cerut, peretele cel mai plat pe toată lățimea picturii (relief ≤ 0,4 m), iar decalul are
  ±1 m adâncime.
- **Caverna mare se vede ziua** (`cavern.jpg`). Lumina zilei care cade pe lac și pe podea urcă pe pereții apropiați
  și pe tavanul din jurul hornului (`SkyBounce`, cu umbre, ca să nu treacă prin rocă în pasajele vecine). Pereții
  departe rămân întunecați, iar noaptea totul e negru. Intensitatea e `CaveDressing.BOUNCE`.

Generatorul are acum și o greșeală prinsă: distanța față de axa unui tunel trebuie să numere și partea de-a lungul
axei, altfel fiecare tunel continuă în linie dreaptă prin deal (gaura din teren crescuse de la 777 la 2721 de
celule). Apa nu mai umple locurile unde tavanul coboară în ea (cel puțin 25 cm de aer deasupra).

## Necesită intervenție artistică

Picturile rupestre (procedurale), sunetele, forma formațiunilor, lumina din caverna mare și de la guri, ceața de pe
lac și praful din rază trebuie văzute și reglate în joc de un om.
