Acționează ca un Senior Godot 4 Developer, Technical Animator și First-Person Gameplay Designer, specializat în jocuri survival realiste.

Analizează și îmbunătățește sistemul existent de poziționare, manipulare și animare a armelor, uneltelor și obiectelor ținute în mâinile personajului din WILDBOUND.

Calitatea vizuală și senzația de utilizare trebuie să fie inspirate de Far Cry Primal, The Forest și Green Hell.

IMPORTANT: Proiectul conține deja modele 3D de arme, unelte și personaje. Reutilizează modelele și animațiile existente. Nu genera modele noi și nu înlocui inutil sistemele funcționale.

## 1. Auditul sistemului existent

Analizează:

- First-person controller.
- Camera3D și ierarhia nodurilor.
- Modelele mâinilor și scheletul personajului.
- Poziția, rotația, scara și pivotul fiecărui obiect.
- Sistemul de echipare și dezechipare.
- Animațiile existente.
- Sistemul de atac și colectare a resurselor.
- Problemele de clipping.
- Problemele de sincronizare dintre mâini și obiecte.

Identifică și remediază cauzele poziționării incorecte, nu doar simptomele vizuale.

## 2. Sistem First-Person Viewmodel

Creează sau îmbunătățește un sistem centralizat pentru obiectele ținute în mâini.

Separă logic:

- Camera Pivot.
- Viewmodel Root.
- Hand Rig.
- Weapon Socket.
- Right Hand Grip.
- Left Hand Grip.
- Weapon Sway.
- Movement Bob.
- Recoil.
- Animation Controller.
- Obstacle Avoidance.

Armele nu trebuie să fie poziționate arbitrar în raport cu camera.

Utilizează puncte de atașare și transformări locale configurabile pentru fiecare obiect.

## 3. Poziționarea naturală a mâinilor

Implementează puncte de prindere GripPoint pentru fiecare armă și unealtă.

Cerințe:

- Palma trebuie să atingă mânerul.
- Degetele trebuie să înconjoare natural obiectul.
- Degetul mare trebuie poziționat anatomic corect.
- Încheieturile nu trebuie răsucite artificial.
- Antebrațele trebuie să aibă proporții și unghiuri naturale.
- Obiectele nu trebuie să plutească în apropierea mâinii.
- Mâinile nu trebuie să traverseze geometria obiectelor.
- Prinderea trebuie să rămână stabilă în timpul animațiilor.

Utilizează animațiile scheletului și IK compatibil cu versiunea Godot existentă, dacă este necesar.

Pentru obiectele ținute cu două mâini, utilizează un punct principal de prindere și un punct secundar pentru mâna de suport.

## 4. Poziționare specifică fiecărui obiect

Analizează și configurează individual toate obiectele existente.

Topor:
- Prindere naturală de mâner.
- Lama orientată corect.
- Poziție diagonală în repaus.
- Mișcare cu senzație de greutate.

Suliță:
- Poziție naturală pentru deplasare.
- Poziție distinctă pentru atac.
- Tranziție naturală către poziția de aruncare.
- Vârful orientat corect în raport cu direcția atacului.

Arc:
- Prindere corectă cu mâna principală.
- Mâna secundară controlează săgeata și coarda.
- Sincronizarea întinderii corzii.
- Poziții distincte pentru repaus, țintire și tragere.

Cuțit:
- Prindere compactă și naturală.
- Poziționare care nu obstrucționează centrul ecranului.
- Animații rapide și controlate.

Ciocan și unelte de construcție:
- Poziție naturală de lucru.
- Animații sincronizate cu interacțiunea asupra construcțiilor.

Torță:
- Poziție laterală.
- Flacăra nu trebuie să blocheze câmpul vizual.
- Focul, fumul și iluminarea trebuie să urmeze mișcarea torței.

Resurse, hrană și alte obiecte:
- Prindere adaptată formei și dimensiunii obiectului.
- Animații specifice utilizării.
- Tranziții naturale între obiecte.

Aplică aceste principii și tuturor celorlalte arme și unelte deja existente.

## 5. Profil individual pentru fiecare obiect

Creează o resursă configurabilă, de exemplu ViewmodelProfile, care conține:

- Idle position și rotation.
- Walk position.
- Sprint position.
- Aim position.
- Attack position.
- Crouch position.
- Equip position.
- Unequip position.
- Inspect position.
- Right hand grip transform.
- Left hand grip transform.
- Weapon scale.
- Weapon sway multiplier.
- Bob multiplier.
- Inertia multiplier.
- Attack animation references.
- Grip pose references.
- Weapon length.
- Obstacle clearance.
- Transition speed.

Toate valorile trebuie editabile în Inspector.

Nu utiliza aceeași poziție universală pentru toate armele și uneltele.

## 6. Weapon Sway

Implementează mișcarea subtilă a obiectelor în funcție de mișcarea camerei.

- Mișcarea trebuie să aibă inerție naturală.
- Obiectul trebuie să reacționeze ușor întârziat la rotirea camerei.
- Revenirea trebuie să fie fluidă.
- Armele grele trebuie să aibă inerție mai pronunțată.
- Obiectele ușoare trebuie să răspundă mai rapid.
- Limitează amplitudinea mișcărilor.

Utilizează interpolare dependentă de delta sau spring damping.

Evită vibrațiile, oscilațiile exagerate și senzația că arma este atașată de un elastic.

## 7. Movement Bob

Implementează mișcarea naturală a mâinilor și obiectelor în timpul deplasării.

Creează comportamente distincte pentru:

- Idle și respirație.
- Mers.
- Alergare.
- Sprint.
- Mers ghemuit.
- Săritură.
- Cădere.
- Aterizare.
- Deplasare pe teren accidentat.
- Deplasare prin apă.

Intensitatea trebuie să depindă de viteza reală a personajului.

La sprint, armele trebuie coborâte natural pentru a îmbunătăți vizibilitatea.

Nu exagera mișcarea verticală și nu provoca disconfort vizual.

## 8. Greutate și inerție

Fiecare obiect trebuie să transmită senzația masei sale.

- Cuțitul se mișcă rapid.
- Sulița are inerție specifică lungimii.
- Toporul are greutate concentrată spre partea metalică sau de piatră.
- Uneltele grele necesită mișcări mai ample și recuperare mai lentă.

Implementează reacții subtile la accelerare, oprire, schimbarea direcției și aterizare.

Greutatea vizuală trebuie să completeze gameplay-ul, nu să reducă artificial precizia controlului.

## 9. Animații și tranziții

Îmbunătățește animațiile existente pentru:

- Equip.
- Unequip.
- Idle.
- Walk.
- Sprint.
- Attack.
- Heavy attack, dacă există.
- Block.
- Aim.
- Throw.
- Harvest.
- Inspect.
- Interact.
- Consume.
- Craft.

Utilizează AnimationPlayer și AnimationTree acolo unde sunt potrivite.

Asigură tranziții fluide și evită:

- Teleportarea obiectului în mână.
- Schimbările instantanee de rotație.
- Mâinile care se desprind de mâner.
- Întreruperile necontrolate ale animațiilor.
- Suprapunerea incorectă a animațiilor.
- Resetarea bruscă a poziției după atac.

Sincronizează momentele de impact, consumul resurselor și efectele sonore cu animațiile.

## 10. Weapon Clipping și obstacole

Implementează un sistem performant de evitare a intersectării armelor cu mediul.

Atunci când personajul se apropie de:

- Pereți.
- Copaci.
- Stânci.
- Sol.
- NPC-uri.
- Construcții.

Obiectul trebuie să se retragă sau să se ridice natural, în funcție de profilul său.

Utilizează RayCast3D sau ShapeCast3D și o interpolare fluidă.

Ia în considerare lungimea reală a obiectului.

Evită modificarea arbitrară a scalei armei și trecerea acesteia prin geometria mediului.

Separă randarea first-person de coliziunile și hitbox-urile utilizate pentru gameplay.

Dacă este necesar, analizează utilizarea unui viewmodel cu FOV separat, fără a introduce costuri de randare nejustificate.

## 11. Sincronizarea cu gameplay-ul

Păstrează sistemele existente de:

- Damage.
- Combat.
- Colectarea resurselor.
- Durabilitate.
- Inventar.
- Consum de stamina.
- Construcții.
- Interacțiuni.

Modificările vizuale nu trebuie să afecteze negativ precizia atacurilor sau funcționalitatea obiectelor.

Animația loviturii trebuie să corespundă momentului în care obiectul atinge ținta.

## 12. Viewmodel Editor

Creează un instrument de calibrare disponibil în development mode.

Acesta trebuie să permită:

- Selectarea oricărei arme sau unelte existente.
- Ajustarea poziției X, Y și Z în timp real.
- Ajustarea rotației pe toate axele.
- Ajustarea punctelor de prindere.
- Ajustarea poziției mâinilor.
- Previzualizarea animațiilor.
- Ajustarea sway și bob.
- Testarea diferitelor valori FOV.
- Resetarea la valorile implicite.
- Salvarea profilului individual.

Valorile ajustate trebuie persistate în resursele obiectului, astfel încât să nu fie necesară modificarea manuală a codului.

Adaugă vizualizarea opțională a pivoturilor, GripPoint-urilor și axelor locale.

## 13. Optimizare

- Utilizează un singur ViewmodelController centralizat pentru obiectul echipat.
- Nu menține active toate armele din inventar.
- Reutilizează resursele și animațiile.
- Dezactivează procesarea obiectelor neechipate.
- Evită alocările inutile în fiecare frame.
- Evită instanțierea repetată nejustificată.
- Verifică eliberarea referințelor la schimbarea echipamentului.
- Asigură stabilitatea în sesiunile prelungite.

## 14. Restricții obligatorii

- Păstrează modelele 3D existente.
- Păstrează mecanicile funcționale.
- Nu modifica inutil player controller-ul.
- Nu schimba stilul vizual al armelor.
- Nu utiliza animații exagerate sau cartoon.
- Nu poziționa toate obiectele folosind aceleași valori.
- Nu ascunde problemele anatomice prin mutarea mâinilor în afara ecranului.
- Nu introduce efecte vizuale care provoacă disconfort.

## 15. Testare și livrare

Testează individual fiecare armă și unealtă existentă:

- În repaus.
- În mers și sprint.
- În timpul atacului.
- În timpul colectării resurselor.
- În apropierea obstacolelor.
- În timpul schimbării echipamentului.
- La diferite valori FOV.
- La diferite rapoarte de aspect ale ecranului.


## 16. Documentare tehnică și referințe obligatorii

Înainte de implementare, analizează următoarele referințe publice pentru a înțelege standardele de poziționare, animație și manipulare a obiectelor în jocurile first-person.

### Referințe vizuale AAA

Far Cry Primal — Gameplay oficial Ubisoft:
https://www.youtube.com/watch?v=kM47aBj6f0g

Far Cry Primal — Combat Gameplay:
https://www.gamespot.com/videos/going-savage-in-far-cry-primal-gameplay/2300-6429125/

Analizează următoarele caracteristici vizuale:

- Poziționarea obiectelor în raport cu centrul ecranului.
- Unghiul antebrațelor.
- Poziția palmelor și degetelor.
- Proporțiile obiectelor.
- Orientarea încheieturilor.
- Vizibilitatea obiectelor în repaus.
- Poziția armelor în timpul deplasării.
- Diferența dintre poziția de repaus și poziția de atac.
- Greutatea vizuală a obiectelor.
- Tranzițiile dintre animații.
- Comportamentul obiectelor în timpul sprintului.
- Sincronizarea mâinilor cu obiectele.

Utilizează aceste jocuri exclusiv ca referințe artistice și funcționale. Nu copia asset-uri, animații proprietare sau cod.

### Referințe tehnice Godot 4

FPS Weapon Viewmodel with Tilt and Sway:
https://www.youtube.com/watch?v=Pt1fNN46g30

Godot Simple FPS Weapon System:
https://github.com/Jeh3no/Godot-simple-FPS-weapon-system

Godot FPS Controller:
https://github.com/duckenclaw/godot-fps-controller

Analizează implementările publice relevante pentru:

- Viewmodel architecture.
- Weapon sockets.
- Grip points.
- Resource-based item profiles.
- Procedural weapon sway.
- Movement bob.
- Spring damping.
- Animation blending.
- Camera-relative transforms.
- Equipment state machines.

Nu importa automat aceste proiecte. Extrage principiile arhitecturale relevante și adaptează-le sistemului existent din WILDBOUND. Verifică licențele înainte de reutilizarea codului.

### Documentație oficială

BoneAttachment3D:
https://docs.godotengine.org/en/stable/classes/class_boneattachment3d.html

Skeleton3D:
https://docs.godotengine.org/en/stable/classes/class_skeleton3d.html

SkeletonModifier3D:
https://docs.godotengine.org/en/stable/classes/class_skeletonmodifier3d.html

AnimationTree:
https://docs.godotengine.org/en/stable/classes/class_animationtree.html

AnimationPlayer:
https://docs.godotengine.org/en/stable/classes/class_animationplayer.html

Marker3D:
https://docs.godotengine.org/en/stable/classes/class_marker3d.html

Transform3D:
https://docs.godotengine.org/en/stable/classes/class_transform3d.html

ShapeCast3D:
https://docs.godotengine.org/en/stable/classes/class_shapecast3d.html

Camera3D:
https://docs.godotengine.org/en/stable/classes/class_camera3d.html

Resource:
https://docs.godotengine.org/en/stable/classes/class_resource.html

Verifică versiunea Godot utilizată în proiect și consultă documentația corespunzătoare acesteia. Nu utiliza API-uri incompatibile sau depreciate.

### Validare vizuală obligatorie

Nu considera implementarea finalizată doar pentru că scripturile compilează.

Creează o scenă ViewmodelTestLab în care pot fi testate toate armele și uneltele existente.

Pentru fiecare obiect, verifică:

1. Poziționarea în repaus.
2. Prinderea anatomică.
3. Contactul palmei cu mânerul.
4. Poziția degetelor.
5. Vizibilitatea pe ecran.
6. Animațiile.
7. Intersectarea mâinilor cu obiectul.
8. Intersectarea obiectului cu mediul.
9. Comportamentul la diferite valori FOV.
10. Stabilitatea poziției în timpul mișcării.

Generează capturi de ecran din scena de testare, dacă mediul de execuție permite.

Compară rezultatele vizuale cu referințele artistice.

Dacă nu poți accesa videoclipurile sau analiza cadrele acestora, declară explicit limitarea și solicită capturi de referință. Nu pretinde că ai analizat materiale inaccesibile.

Nu continua cu efecte avansate precum sway și bob înainte ca poziția statică și prinderea fiecărui obiect să fie corecte.

Obiectivul nu este simpla funcționare a sistemului, ci obținerea unei calități vizuale și a unei senzații de manipulare apropiate de standardele jocurilor survival comerciale.

Implementează modificările efectiv în proiect.

Documentează problemele identificate, soluțiile aplicate, fișierele modificate și obiectele care necesită calibrare manuală.

Obiectivul final este un sistem first-person matur, realist, fluid și performant, în care fiecare armă și unealtă pare ținută fizic în mâinile personajului, cu animații naturale, greutate distinctă și poziționare anatomică corectă.