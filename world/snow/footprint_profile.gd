class_name FootprintProfile
extends Resource
## Full contact width/length (metres), body mass (kg), fraction of the pack displaced.
@export var size := Vector2(0.12, 0.27)
@export var mass_kg := 72.0
@export var compression := 0.74
@export_enum("Sole", "Paw", "Split hoof", "Round pad") var shape := 0
@export var plume := 1.0
@export var pitch := 1.0
@export var toe_angle := 0.0

static var _profiles: Dictionary = {}

static func for_species(id: StringName) -> FootprintProfile:
	if not _profiles.has(id):
		var rows := {
			&"human":[0.12,0.27,72,0.76,0,1.0,1.0,0.06],
			&"deer":[0.08,0.12,95,0.63,2,0.55,1.13,0.03],
			&"hare":[0.04,0.07,4,0.35,1,0.2,1.4,0.04],
			&"megaloceros":[0.15,0.20,620,0.84,2,1.15,0.83,0.04],
			&"bear":[0.20,0.29,400,0.84,1,1.08,0.79,0.10],
			&"wolf":[0.10,0.13,44,0.65,1,0.5,1.18,0.04],
			&"lion":[0.15,0.17,220,0.79,1,0.85,0.91,0.07],
			&"smilodon":[0.19,0.21,320,0.83,1,1.0,0.84,0.08],
			&"mammoth":[0.54,0.59,5400,0.94,3,1.9,0.58,0.04],
			&"bison":[0.17,0.22,850,0.88,2,1.3,0.75,0.05],
			&"rhino":[0.32,0.36,2400,0.92,3,1.65,0.65,0.09],
			&"load":[0.48,0.68,100,0.88,3,0.9,0.72,0.0]}
		if not rows.has(id):
			return null
		var row: Array = rows[id]
		var p := FootprintProfile.new()
		p.size = Vector2(row[0],row[1])
		p.mass_kg = row[2]
		p.compression = row[3]
		p.shape = row[4]
		p.plume = row[5]
		p.pitch = row[6]
		p.toe_angle = row[7]
		_profiles[id] = p
	return _profiles[id]

func outline(p: Vector2) -> float:
	# Signed by the unit contour, with the toes pointing towards local -Z.
	var r := p.length()
	match shape:
		0:
			return minf((p - Vector2(0,-0.36)).length() / 0.72,
				((p - Vector2(0,0.53)) * Vector2(0.82,1.35)).length() / 0.58)
		1:
			r = ((p - Vector2(0,0.25)) * Vector2(1,1.25)).length() / 0.78
			for x: float in [-0.65,-0.22,0.22,0.65]:
				r = minf(r, ((p - Vector2(x,-0.68 + absf(x)*0.35))*Vector2(1.3,1)).length()/0.34)
		2:
			r = (Vector2(absf(p.x)-0.47,p.y)*Vector2(2.3,1)).length()
	return r
