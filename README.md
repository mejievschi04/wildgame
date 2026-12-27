# WILDBOUND: Primal Age

First-person prehistoric survival (late Paleolithic). Godot 4.7 · Phase 1 graybox prototype.

- Run: `godot --path .` (or open in the Godot editor and press F5)
- Tests: `./tests/run_tests.sh`
- World geography: `data/world_layout.json`. Run `python3 tools/bake_realm.py` with NumPy to rebuild the terrain. The world and the story are described in `docs/LUMEA_SI_POVESTEA.md`.
- Design: `WILDBOUND_Primal_Age_GDD.docx` · gameplay audit and the survival loop (armour, spoilage, respawn, siege): `docs/ANALIZA_GAMEPLAY.md`
- Architecture: `docs/ARCHITECTURE.md` · Phase reports & manual test scripts: `docs/PHASE1_DELIVERY.md`, `docs/PHASE2A_DELIVERY.md`, `docs/PHASE2B_WEATHER.md`, `docs/PHASE3_WILDLIFE.md`, `docs/PHASE3B_TRIBES.md`, `docs/COMBAT.md` · Assets: `docs/ASSET_BIBLE.md`, art pipeline `docs/ART_PASS_1.md`, credits `docs/ASSET_CREDITS.md`

Controls (default): WASD move · Shift sprint · C crouch · Space jump · E interact (hold) · R secondary · LMB swing/place ·
RMB block/parry · hold LMB heavy attack · 1–6 hotbar · Tab inventory · J journal · B build menu · G toggle snapping · spear: hold RMB to aim, LMB to throw · T open-palm gesture · Esc pause. All remappable in Settings.
# wildgame
