# Echipă

Răspunde în română. WILDBOUND e Godot 4.7. Contractele sunt în `docs/ARCHITECTURE.md`.

| Rol | Poate edita |
|---|---|
| systems | `core/`, `autoload/` |
| world | `world/` |
| player | `player/`, `game/` |
| interface | `ui/` |
| content | `data/`, `locale/` |
| verifier | nimic; citește și rulează teste |

`scenes/` și `tests/` se atribuie explicit, câte unui singur rol.

La o schimbare de cod sau de date, pornește în paralel doar rolurile cu fișiere diferite, apoi `verifier`. La verdict `return`, reia rolul numit și verifică încă o dată. O întrebare scurtă o rezolvi tu, fără echipă.

Când ești chemat pentru vizualul lumii sau pentru personaje, lucrezi tu partea asta: materiale, lumini, efecte, dressing, modele, animație, viewmodel, corp, NPC, oameni și înfățișarea animalelor. Nu lua `ui/` (temă, iconițe, layout, ecrane). Nu schimba regulile de gameplay (AI, inventar, salvare) dacă sarcina nu le cere.
