class_name MapIcons
extends RefCounted
## The signs painted on the world map: bone cut into a dyed plate, each family with its own outline so it reads
## without colour too. 48×48 SVG; "P" is the plate's dye. Rasterised once per sign and dye, then cached.

const INK := "#140d08"
const BONE := "#eadfc6"

const DYE := {
	"clan": Color("7d3b2c"), "ruin": Color("75644d"), "cave": Color("3f3a3a"), "fire": Color("a5521d"),
	"shelter": Color("6d5a2c"), "hunt": Color("5c3a24"), "pass": Color("5d6157"), "landmark": Color("6f6858"),
	"mammoth": Color("5f5546"), "totem": Color("6b4a30"), "old_camp": Color("5d5140"), "embers": Color("4d3d33"),
	"falls": Color("2f6066"), "resource": Color("3a3550"), "objective": Color("d08f2c"), "waypoint": Color("b3331f"),
}
## Size on the hide, UI pixels.
const SIZE := {
	"clan": 38.0, "ruin": 34.0, "objective": 36.0, "waypoint": 30.0, "landmark": 25.0, "falls": 24.0, "resource": 24.0,
}

const SVG := {
	"clan": '<path d="M9 6l15-3 15 4 2 17-5 13-12 8-12-9-5-13z" fill="P"/><path d="M12 31L24 12l12 19zM24 12V9M21 9l3 4 4-5" fill="#eadfc6"/><path d="M21 31l3-9 3 9z" fill="#140d08" stroke="none"/>',
	"ruin": '<path d="M7 9l16-5 18 4-1 18 2 13-17 5-18-3 2-15z" fill="P"/><path d="M12 34h24M15 33V19l4-3v17M29 33V13l5 3v17M15 19l19-6" fill="#eadfc6"/>',
	"cave": '<path d="M5 42C4 22 12 6 24 5s20 15 19 37l-19 1z" fill="P"/><path d="M13 37c0-13 4-21 11-21s11 8 11 21z" fill="#140d08" stroke="#eadfc6"/><path d="M19 17l2 6M28 17l-2 7" stroke="#eadfc6"/>',
	"fire": '<path d="M24 4c12 0 19 8 20 20-1 12-9 20-20 20S5 36 4 24C5 12 12 5 24 4z" fill="P"/><path d="M24 10c2 7 9 10 9 18a9 8 0 0 1-18 0c0-5 3-7 4-11 2 2 3 4 4 5 2-4 0-8 1-12z" fill="#f0c766"/><path d="M14 38l20-4M34 38l-20-4" stroke="#eadfc6"/>',
	"shelter": '<path d="M24 3l21 36-4 5H7l-4-5z" fill="P"/><path d="M11 37l13-22 13 22zM24 15l-3-5M24 15l3-5" fill="#eadfc6"/><path d="M20 37l4-11 4 11z" fill="#140d08" stroke="none"/>',
	"hunt": '<path d="M24 4l17 9 2 20-12 11H17L5 33l2-20z" fill="P"/><path d="M24 23c5 0 9 5 9 9s-5 4-9 3c-4 1-9 1-9-3s4-9 9-9z" fill="#eadfc6" stroke="none"/><g fill="#eadfc6" stroke="none"><ellipse cx="13" cy="21" rx="3" ry="4"/><ellipse cx="20" cy="15" rx="3" ry="4.4"/><ellipse cx="28" cy="15" rx="3" ry="4.4"/><ellipse cx="35" cy="21" rx="3" ry="4"/></g>',
	"pass": '<path d="M3 39L16 9l8 13 9-15 12 32-21 4z" fill="P"/><path d="M11 32l5-12 4 7M28 27l5-10 6 15" stroke="#eadfc6" fill="none"/><path d="M24 40c-3-5 4-7 0-13" stroke="#eadfc6" fill="none" stroke-dasharray="4 3"/>',
	"landmark": '<path d="M13 42l3-30 9-7 8 8 3 29z" fill="P"/><path d="M20 16l5 4M19 24h9M21 31l6-3" stroke="#eadfc6"/>',
	"mammoth": '<path d="M24 4l17 8 3 18-9 13H13L4 30 7 12z" fill="P"/><path d="M16 13c-9 10-6 22 6 24-5-6-6-14-2-22zM32 13c9 10 6 22-6 24 5-6 6-14 2-22z" fill="#eadfc6"/>',
	"totem": '<path d="M15 43l2-35 7-5 7 5 2 35z" fill="P"/><path d="M8 13l9 4M40 13l-9 4" stroke="#140d08" stroke-width="4"/><path d="M20 14h2M26 14h2M20 20h8M19 28l5 4 5-4M20 37h8" stroke="#eadfc6"/>',
	"old_camp": '<path d="M24 6l19 30-4 6H9l-4-6z" fill="P"/><path d="M13 36L27 14M35 36L21 14M10 36h28" stroke="#eadfc6"/>',
	"embers": '<circle cx="24" cy="24" r="19" fill="P"/><path d="M14 33l20-4M34 33l-20-4" stroke="#eadfc6"/><path d="M24 12c1 5 6 6 6 11a6 5 0 0 1-12 0c0-4 4-5 6-11z" fill="#c8763a"/>',
	"falls": '<path d="M24 4l15 6 5 16-8 15-13 3-14-5-5-14 6-16z" fill="P"/><path d="M15 13v14M21 11v19M27 11v19M33 13v14M12 35c4-4 8 4 12 0s8 4 12 0" stroke="#eadfc6" fill="none"/>',
	"resource": '<path d="M24 3l14 13-4 22-10 7-11-8-3-20z" fill="P"/><path d="M24 4l-4 14 4 25M10 17l10 1 18-2M20 18l14 20" stroke="#eadfc6" fill="none"/>',
	"objective": '<path d="M24 2l17 22-17 22L7 24z" fill="P"/><path d="M24 10l7 14-7 14-7-14z" fill="#f7ecd2"/><path d="M24 12v24" stroke="#140d08"/>',
	"waypoint": '<path d="M9 8l15 10L38 7l3 4-11 13 12 14-5 4-13-12-13 12-5-4 12-14L6 12z" fill="P"/>',
}

static var _cache: Dictionary = {}


static func dye(kind: String) -> Color:
	return DYE.get(kind, DYE.landmark)


static func size_of(kind: String) -> float:
	return SIZE.get(kind, 30.0)


static func texture(kind: String, color := Color.TRANSPARENT) -> Texture2D:
	var fill := color if color.a > 0.0 else dye(kind)
	var key := "%s/%s" % [kind, fill.to_html(false)]
	if not _cache.has(key):
		var svg := ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48" fill="none" '
			+ 'stroke="%s" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">' % INK
			+ String(SVG.get(kind, SVG.landmark)).replace('"P"', '"#%s"' % fill.to_html(false)) + "</svg>")
		var img := Image.new()
		img.load_svg_from_string(svg, 3.0)
		img.generate_mipmaps()
		_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


static func draw(canvas: CanvasItem, kind: String, at: Vector2, px: float, color := Color.TRANSPARENT, alpha := 1.0) -> void:
	var rect := Rect2(at - Vector2.ONE * px * 0.5, Vector2.ONE * px)
	canvas.draw_texture_rect(texture(kind, color), Rect2(rect.position + Vector2(1.5, 2.5), rect.size), false, Color(0, 0, 0, 0.45 * alpha))
	canvas.draw_texture_rect(texture(kind, color), rect, false, Color(1, 1, 1, alpha))
