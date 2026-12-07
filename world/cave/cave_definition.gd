class_name CaveDefinition
extends Resource
## One underground cave: where its bake lives (tools/gen_cave.py writes assets/caves/<id>/ from data/caves/<id>.json)
## and the gameplay values the bake does not carry. The geometry, rooms, water, formations and props come from the
## bake; this resource is what a designer tunes without re-baking.

@export var id: StringName = &""
## Localisation key of the cave's name (shown when it is found, on the map and in the journal).
@export var name_key: String = ""
## Folder of the bake (meta.json, grids.bin, chunk_*.bin, water.bin).
@export_dir var bake_dir: String = ""
## Families present (limestone, river, den, human, ice, giant): drive ambience and journal text.
@export var families: PackedStringArray = []
## Start loading this far from the cave's bounds (metres), so the chunks are in before the player reaches a mouth.
@export var preload_distance := 140.0
## Drop the meshes again beyond this distance (the grids and the saved state stay).
@export var unload_distance := 420.0
## Air temperature deep inside (°C): caves hold close to the year's mean, whatever the weather outside.
@export var deep_temperature := 7.0
## Relative humidity inside (0..1): wet clothes dry slowly here.
@export var humidity := 0.95
## Journal key written the first time the player enters.
@export var journal_key: String = ""
## What lives here: species -> room id of its home (the den).
@export var residents: Dictionary = {}
## Items in the stashes the bake places, by stash id.
@export var stashes: Dictionary = {}
