# Audit inițial: lupta lupului

## Resurse existente

`assets/models/animals/SK_Wolf_Textured.glb` conține un schelet cu 33 de articulații, inclusiv spine, spine2, chest, neck, neck2, head, jaw, snout, urechi, trei segmente ale cozii și membre articulate. Modelul conține clipurile idle, walk, run, graze, alert, attack, death, attack_snap, attack_leap și attack_hamstring. Fiecare are 99 de canale de animație. Prezența canalelor nu demonstrează calitatea deformării sau sincronizarea contactului: acestea necesită inspecție vizuală.

Profilul `data/species/wolf.tres` configurează patru atacuri: attack, attack_snap, attack_leap și attack_hamstring. Există sunete de atac, mârâit și urlet în `assets/audio/animals`.

## Lipsuri față de cerințe

Nu există clipuri distincte identificate pentru mușcătură în alergare, prindere și tragere cu animație pereche, doborâre contextuală cu animație pereche, reacții direcționale, cădere și ridicare. Numele clipurilor existente nu dovedește că acoperă corect toate fazele celor șase categorii. Nu au fost identificate resurse dedicate pentru respirație accelerată sau schelălăit.

`world/animal_combat.gd` are o fereastră activă. Planificarea folosește poziții măsurate din clip, iar verificarea loviturii folosește poziții curente ale oaselor. Pentru lup, verificarea a fost restrânsă la snout și jaw; volumele victimei rămân aproximări anatomice și necesită validare vizuală. Există și logică de prindere, dar compatibilitatea animațiilor pereche și absența suprapunerilor nu sunt demonstrate.

## Validare necesară înainte de integrare

1. Scenă izolată lup contra lup, cu cameră liberă, pauză și slow motion, fără modificarea celorlalte specii.
2. Inspectarea vizuală a tuturor clipurilor și a deformărilor, inclusiv a maxilarului și labelor; măsurarea intervalelor de contact.
3. Animații lipsă și tranziții, inclusiv perechi pentru prindere și doborâre, înainte de activarea acestor comportamente.
4. Contact urmărit în timp real pe schelet, cu verificări ale volumelor victimei și un singur hit per atac; testarea explicită a ratărilor și a suprapunerilor.
5. Teste de mișcare, reacții, sunet și continuitate la viteză normală și redusă, apoi evaluarea comportamentului contextual față de alte specii.

Acest audit nu certifică stabilitatea sistemului și nu reprezintă implementarea sau validarea luptei.

## Progres experimental ulterior

Scena `scenes/wolf_combat_test.tscn` pornește un duel izolat și permite slow motion cu Space; R repornește duelul. În această scenă sunt activate provizoriu mușcături laterale, o mușcătură pe ciclul de alergare, o săritură și reacții frontale, laterale și de împiedicare. Clipurile sunt generate prin `tools/gen_animal_attacks.gd -- --only=Wolf_Textured`, din `tools/wolf_clips.gd`. Cadrele individuale au fost inspectate, dar asta nu validează tranzițiile în mișcare sau contactul între două modele.

Contactul atacului folosește un punct estimat spre dinți, transformat de osul maxilarului, și volume anatomice aproximative ale victimei. Traiectoria este eșantionată între cadrele fizice, iar contactele prea adânci în volum sunt respinse. Testele verifică un contact, o ratare, traversarea suprafeței între cadre, un singur hit per atac și condițiile pentru atacul în alergare și reacții. Duelurile automate s-au încheiat, însă nu garantează lipsa suprapunerilor sau calitatea animațiilor.

În arena izolată există acum un prototip de prindere lup contra lup, cu două clipuri, ancoră pe osul victimei, mișcare prin coliziuni și corecție limitată. Nu pornește de la distanță sau din interiorul volumului victimei și se rupe dacă punctele se separă. Testele numerice și duelul cu mușcătura de prindere forțată verifică execuția. În plus față de capsula trunchiului, arena adaugă volume de coliziune pentru cap și bot, care urmăresc oasele; testele verifică apropierea frontală și volumul capetelor în timpul prinderii. Volumele sunt aproximative și nu dovedesc absența tuturor intersectărilor blănii sau ale membrelor. Contactul și animațiile pereche nu au fost încă validate vizual complet în mișcare; prototipul nu este integrat în joc. Prinderile generale și doborârile produse de lup rămân dezactivate. Nu există încă sunete dedicate de respirație accelerată sau schelălăit. Lipsește validarea vizuală completă în slow motion, inclusiv aterizările, tranzițiile, poziția labelor și contactul pe tot parcursul duelului. Comportamentul contextual față de alte specii nu a fost validat și nu trebuie considerat finalizat.


## Mișcarea lupului în joc

Lupul păstrează cele 33 de oase și ponderile modelului importat. La încărcare, `Animal` înlocuiește doar clipurile din `AN_Wolf_motion.res` înainte de măsurarea loviturilor. Pentru regenerare după modificări ale scheletului, vitezelor sau momentelor de contact, rulează din rădăcina proiectului `godot --headless -s tools/bake_wolf_motion.gd`. Biblioteca suplimentară `x/` rămâne separată și conține mișcări experimentale pentru arenă.

- Mersul, trapul și galopul folosesc cicluri calculate la 1,7, 3,6 și 8,2 m/s. În timpul sprijinului, laba compensează deplasarea corpului. Testul de alunecare măsoară porțiunea centrală a sprijinului pe teren plat, cu o toleranță de 1,8 cm. Nu acoperă virajele, pantele sau contactul individual cu pietrele.
- Cele patru atacuri din profil păstrează mișcarea trunchiului din model. Maxilarul se închide în primele 58 ms ale ferestrei de lovire. Punctul de contact aproximează incisivii inferiori după poziția suprafeței modelului.
- În joc, căderea fizică pornește din postura curentă, cu viteza de deplasare și impulsul loviturii. Fiecare labă are un segment fizic până la degete. Ultimul cadru din `death` ghidează relaxarea articulațiilor. Clipul integral este folosit și când simularea fizică nu este disponibilă.

Pentru verificare, rulează `TEST_ONLY=wolf godot --headless --fixed-fps 60 res://tests/test_runner.tscn`. Pentru duelul cu mișcări experimentale, deschide `scenes/wolf_combat_test.tscn`. Arena folosește saltul din profil și adaugă atacuri laterale, prinderea și mușcătura din alergare. Tasta H comută între camera automată și camera de diagnostic cu statistici. În modul de diagnostic, Q/E rotesc camera și rotița schimbă distanța. Space încetinește lupta, iar R reia duelul. Blana mai închisă a celui de-al doilea lup, intervalele diferite de intimidare și limita de apropiere pentru alegerea atacurilor se aplică doar aici.

## Duel în poiană

În [Beast Walkthrough](https://www.gamereactor.eu/video/243773/Far%2BCry%2BPrimal%2B-%2BBeast%2BWalkthrough/), la 2:41–2:51, un lup atacă un animal din altă specie. După apropiere, cele două corpuri schimbă direcția fără să se despartă la fiecare contact. În prima noastră captură, la 6–7,5 s, ambii lupi făceau aproape simultan pasul înapoi și camera se îndepărta. Această observație a motivat testul de presiune și contraatac.

În scena de test, o mușcătură confirmată anulează retragerea automată a perechii. Atacatorul poate pivota în jurul locului în care dinții ating victima, iar aceasta rezistă și are timp de contraatac. Prinderea se rupe la depășirea limitei de separare sau după 0,7 s. Lupul care intră în fugă după lovitură cade, apoi se poate ridica. Camera urmărește bazinul în timpul căderii.

Poiana este decor pentru test. Copacii și pietrele nu au coliziuni. Verificarea vizuală trebuie continuată la bot și la labele care pivotează. Aceste comportamente rămân limitate la arenă până la validarea pe teren accidentat.
