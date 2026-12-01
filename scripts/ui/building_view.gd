extends Node2D
## Draws one building: its art if the file exists, otherwise a colored box
## with the building name. Redraws only when GameState says something changed.

const ArtLoader = preload("res://scripts/art_loader.gd")
const Fmt = preload("res://scripts/ui/fmt.gd")

const TILE_W := 150.0
const TILE_H := 75.0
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
	_pending = GameState.pending(city, _site)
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


func _box_rect() -> Rect2:
	var foot := _foot()
	var w := foot.x * 0.74
	var h := w * 0.66
	return Rect2(-w / 2.0, foot.y * 0.30 - h, w, h)


## Tap area, in this node's own coordinates.
func hit_rect() -> Rect2:
	return _box_rect().grow(10.0)


func _draw() -> void:
	var type: Dictionary = GameState.type_def(city_id, building_id)
	var level: int = GameState.level(city_id, building_id)
	var foot := _foot()
	var color := Color(type.get("color", "#888888"))
	var diamond := PackedVector2Array([
		Vector2(0, -foot.y / 2), Vector2(foot.x / 2, 0), Vector2(0, foot.y / 2), Vector2(-foot.x / 2, 0)])

	if level <= 0:
		_draw_plot(type, color, diamond)
		return

	draw_colored_polygon(diamond, Color(0, 0, 0, 0.12))
	var box := _box_rect()
	var layout: Dictionary = GameState.data.cities[city_id]
	var tex: Texture2D = ArtLoader.texture(layout.get("art_set", city_id), GameState.type_id(city_id, building_id),
			level, GameState.data.game.get("art_milestones", [1]))
	if tex != null:
		var w := foot.x
		var h := w * tex.get_height() / float(tex.get_width())
		draw_texture_rect(tex, Rect2(-w / 2.0, foot.y / 2.0 - h, w, h), false)
	else:
		draw_rect(box, color)
		draw_rect(Rect2(box.position, Vector2(box.size.x, box.size.y * 0.22)), color.lightened(0.25))
		draw_rect(box, OUTLINE, false, 5.0)
		_text_centered(type.get("name", building_id), Vector2(0, box.get_center().y + 4), box.size.x - 14, 19, Color.WHITE)

	_pill("Lv %d" % level, Vector2(0, box.end.y + 16), OUTLINE, Color.WHITE, 17)

	if GameState.is_upgrading(city_id, building_id):
		var left: float = GameState.upgrade_seconds_left(city_id, building_id)
		_pill("Upgrading " + Fmt.duration(left), Vector2(0, box.position.y - 20), Color("#e07a1f"), Color.WHITE, 17)

	if _shows_badge and _pending > 0:
		var res: Dictionary = GameState.data.resources_by_id.get(GameState.produced_resource(city_id, _site), {})
		var at := Vector2(box.end.x - 6, box.position.y + 2)
		if _full:
			_pill("FULL  +%s" % Fmt.num(_pending), at, Color("#d62828"), Color.WHITE, 19)
		else:
			_pill("+%s" % Fmt.num(_pending), at, Color(res.get("color", "#ffffff")), OUTLINE, 17)


func _draw_plot(type: Dictionary, color: Color, diamond: PackedVector2Array) -> void:
	var lock: Dictionary = GameState.lock_info(city_id, building_id)
	var open := lock.is_empty()
	var building := GameState.is_upgrading(city_id, building_id)
	draw_colored_polygon(diamond, Color(color, 0.45) if open else Color(0, 0, 0, 0.10))
	var closed := diamond.duplicate()
	closed.append(diamond[0])
	draw_polyline(closed, Color(OUTLINE, 0.8 if open else 0.3), 3.0)
	# A plot far down a group's queue stays a blank outline to keep the city readable.
	if lock.has("previous") and GameState.level(city_id, lock["previous"]) <= 0:
		return
	var text_color := Color.WHITE if open else Color(1, 1, 1, 0.75)
	_text_centered(type.get("name", building_id), Vector2(0, -9), _foot().x, 15, text_color)
	var note := "Tap to build"
	if building:
		note = "Building " + Fmt.duration(GameState.upgrade_seconds_left(city_id, building_id))
	elif lock.has("center_level"):
		note = "Center Lv %d" % lock["center_level"]
	elif lock.has("previous"):
		note = "%s Lv %d" % [GameState.building_name(city_id, lock["previous"]), lock["level"]]
	_text_centered(note, Vector2(0, 10), _foot().x, 13, text_color)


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
