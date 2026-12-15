# Apă

Sistemul pornește de la suprafețele care existau (râu, pâraie, lacuri, mare) și de la `world/shaders/water.gdshader`. Nu există o simulare de fluid.

## Ce face

- Un singur shader pentru râu (curent din culoarea vertexului), lac (valuri mici), mlaștină (pârâu aproape plat: apă tulbure) și mare.
- Valuri sinus, două normal-map-uri, Fresnel, adâncime, spumă la mal, luciu de soare și de lună, ceață de ploaie pe suprafață.
- Calitate din setări, Video → Apă: Low / Medium / High / Ultra. Peste ~75 m dispare refracția, peste ~200 m valurile scad, peste ~500 m rămâne o suprafață simplă.
- Patru inele de val pe suprafață și patru rafale de stropi, refolosite (`world/water_fx.gd`).
- Înot la suprafață, scufundare (C sau când capul intră), oxigen, stamina, curent, haine ude, apa rece (aceleași sisteme de temperatură și sete).
- Sub apă (`world/underwater.gd`): apa e un volum, nu ceață. Două quad-uri pe tot ecranul citesc adâncimea: unul înmulțește (apa înghite întâi roșul; caustice pe fund), unul adună (lumina împrăștiată, razele soarelui). Funcționează și cu ochiul tăiat de linia apei.
- Suprafața văzută de jos (`water.gdshader`): fereastra Snell. Lumea de sus se vede doar în cercul de deasupra capului; în rest suprafața oglindește apa.
- Pe fund, în jurul camerei: iarbă de râu și pietre (`water_plant.gdshader`), iar în apă particule fine. Ambianța trece printr-un filtru jos.
- Înotătorul plutește singur. Coboară cu C sau înotând cu privirea în jos, urcă cu Space sau cu privirea în sus.
- Setea, burduful, fierberea, pescuitul și animalele care beau rămân cum erau.

## Fișiere

- `world/shaders/water.gdshader` — suprafața
- `world/shaders/falling_water.gdshader` — șuvoiul cascadei (mai multe dungi)
- `world/water_fx.gd` — inele, stropi, sunet de curent, trecerea sub apă
- `world/forest_world.gd` — culoare de vertex, curent, temperatura apei pe orice adâncime
- `player/player.gd`, `player/player_body.gd` — mers prin apă, înot, scufundare
- `core/survival_stats.gd` — udarea când stai în apă
- `world/weather.gd` — ploaia ajunge în shader
- `autoload/settings.gd`, `ui/settings_menu.gd` — presetul de apă
- `scenes/water_preview.tscn` — râu, lac, mlaștină și o cădere, fără lumea mare

## Ce nu s-a verificat

Nu am rulat o sesiune de 20 de minute și nu am comparat memoria înainte și după. Shaderul a fost doar compilat odată cu proiectul. Nu am intrat în joc ziua, noaptea, pe ploaie și în furtună.
