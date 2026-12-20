# Relief și apă | Râurile și masivul nordic

## Malurile și văile

Pe toate cele trei râuri, vegetația urmărește intersecția albiei cu nivelul apei. Stuful ocupă marginea udă, iar iarba și arbuștii apar în pâlcuri pe malul mai înalt. Aceste plante sunt decorative. Folosesc o secvență aleatorie separată de resursele care se pot culege. Materialul solului variază orientarea și poziția texturilor de iarbă în coordonate fixe ale lumii. Pe terenul jos, culoarea trece gradual de la pietriș la verdele mai închis al pajiștii de lângă apă.

În dreptul cotului estic apar două terase joase. Pe râul principal un pinten mai înalt înaintează spre exteriorul cotului. Modificările versanților se estompează pe măsură ce distanța laterală față de ax se apropie de 160 m. Valea vestică își păstrează profilul din jurul taberei. După aceste schimbări, toate cele 3.769 de probe pe axele râurilor și cele 311 puncte ale pâraielor au fundul sub apă.

## Încărcarea în mers

Terenul păstrează cel mult 14 porțiuni de plasă recent descărcate pentru întoarceri scurte. Editarea terenului invalidează porțiunile afectate. Vegetația folosește o grilă de 64 m pentru a verifica doar construcțiile apropiate și reutilizează cele două mostre de biom la plasarea plantelor. Cele șase teste de integrare au inclus coliziunea vârfului, continuitatea râurilor și cascadelor, revenirea pe terenul din cache, invalidarea după editare și persistența resurselor.

Pentru a reproduce măsurătorile cu Godot în PATH, din directorul proiectului se rulează

```powershell
godot --path . --windowed --resolution 960x540 --audio-driver Dummy res://tools/valley_benchmark.tscn -- valley
```

Scena de diagnostic mută camera și jucătorul între patru puncte, dezactivează VSync și salvează capturile în `user://`. În jurnal, `LOAD` indică timpul până la terminarea terenului apropiat, apoi timpul total până la golirea cozilor de teren și vegetație. După încă o secundă, `READY` măsoară 120 de cadre cu camera fixă. Mutarea instantanee între regiuni solicită încărcarea întregii ferestre. Cifrele nu estimează durata unei deplasări normale pe jos.

### Rezultate după încărcarea completă

Godot 4.7.2, GTX 1060 6 GB, 960 × 540. În proba inițială, cele trei văi încă aveau vegetație în lucru la limita de 1.200 de cadre. În ultima probă toate cele patru zone s-au încărcat complet.

| Zonă | Teren apropiat | Total cu vegetație | Cadre până la terminare | Mediană / P95 după încărcare |
|---|---:|---:|---:|---:|
| EastRiver | 1,01 s | 14,02 s | 580 | 25,18 / 44,94 ms |
| MainRiver | 1,01 s | 13,58 s | 608 | 25,44 / 47,31 ms |
| Nord | 1,31 s | 2,41 s | 123 | 9,32 / 10,85 ms |
| WestRiver | 0,99 s | 8,65 s | 403 | 21,49 / 29,13 ms |

Rămân două probleme de performanță. În nord cel mai lent cadru în timpul încărcării a durat 404 ms. În est și în centru vegetația a continuat să se încarce peste 12 s după ce terenul a fost gata. La închiderea scenei, Godot a semnalat trei obiecte și o resursă încă în uz.

## Extinderea pe cele trei râuri

Profilul asimetric, bancul de pietriș, bolovanii și curentul diferențiat acoperă trei coturi, în total 1.170 m. În afara lor variază adâncimea pe porțiuni scufundate ale albiei. Primii 600 m din avalul izvoarelor, zona lacului principal și vadurile puțin adânci sunt protejate de această variație. Cota suprafeței rămâne fixă.

| Râu | Interval Z detaliat | Bolovani | Adâncime exterior / interior | Curent exterior / interior | Triunghiuri pe tot râul |
|---|---|---:|---|---|---:|
| WestRiver | −848 … −448 | 6 | 2,96 / 0,66 m | 1,89 / 0,51 m/s | 9.084 |
| MainRiver | 501 … 929 | 4 | 2,68 / 0,71 m | 1,87 / 0,59 m/s | 6.532 |
| EastRiver | 396 … 738 | 4 | 2,84 / 0,73 m | 1,90 / 0,54 m/s | 7.048 |

Valorile sunt măsurate la mijlocul fiecărui cot, la X −7 și +4 m față de ax. Geometria apei folosește 41 de vârfuri pe secțiune lângă bolovani, 9 în restul cotului și 2 în afara lui. Totalul scade de la 44.104 la 22.664 de triunghiuri pentru toate trei suprafețele. Densitatea depinde de poziția pe râu, nu de distanța față de cameră.

## Masivul nordic

`world/northern_range.gd` modifică înălțimile în jurul punctului X 200, Z −3704 înaintea construirii coliziunilor. Două vârfuri secundare flanchează creasta principală. Ravena se lărgește spre baza sudică. Pantele abrupte expun roca, iar pe cele intermediare apar pete de grohotiș. Pentru comparație, camera este la (145, 610, −3130) și privește spre (200, 610, −3704).

Maximul eșantionat a crescut de la 776,86 la 1.011,13 m. Testul de coliziune la vârf a trecut. Pe grila de 16 m, 1.987 din 250.000 de probe au pante de peste 45°. În celulele masivului, detaliile din scanări au limita de vizibilitate la 640 m, cu o zonă de tranziție de 140 m.

## Verificarea randării

Godot 4.7.2, Vulkan Forward+, GTX 1060 6 GB, fereastră de 960 × 540, fără VSync. Am eșantionat câte 90 de cadre după 2,5 s de la mutarea camerei. Referința include deja geometria optimizată pe WestRiver. Coturile noi și masivul nordic lipsesc din referință. Valorile sunt în milisecunde, cu mediana și percentila 95 pentru fiecare poziție.

| Poziție | Referință | Cu ambele coturi și creasta | După simplificarea pietrișului și limitarea stâncilor |
|---|---:|---:|---:|
| WestRiver | 23,73 / 36,16 | 22,23 / 35,76 | 22,09 / 33,62 |
| MainRiver | 17,42 / 45,04 | 16,59 / 42,06 | 17,08 / 39,23 |
| EastRiver | 18,17 / 30,32 | 19,70 / 49,28 | 20,16 / 46,11 |
| Nord | 14,21 / 202,86 | 15,33 / 231,96 | 15,09 / 208,62 |

Pe EastRiver, P95 depășește pragul propus de +5%. În nord apar cadre foarte lente și în referință. Probele scurte includ încărcarea zonei și nu izolează costul GPU. Următoarea verificare trebuie să separe încărcarea de deplasarea continuă pe teren deja încărcat. La ieșire Godot a raportat trei obiecte și o resursă încă în uz.

## Proba implementată pe WestRiver

Cotul se află între Z −848 și −448, la circa 125 m est de tabăra de început. Din X −3138, Y 2,2, Z −659 privim spre X −3153, Y 0, Z −644. Se văd pragul de pietriș, canalul adânc de pe malul opus și bolovanii. Pentru imaginea de ansamblu ridicăm camera la X −3132, Y 35, Z −693.

| Secțiune la Z −648 | Poziție față de ax | Înălțime teren față de apă | Viteză apă |
|---|---:|---:|---:|
| Exterior | −7 m | −2,96 m | 1,89 m/s |
| Ax | 0 m | −1,10 m | |
| Interior | +4 m | −0,66 m | 0,51 m/s |
| Pietriș | +10 m | +0,21 m | |

La ambele capete adâncimea centrală rămâne 1,65 m. Codul din `world/river_bend.gd` modifică în memorie terenul comun randării și coliziunilor. Lasă liberă vărsarea valley_brook. Canalul CrossingFalls se sapă ulterior pentru a traversa bancul de pietriș. Bolovanii au coliziuni convexe. Pietrișul mic este decorativ. Pozițiile restaurate prin `restored_position` sunt ridicate până la noul teren dacă ar fi sub el.

În zona detaliată, viteza pentru shader provine din `water_current`. UV2 transportă intensitatea locală a efectului și masca de spumă. Pe cele trei râuri au fost verificate orientarea și aria triunghiurilor. Mai rămân comparațiile pe ploaie, la scufundare și pe preseturi diferite.

## Situația dinaintea probei

În capturile locale existente `review_river-sm.png` și `review_ridge-sm.png` din `.tmp_probe`, râul pare un canal, iar versanții dintre pădure și vârfurile albe formează o bandă aproape uniformă. Sunt observații din imagini mai vechi. Trebuie refăcute cadrele în versiunea curentă înainte de comparații vizuale.

Am măsurat terenul încărcat de Godot 4.7.2 după corecțiile din `ForestWorld._load_bake()`. Valorile sunt în metri. P10, P50 și P90 descriu limita inferioară a celor 80% centrale, mediana și limita superioară.

| Râu | Secțiuni | Lățime P10 / P50 / P90 | Adâncime pe ax P10 / P50 / P90 | Cel mai lung interval Z la 1,65 m ± 1 cm |
|---|---:|---|---|---|
| WestRiver | 1.232 | 25,50 / 28,25 / 31,00 | 1,65 / 1,65 / 1,65 | −2158 … 3997 |
| EastRiver | 1.217 | 27,25 / 30,00 / 32,25 | 1,65 / 1,65 / 1,65 | −2085 … 3995 |
| MainRiver | 1.320 | 30,50 / 33,50 / 36,25 | 1,65 / 1,65 / 6,67 | 175 … 3995 |

- La fiecare 5 m pe Z, axul era sub cota apei. Lățimea se măsoară perpendicular pe curs, la pas de 25 cm, până la primul teren uscat de fiecare parte. Pe MainRiver, 289 de secțiuni fără ambele maluri în raza suprafeței râului sunt în elipsele lacurilor. Sunt excluse doar din lățimi. Adâncimea de 6,67 m include lacul.
- Cele patru pâraie din `streams.json` au 311 puncte verificate, fără urcări în aval sau fund deasupra apei în punctele respective. Mai trebuie verificate segmentele dintre puncte și racordurile cascadelor generate separat.
- Pe grila de 16 m a văii, maximul eșantionat e 776,86 m la X 200, Z −3704. Doar 791 din 250.000 de probe depășesc 45° pe o bază de 8 m. Asta descrie terenul întregii văi. Stâncile 3D și munții de fundal sunt separate. Proporția nu este o țintă artistică.

## Plan inițial și criterii pentru extindere

| Prioritate | Problemă și cauză | Intervenție și verificare |
|---|---|---|
| P0 · albie | În `tools/bake_reference_world.py`, `cut_features` aplică același profil cu fund la −1,65 m. Oscilația malului schimbă lățimea, dar lasă centrul plat. | În cot, mutăm zona adâncă spre exterior și construim o limbă de pietriș pe interior. Racordăm progresiv la profilul vechi la ambele capete. Verificăm secțiunile la intrare, apex și ieșire, inclusiv coliziunea. |
| P0 · curent | În `world/forest_world.gd`, `_build_water_channel` pune două vârfuri pe secțiune la circa 15 m, aceeași viteză pe ambele margini și cota fixă +0,025 m. `water_current` deja încetinește spre margini. | Adăugăm eșantioane transversale în zona pilot. Derivăm direcția și viteza vizuală din același profil ca înotul, cu conversie la intervalul shaderului. Verificăm o zonă lentă lângă pietriș și curent mai rapid în exterior. Păstrăm cota apei până când volumele, gheața și înotul pot urma o pantă comună. |
| P1 · contact | `water.gdshader` are spumă de mică adâncime, valuri și efecte la cascade. Lipsește legătura locală între obstacolele din cot și traseul spumei. | Grupăm blocuri la baza malului erodat, pietriș sortat pe plajă și vegetație deasupra benzii umede. Spuma se desparte la bolovani și se stinge în aval. Control la nivelul ochilor, din apă și de sub apă. |
| P1 · munți | Există eroziune, rocă triplanară, stânci 3D și zăpadă pe fundal. În panoramă se pierd văile intermediare. | Dinspre vale spre X 200, Z −3704, comparăm același cadru cu ceața redusă și cu `CLIFFS_OFF=1`, separat. Dacă reapar văile, ajustăm atmosfera. Dacă silueta rămâne uniformă, modelăm o șa, un pinten și grohotiș la baza abruptului. Verificăm trecerea prin limita de vizibilitate a stâncilor și contactul cu pădurea îndepărtată. |
| P2 · lac și cascade | Elipsele confirmă suprapunerea geometrică posibilă. Continuitatea vizuală în mișcare rămâne de verificat. | Urmărim MainRiver până la lac și fiecare cascadă de la prag la bazin. Căutăm suprafețe care pâlpâie, muchii expuse, salturi de curent și schimbări bruște de sunet la scufundare. |

## Când extindem proba

1. Salvăm cadre identice înainte și după, cu aceeași cameră, vreme și oră. Filmăm cotul de sus, traversarea de pe pietriș și privirea din apă spre malul abrupt. Repetăm la prânz și pe ploaie, pe Medium și Ultra.
2. Comparăm profilul la Z −848, −648 și −448. La mijloc trebuie să se distingă malul jos și canalul adânc. La capete nu acceptăm trepte. Repetăm auditul și verificăm vadurile, intrările în peșteri, locurile de pescuit și salvările din zonă înainte de regenerarea globală.
3. Rulăm testele de râu, cascade și teren din `tests/test_world.gd`. Comparăm timpul de cadru P95 pe același traseu și memoria după 20 min. Propun ca prag inițial cel mult 5% în plus la P95 pe aceeași configurație.

## Repetarea măsurătorilor

Din rădăcina proiectului, cu executabilul Godot în PATH, rulăm

```powershell
godot --headless --path . res://tools/audit_relief.tscn
```

Liniile `RELIEF` descriu harta de bază. Instrumentul nu încarcă o salvare, nu măsoară randarea și nu modifică terenul pe disc. Un rezultat `open` semnalează o secțiune de inspectat, fără a demonstra singur că lipsesc poligoane de apă.
