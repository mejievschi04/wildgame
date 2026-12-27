class_name StoryMark
extends StaticBody3D
## Something left behind that can be looked over: a broken sled, a bundle, a drawing on a stone, the Grey People's
## effigies. The shapes come from tools/blender/gen_story_props.py. Read once; an effigy is pulled down instead.

signal read(mark: StoryMark)

const KINDS := [&"sled", &"bundle", &"effigy", &"bones", &"drawing", &"cairn", &"cradle"]

## What the player bumps into and aims at.
const SIZES := {
	&"sled": Vector3(1.1, 0.7, 2.6), &"bundle": Vector3(0.95, 0.5, 0.6), &"effigy": Vector3(0.9, 2.9, 0.6),
	&"bones": Vector3(1.5, 0.35, 1.2), &"drawing": Vector3(1.55, 1.5, 0.75), &"cairn": Vector3(1.05, 0.85, 1.05),
	&"cradle": Vector3(0.6, 0.6, 1.1),
}

static var _materials := {}

var kind: StringName = &"cairn"
var line_key := ""
var done := false


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group("interactable")
	var model: Node3D = (load("res://assets/models/story/SM_Story_%s.gltf" % kind) as PackedScene).instantiate()
	add_child(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 260.0
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, _material(String(mi.mesh.surface_get_material(s).resource_name)))
	var size: Vector3 = SIZES[kind]
	Graybox.add_shape(self, Graybox.box_shape(size), Vector3(0, size.y * 0.5, 0))


func get_display_name() -> String:
	return Loc.t("MARK_%s" % String(kind).to_upper())


func get_interactions(_player: Node) -> Array:
	if done:
		return []
	return [{"action": &"interact", "text": Loc.t("ACT_TEAR_DOWN" if kind == &"effigy" else "ACT_LOOK_OVER"),
		"hold": 1.4 if kind == &"effigy" else 0.6, "enabled": true}]


func perform_interaction(_player: Node, action: StringName) -> void:
	if done or action != &"interact":
		return
	done = true
	Events.notify.emit(Loc.t(line_key), &"info")
	if kind == &"effigy":
		topple(true)
	read.emit(self)


func topple(moving := false) -> void:
	var down := Vector3(-1.45, rotation.y, 0.0)
	if moving and is_inside_tree():
		create_tween().tween_property(self, "rotation", down, 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	else:
		rotation = down


# ---------------------------------------------------------------- materials

## By the surface names of gen_story_props.py. The models carry their own shade in the vertex colours.
static func _material(surface: String) -> Material:
	if _materials.has(surface):
		return _materials[surface]
	var m: StandardMaterial3D
	match surface:
		"log": m = Graybox.tex("Log", Color(0.92, 0.88, 0.84), 1.6).duplicate()
		"wood": m = Graybox.tex("Wattle", Color(0.95, 0.88, 0.78), 2.5).duplicate()
		"cord": m = Graybox.tex("Wattle", Color(0.62, 0.5, 0.36), 7.0).duplicate()
		"hide": m = Graybox.tex("Leather", Color(0.98, 1.22, 1.3), 1.7).duplicate()
		"soot": m = Graybox.tex("Leather", Color(0.24, 0.3, 0.33), 2.0).duplicate()
		"bone": 
			m = Graybox.tex("Mud", Color(0.66, 0.61, 0.5), 4.0).duplicate()
			m.albedo_texture = null  # bone keeps the grain, not the colour
		"horn": m = Graybox.tex("CutWood", Color(0.42, 0.38, 0.34), 3.0).duplicate()
		"fur", "tuft":
			m = StandardMaterial3D.new()
			m.albedo_texture = load("res://assets/models/humans/textures/T_Human_SapiensF_pelt.png")
			m.albedo_color = Color(1.5, 1.42, 1.3)
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 2.2
			m.roughness = 1.0
		"paint":
			m = StandardMaterial3D.new()
			m.albedo_texture = load("res://assets/models/story/T_Story_drawing.png")
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.texture_repeat = false
			m.roughness = 0.95
		_: m = Graybox.tex("Rock", Color(0.95, 0.94, 0.92), 1.3).duplicate()
	m.vertex_color_use_as_albedo = true
	_materials[surface] = m
	return m
