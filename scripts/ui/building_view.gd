extends Node2D
## Draws one building: its art if the file exists, otherwise a colored box
## with the building name. Redraws only when GameState says something changed.

const ArtLoader = preload("res://scripts/art_loader.gd")
const Fmt = preload("res://scripts/ui/fmt.gd")
const IsoArt = preload("res://scripts/ui/iso_art.gd")

const TILE_W := 150.0
## Tiles are true isometric (edges at 30 degrees), which is the angle the
## building art is drawn at, so walls and fences run parallel to the streets.
const TILE_H := 86.6
const OUTLINE := Color("#2b2118")

var city_id := ""
var building_id := ""

var _site := ""
var _shows_badge := false   # the first building of a site carries the collect badge
var _pending := 0
var _full := false
var _size := Vector2.ONE
var _font: Font
var _pill_box := StyleBoxFlat.new()
var _art_rect := Rect2()    # where the image was last drawn, if this building has one


## Screen position of the middle of a footprint on the isometric grid.
static func grid_to_world(grid: Array, size: Vector2) -> Vector2:
	var cx := float(grid[0]) + size.x / 2.0
	var cy := float(grid[1]) + size.y / 2.0
	return Vector2((cx - cy) * TILE_W / 2.0, (cx + cy) * TILE_H / 2.0)


func setup(city: String, id: String) -> void:
	city_id = city
	building_id = id
	_font = ThemeDB.fallback_font
	var info: Dictionary = GameState.building_info(city, id)
	var size_data: Array = GameState.type_def(city, id).get("size", [1, 1])
	_size = Vector2(size_data[0], size_data[1])
	_site = info["site"]
	_shows_badge = info["index"] == 0
	position = grid_to_world(info["grid"], _size)
	_pending = GameState.collectable(city, _site)
	_full = GameState.is_full(city, _site)
	_pill_box.set_corner_radius_all(12)
	GameState.building_changed.connect(_on_building_changed)
	GameState.pending_changed.connect(_on_pending_changed)
	GameState.ticked.connect(_on_ticked)


func _on_building_changed(city: String, id: String) -> void:
	if city == city_id and id == building_id:
		queue_redraw()


func _on_pending_changed(city: String, site: String, amount: int, full: bool) -> void:
	if _shows_badge and city == city_id and site == _site:
		_pending = amount
		_full = full
		queue_redraw()


func _on_ticked(_now: float) -> void:
	# Only a building with a running countdown needs a redraw each second.
	if GameState.is_upgrading(city_id, building_id):
		queue_redraw()


func _foot() -> Vector2:
	var tiles := _size.x + _size.y
	return Vector2(tiles * TILE_W / 2.0, tiles * TILE_H / 2.0)


## The space the building takes on screen, used for labels and taps.
func _box_rect() -> Rect2:
	var foot := _foot()
	var w := foot.x * 0.62
	var h := w * 0.62
	return Rect2(-w / 2.0, foot.y * 0.22 - h, w, h)


## Tap area, in this node's own coordinates.
func hit_rect() -> Rect2:
	return _art_rect if _art_rect.has_area() else _box_rect().grow(12.0)


## How far below the building's middle its front edge is, for villagers.
func front_offset() -> float:
	return (_art_rect.end.y if _art_rect.has_area() else _foot().y * 0.5) + 18.0


## Where an image goes. Art is drawn as wide as it can be while leaving the
## streets around its block clear, and placed so the diamond it stands on
## is centered on the block: the image's bottom edge is the diamond's front
## corner, which lies half the diamond's height below the middle.
func _fit_art(tex: Texture2D) -> Rect2:
	var streets: Dictionary = GameState.data.cities[city_id].get("streets", {})
	var block := float(streets.get("spacing", 2.5))
	var tiles := minf((_size.x + _size.y) / 2.0 + float(streets.get("art_grow", 0.45)), block - float(streets.get("art_margin", 0.45)))
	var w := tiles * TILE_W
	var h := w * tex.get_height() / float(tex.get_width())
	return Rect2(-w / 2.0, w * TILE_H / TILE_W / 2.0 - h, w, h)


## A building that has not been bought yet is not drawn and cannot be tapped.
func is_on_map() -> bool:
	return GameState.level(city_id, building_id) > 0 or GameState.is_upgrading(city_id, building_id)


func _draw() -> void:
	var type: Dictionary = GameState.type_def(city_id, building_id)
	var level: int = GameState.level(city_id, building_id)
	var foot := _foot()
	var color := Color(type.get("color", "#888888"))
	var diamond := PackedVector2Array()

	if level <= 0:
		_art_rect = Rect2()
		if GameState.is_upgrading(city_id, building_id):
			_draw_construction(type, color, diamond)
		return

	var box := _box_rect()
	var layout: Dictionary = GameState.data.cities[city_id]
	var milestones: Array = GameState.data.game.get("art_milestones", [1])
	var building_type: String = GameState.type_id(city_id, building_id)
	var tex: Texture2D = ArtLoader.texture(layout.get("art_set", city_id), building_type, level, milestones)
	if tex == null:
		# A city without its own picture of this building borrows the fallback set's.
		tex = ArtLoader.texture(GameState.data.game.get("fallback_art_set", ""), building_type, level, milestones)
	_art_rect = Rect2()
	if tex != null:
		_art_rect = _fit_art(tex)
		draw_texture_rect(tex, _art_rect, false)
		box = _art_rect
	else:
		# No image yet: draw a stand-in shape for this look milestone.
		var stage := -1
		for m in milestones:
			if level >= int(m):
				stage += 1
		IsoArt.building(self, type.get("look", {}), maxi(stage, 0), (_size.x + _size.y) / 2.0)

	_pill("Lv %d" % level, Vector2(0, (box.end.y if _art_rect.has_area() else foot.y * 0.5) + 8), OUTLINE, Color.WHITE, 15)

	if GameState.is_upgrading(city_id, building_id):
		var left: float = GameState.upgrade_seconds_left(city_id, building_id)
		_pill("Upgrading " + Fmt.duration(left), Vector2(0, box.position.y - 20), Color("#e07a1f"), Color.WHITE, 17)

	if _shows_badge and _full and _pending <= 0:
		# A full forge with no iron to work on.
		var input: Dictionary = GameState.consumed_input(city_id, _site)
		var need: String = GameState.data.resources_by_id.get(input.get("resource", ""), {}).get("name", "input")
		_pill("Needs " + need, Vector2(box.end.x - 30, box.position.y + 14), Color("#d62828"), Color.WHITE, 17)
	if _shows_badge and _pending > 0:
		var res: Dictionary = GameState.data.resources_by_id.get(GameState.produced_resource(city_id, _site), {})
		var at := Vector2(box.end.x - 30, box.position.y + 14)
		if _full:
			_pill("FULL  +%s" % Fmt.num(_pending), at, Color("#d62828"), Color.WHITE, 19)
		else:
			_pill("+%s" % Fmt.num(_pending), at, Color(res.get("color", "#ffffff")), OUTLINE, 17)


## A building that has been bought and is still going up.
func _draw_construction(type: Dictionary, _color: Color, _diamond: PackedVector2Array) -> void:
	var half := 0.55 * (_size.x + _size.y) / 2.0
	IsoArt.patch(self, Vector2.ZERO, half, half, Color("#b59a6d"))
	for corner in [Vector2(-half, half), Vector2(half, half), Vector2(half, -half), Vector2(-half, -half)]:
		var base := IsoArt.p(corner.x * 0.8, corner.y * 0.8)
		draw_line(base, base + Vector2(0, -46), IsoArt.WOOD, 5.0)
	draw_polyline(PackedVector2Array([IsoArt.p(-half * 0.8, half * 0.8, 46), IsoArt.p(half * 0.8, half * 0.8, 46),
			IsoArt.p(half * 0.8, -half * 0.8, 46), IsoArt.p(-half * 0.8, -half * 0.8, 46), IsoArt.p(-half * 0.8, half * 0.8, 46)]), IsoArt.WOOD, 4.0)
	_text_centered(type.get("name", building_id), Vector2(0, 4), _foot().x * 0.8, 17, Color.WHITE)
	var left: float = GameState.upgrade_seconds_left(city_id, building_id)
	_pill("Building " + Fmt.duration(left), Vector2(0, -64), Color("#e07a1f"), Color.WHITE, 17)


func _text_centered(text: String, center: Vector2, width: float, font_size: int, color: Color) -> void:
	var size := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 2)
	var pos := Vector2(center.x - width / 2.0, center.y - size.y / 2.0 + _font.get_ascent(font_size))
	draw_multiline_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 2, 4, Color(OUTLINE, color.a))
	draw_multiline_string(_font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 2, color)


func _pill(text: String, center: Vector2, bg: Color, fg: Color, font_size: int) -> void:
	var size := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var rect := Rect2(center.x - size.x / 2.0 - 10, center.y - size.y / 2.0 - 3, size.x + 20, size.y + 6)
	_pill_box.bg_color = bg
	_pill_box.border_color = OUTLINE
	_pill_box.set_border_width_all(2)
	draw_style_box(_pill_box, rect)
	draw_string(_font, Vector2(rect.position.x + 10, rect.position.y + 3 + _font.get_ascent(font_size)), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, fg)
