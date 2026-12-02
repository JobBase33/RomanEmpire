extends Node2D
## Draws one building on the city grid. The node sits on the front (bottom)
## corner of the building's footprint, so sorting nodes by height on screen
## sorts them by col + row. The sprite stands on that corner and is scaled
## so its width matches the footprint's width; per-type "sprite" settings
## in building_types.json fine-tune scale and offset without code.

const IsoGrid = preload("res://scripts/iso_grid.gd")
const ArtLoader = preload("res://scripts/art_loader.gd")
const IsoArt = preload("res://scripts/ui/iso_art.gd")
const Fmt = preload("res://scripts/ui/fmt.gd")

const OUTLINE := Color("#2b2118")

var city_id := ""
var building_id := ""
var cell := Vector2i.ZERO      # top tile of the footprint
var size := Vector2i.ONE       # footprint in tiles

var _site := ""
var _shows_badge := false      # the first building of a site carries the collect badge
var _pending := 0
var _full := false
var _font: Font
var _pill_box := StyleBoxFlat.new()
var _sprite_rect := Rect2()    # where the image was last drawn, relative to this node


func setup(city: String, id: String) -> void:
	city_id = city
	building_id = id
	_font = ThemeDB.fallback_font
	var info: Dictionary = GameState.building_info(city, id)
	cell = Vector2i(int(info["cell"][0]), int(info["cell"][1]))
	size = Vector2i(int(info["footprint"][0]), int(info["footprint"][1]))
	_site = info["site"]
	_shows_badge = info["index"] == 0
	position = IsoGrid.footprint_front(cell.x, cell.y, size.x, size.y)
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


## A grid point as an offset from this node.
func _local(col: float, row: float) -> Vector2:
	return IsoGrid.grid_to_screen(col, row) - position


## The footprint's corners relative to this node: top, right, bottom, left.
func footprint_polygon() -> PackedVector2Array:
	var points := IsoGrid.footprint(cell.x, cell.y, size.x, size.y)
	for i in points.size():
		points[i] -= position
	return points


func _footprint_center() -> Vector2:
	return _local(cell.x + size.x / 2.0, cell.y + size.y / 2.0)


## A building that has not been bought yet is not drawn and cannot be tapped.
func is_on_map() -> bool:
	return GameState.level(city_id, building_id) > 0 or GameState.is_upgrading(city_id, building_id)


## Tap area and camera bounds, relative to this node.
func hit_rect() -> Rect2:
	if _sprite_rect.has_area():
		return _sprite_rect
	var w := IsoGrid.footprint_width(size.x, size.y)
	return Rect2(-w / 2.0, -w * 0.6, w, w * 0.6)


## Scale and offset for this building's sprite at its current look, from
## the "sprite" settings of its type: { scale, offset: [x, y] }, with
## optional overrides per look under "levels": { "L07": { ... } }.
func sprite_tuning() -> Dictionary:
	var sprite: Dictionary = GameState.type_def(city_id, building_id).get("sprite", {})
	var milestones: Array = GameState.data.game.get("art_milestones", [1])
	var key := "L%02d" % ArtLoader.milestone(GameState.level(city_id, building_id), milestones)
	var tuned: Dictionary = sprite.get("levels", {}).get(key, {})
	var offset: Array = tuned.get("offset", sprite.get("offset", [0, 0]))
	return {"scale": float(tuned.get("scale", sprite.get("scale", 1.0))), "offset": Vector2(offset[0], offset[1])}


func _texture(level: int) -> Texture2D:
	var layout: Dictionary = GameState.data.cities[city_id]
	var milestones: Array = GameState.data.game.get("art_milestones", [1])
	var building_type: String = GameState.type_id(city_id, building_id)
	var tex: Texture2D = ArtLoader.texture(layout.get("art_set", city_id), building_type, level, milestones)
	if tex == null:
		# A city without its own picture of this building borrows the fallback set's.
		tex = ArtLoader.texture(GameState.data.game.get("fallback_art_set", ""), building_type, level, milestones)
	return tex


func _draw() -> void:
	var type: Dictionary = GameState.type_def(city_id, building_id)
	var level: int = GameState.level(city_id, building_id)
	_sprite_rect = Rect2()

	if level <= 0:
		if GameState.is_upgrading(city_id, building_id):
			_draw_construction(type)
		else:
			_draw_overgrowth()
		return

	var top := Vector2(0, -IsoGrid.footprint_width(size.x, size.y) * 0.6)
	var tex := _texture(level)
	if tex != null:
		# The sprite's width matches the footprint's width, and its bottom
		# edge stands on the footprint's front corner (this node's origin).
		var tuning := sprite_tuning()
		var w: float = IsoGrid.footprint_width(size.x, size.y) * tuning["scale"]
		var h := w * tex.get_height() / float(tex.get_width())
		_sprite_rect = Rect2(Vector2(-w / 2.0, -h) + tuning["offset"], Vector2(w, h))
		draw_texture_rect(tex, _sprite_rect, false)
		top = Vector2(_sprite_rect.get_center().x, _sprite_rect.position.y)
	else:
		# No image yet: a stand-in shape for this look milestone, drawn
		# around the middle of the footprint.
		var stage := -1
		for m in GameState.data.game.get("art_milestones", [1]):
			if level >= int(m):
				stage += 1
		draw_set_transform(_footprint_center())
		IsoArt.building(self, type.get("look", {}), maxi(stage, 0), (size.x + size.y) / 2.0)
		draw_set_transform(Vector2.ZERO)

	_pill("Lv %d" % level, Vector2(0, 12), OUTLINE, Color.WHITE, 15)

	if GameState.is_upgrading(city_id, building_id):
		var left: float = GameState.upgrade_seconds_left(city_id, building_id)
		_pill("Upgrading " + Fmt.duration(left), top + Vector2(0, -16), Color("#e07a1f"), Color.WHITE, 17)

	var badge_at := top + Vector2(IsoGrid.footprint_width(size.x, size.y) * 0.22, 14)
	if _shows_badge and _full and _pending <= 0:
		# A full forge with no iron to work on.
		var input: Dictionary = GameState.consumed_input(city_id, _site)
		var need: String = GameState.data.resources_by_id.get(input.get("resource", ""), {}).get("name", "input")
		_pill("Needs " + need, badge_at, Color("#d62828"), Color.WHITE, 17)
	if _shows_badge and _pending > 0:
		var res: Dictionary = GameState.data.resources_by_id.get(GameState.produced_resource(city_id, _site), {})
		if _full:
			_pill("FULL  +%s" % Fmt.num(_pending), badge_at, Color("#d62828"), Color.WHITE, 19)
		else:
			_pill("+%s" % Fmt.num(_pending), badge_at, Color(res.get("color", "#ffffff")), OUTLINE, 17)


## A building that has been bought and is still going up: a dirt lot the
## size of its footprint with a timber frame.
func _draw_construction(type: Dictionary) -> void:
	var lot := footprint_polygon()
	draw_colored_polygon(lot, Color("#b59a6d"))
	lot.append(lot[0])
	draw_polyline(lot, OUTLINE, 2.5)
	var frame := PackedVector2Array()
	var height := IsoGrid.tile_h * 0.7
	for corner in [Vector2(0.15, 0.15), Vector2(0.85, 0.15), Vector2(0.85, 0.85), Vector2(0.15, 0.85)]:
		var base := _local(cell.x + size.x * corner.x, cell.y + size.y * corner.y)
		draw_line(base, base + Vector2(0, -height), IsoArt.WOOD, 5.0)
		frame.append(base + Vector2(0, -height))
	frame.append(frame[0])
	draw_polyline(frame, IsoArt.WOOD, 4.0)
	var middle := _footprint_center()
	_text_centered(type.get("name", building_id), middle, IsoGrid.footprint_width(size.x, size.y) * 0.7, 17, Color.WHITE)
	var left: float = GameState.upgrade_seconds_left(city_id, building_id)
	_pill("Building " + Fmt.duration(left), middle + Vector2(0, -height - 22), Color("#e07a1f"), Color.WHITE, 17)


## Land nobody has built on yet is wild: one plant per tile of the
## footprint, cleared when the building is bought. It fills the block
## without giving away what will stand there.
func _draw_overgrowth() -> void:
	var kinds: Array = GameState.data.cities[city_id].get("overgrowth", [])
	if kinds.is_empty():
		return
	var pick := hash(building_id)
	for row in range(cell.y, cell.y + size.y):
		for col in range(cell.x, cell.x + size.x):
			pick = (pick * 1103515245 + 12345) & 0x7fffffff
			IsoArt.prop(self, kinds[pick % kinds.size()], IsoGrid.tile_center(col, row) - position)


func _text_centered(text: String, center: Vector2, width: float, font_size: int, color: Color) -> void:
	var text_size := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 2)
	var pos := Vector2(center.x - width / 2.0, center.y - text_size.y / 2.0 + _font.get_ascent(font_size))
	draw_multiline_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 2, 4, Color(OUTLINE, color.a))
	draw_multiline_string(_font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 2, color)


func _pill(text: String, center: Vector2, bg: Color, fg: Color, font_size: int) -> void:
	var text_size := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var rect := Rect2(center.x - text_size.x / 2.0 - 10, center.y - text_size.y / 2.0 - 3, text_size.x + 20, text_size.y + 6)
	_pill_box.bg_color = bg
	_pill_box.border_color = OUTLINE
	_pill_box.set_border_width_all(2)
	draw_style_box(_pill_box, rect)
	draw_string(_font, Vector2(rect.position.x + 10, rect.position.y + 3 + _font.get_ascent(font_size)), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, fg)
