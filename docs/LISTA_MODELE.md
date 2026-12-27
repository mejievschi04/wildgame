# Ce modele lipsesc

Lista de la verificarea din 26 decembrie 2026. Jocul merge și fără ele: fiecare lucru are acum un înlocuitor.
Ordinea e după cât de des le vede jucătorul.

## 1. Oameni

Gata pe 27 decembrie 2026: cei 8 oameni cu nume (Ura, Nua, Hrănitorul, Borg, Seya, Tihii, Holm, Irsa), eroul și
brațele lui văzute din ochii lui.

## 2. Haine purtate

Gata pe 27 decembrie 2026: mantia de blană, armura de piele și cea de os se văd pe erou și pe jos; cele două armuri
au și apărători pe brațele văzute din ochii lui.

## 3. Unelte

Gata pe 27 decembrie 2026: toporul, cuțitul, sulița și târnăcopul de cupru, acul de os.
Rămas: săgețile cu foc, cu otravă și cu vârf greu folosesc toate săgeata simplă.

## 4. Lucruri care cad pe jos

Gata pe 27 decembrie 2026: minereuri, cristale, materiale, mâncare, leacuri și amuleta au modelul lor. Mâncarea de la
foc atârnă de o frigare, trusa de culcuș e o legătură de stuf pe prăjini. Plantele de cules și recoltele din grădină
sunt plante adevărate, nu bețe.

Rămas, cu formă împrumutată:

| Obiect | Formă împrumutată |
|---|---|
| fildeș | os |
| buștean în rucsac | lemn |
| obsidian | cremene |
| banc de lucru, foc mare | trusa de foc |
| uscător, cuptor | băț, lut |

## 5. Lume și animale

- Iepurele e în joc din 27 decembrie 2026. Lipsesc încă potârnichea și mistrețul. Modelele vechi de mistreț, vulpe,
  căprioară, cal și ren sunt în istoria git (înainte de `39773f4`).
- Lucruri de tabără pentru oamenii poveștii: culcuș, coș cu ierburi, suport de arme. Acum folosesc obiecte din rucsac.

## 6. Sunete

- Muzica e sintetizată (`tools/blender/gen_music.py`, `world/music.gd`): o temă, două piese de zi, două de noapte și
  tobele de pericol. O piesă, apoi două-patru minute de liniște.
- Voci: oamenii poveștii vorbesc doar prin text.
- Efectele, vocile și ambianța sunt înregistrări reale (`docs/SUNETE.md`, `tools/audio/build.py`).

## Cum le facem

Modelele se generează în Tripo, apoi trec prin Blender. Animalele și oamenii cer schelet și animații, deci durează
mai mult decât obiectele.
