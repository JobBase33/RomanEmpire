extends Control
## The city on screen: buildings at their fixed spots on an isometric grid,
## streets, scenery and walking villagers. Drag to pan, pinch or scroll to
## zoom, tap a building to select it.

signal building_tapped(building_id: String, screen_pos: Vector2)
signal ground_tapped

const BuildingView = preload("res://scripts/ui/building_view.gd")
const Villagers = preload("res://scripts/ui/villagers.gd")
const ArtLoader = preload("res://scripts/art_loader.gd")

const TAP_SLOP := 14.0
const ZOOM_MIN := 0.35
const ZOOM_MAX := 2.2

var city_id := ""

var _world := Node2D.new()
var _ground := Node2D.new()
var _villagers := Villagers.new()
var _views: Array = []
var _touches: Dictionary = {}   # finger index -> position
var _moved := 0.0
var _bounds := Rect2()
var _ground_color := Color("#8fbf6a")
var _road_level := -1
var _built_count := -1


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_world.y_sort_enabled = true
	add_child(_world)
	# The ground draws first: the grass, then streets and scenery on top of it.
	_ground.z_index = -10
	_ground.draw.connect(_draw_ground)
	_world.add_child(_ground)
	_villagers.y_sort_enabled = true
	_world.add_child(_villagers)
	resized.connect(_clamp_pan)
	GameState.building_changed.connect(_on_building_changed)


func show_city(city: String) -> void:
	city_id = city
	for v in _views:
		v.queue_free()
	_views.clear()
	_ground_color = Color(GameState.data.cities[city].get("ground_color", "#8fbf6a"))
	_bounds = Rect2()
	for id in GameState.building_ids(city):
		if GameState.is_district(city, id):
			continue   # roads cover the whole city and are drawn as streets
		var view := BuildingView.new()
		_world.add_child(view)
		view.setup(city, id)
		_views.append(view)
		var r := Rect2(view.position - Vector2(95, 110), Vector2(190, 190))
		_bounds = r if _views.size() == 1 else _bounds.merge(r)
	_road_level = -1
	_built_count = -1
	_villagers.populate([], 0, 1)
	_refresh_city_look()
	_ground.queue_redraw()
	_fit.call_deferred()


func _on_building_changed(city: String, _id: String) -> void:
	if city == city_id:
		_refresh_city_look()


## Streets and villagers depend on what has been built. Redone only when
## the road level or the number of buildings on the map actually changes.
func _refresh_city_look() -> void:
	var road_level := 0
	for id in GameState.building_ids(city_id):
		if GameState.is_district(city_id, id):
			road_level = maxi(road_level, GameState.level(city_id, id))
	var spots := _walk_spots()
	if road_level != _road_level or spots.size() != _built_count:
		_road_level = road_level
		_built_count = spots.size()
		_ground.queue_redraw()
	_villagers.populate(spots, GameState.villager_cap(city_id), int(GameState.data.game.get("villagers", {}).get("kinds", 5)))


## Places villagers walk between: the front of every building on the map.
func _walk_spots() -> Array:
	var spots := []
	for v in _views:
		if v.is_on_map():
			spots.append(v.position + Vector2(0, v.front_offset()))
	return spots


## Zooms so the built part of the city fits, centered between the bars.
func _fit() -> void:
	var built := Rect2()
	var any := false
	for v in _views:
		if v.is_on_map():
			var hit: Rect2 = v.hit_rect()
			var r := Rect2(hit.position + v.position, hit.size).grow(45.0)
			built = r if not any else built.merge(r)
			any = true
	if not any:
		return
	var zoom := clampf(minf(size.x / built.size.x, size.y * 0.55 / built.size.y), ZOOM_MIN, 1.3)
	_world.scale = Vector2(zoom, zoom)
	_world.position = Vector2(size.x / 2.0, size.y * 0.45) - built.get_center() * zoom
	_clamp_pan()


# ---------------------------------------------------------------- ground

func _draw_ground() -> void:
	var tw: float = BuildingView.TILE_W
	var th: float = BuildingView.TILE_H
	_ground.draw_rect(Rect2(-20000, -20000, 40000, 40000), _ground_color)
	# A faint tile grid so the isometric layout reads without any art.
	var line := Color(0, 0, 0, 0.05)
	for i in range(-30, 31):
		_ground.draw_line(_iso(i, -30, tw, th), _iso(i, 30, tw, th), line, 2.0)
		_ground.draw_line(_iso(-30, i, tw, th), _iso(30, i, tw, th), line, 2.0)
	_draw_streets(tw, th)
	_draw_scenery()


func _iso(gx: float, gy: float, tw: float, th: float) -> Vector2:
	return Vector2((gx - gy) * tw / 2.0, (gx + gy) * th / 2.0)


## Streets run between the building blocks once roads are bought, and get
## wider as roads are upgraded. They reach as far as the city has grown.
func _draw_streets(tw: float, th: float) -> void:
	if _road_level <= 0:
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in _views:
		if v.is_on_map():
			var info: Dictionary = GameState.building_info(city_id, v.building_id)
			var size_data: Array = GameState.type_def(city_id, v.building_id).get("size", [1, 1])
			lo = Vector2(minf(lo.x, info["grid"][0]), minf(lo.y, info["grid"][1]))
			hi = Vector2(maxf(hi.x, info["grid"][0] + size_data[0]), maxf(hi.y, info["grid"][1] + size_data[1]))
	if lo.x == INF:
		return
	# Streets run on the grid lines between building blocks; the layout
	# file says how far apart the blocks are.
	var streets: Dictionary = GameState.data.cities[city_id].get("streets", {})
	var step := maxf(1.0, float(streets.get("spacing", 2.0)))
	var offset := float(streets.get("offset", 0.0))
	var x0 := floorf((lo.x - offset) / step) * step + offset
	var x1 := ceilf((hi.x - offset) / step) * step + offset
	var y0 := floorf((lo.y - offset) / step) * step + offset
	var y1 := ceilf((hi.y - offset) / step) * step + offset
	var road_type: Dictionary = {}
	for id in GameState.building_ids(city_id):
		if GameState.is_district(city_id, id):
			road_type = GameState.type_def(city_id, id)
	var color := Color(road_type.get("color", "#c9b28a"))
	var width := 10.0 + 1.6 * _road_level
	for pass_color in [[color.darkened(0.35), width + 6.0], [color, width]]:
		var x := x0
		while x <= x1 + 0.01:
			_ground.draw_line(_iso(x, y0, tw, th), _iso(x, y1, tw, th), pass_color[0], pass_color[1])
			x += step
		var y := y0
		while y <= y1 + 0.01:
			_ground.draw_line(_iso(x0, y, tw, th), _iso(x1, y, tw, th), pass_color[0], pass_color[1])
			y += step


## Trees, bushes and rocks from the layout file. Art is optional:
## res://art/<city>/scenery_<kind>.png, otherwise a simple shape.
func _draw_scenery() -> void:
	var layout: Dictionary = GameState.data.cities[city_id]
	var art_set: String = layout.get("art_set", city_id)
	var items: Array = layout.get("scenery", []).duplicate()
	items.sort_custom(func(a, b): return a["grid"][0] + a["grid"][1] < b["grid"][0] + b["grid"][1])
	for item in items:
		var p := _iso(item["grid"][0], item["grid"][1], BuildingView.TILE_W, BuildingView.TILE_H)
		var kind: String = item.get("kind", "tree")
		var tex: Texture2D = ArtLoader.plain_texture("res://art/%s/scenery_%s.png" % [art_set, kind])
		if tex != null:
			var w := 70.0
			var h := w * tex.get_height() / float(tex.get_width())
			_ground.draw_texture_rect(tex, Rect2(p.x - w / 2.0, p.y - h, w, h), false)
			continue
		match kind:
			"tree":
				_ground.draw_rect(Rect2(p.x - 4, p.y - 22, 8, 22), Color("#6b4a2b"))
				_ground.draw_circle(p + Vector2(0, -34), 20.0, Color("#2f6b34"))
				_ground.draw_circle(p + Vector2(-5, -39), 12.0, Color("#3f8a45"))
			"bush":
				_ground.draw_circle(p + Vector2(0, -8), 12.0, Color("#3f8a45"))
				_ground.draw_circle(p + Vector2(9, -5), 9.0, Color("#4f9d52"))
			_:
				_ground.draw_colored_polygon(PackedVector2Array([
					p + Vector2(-13, 0), p + Vector2(-7, -13), p + Vector2(6, -15), p + Vector2(14, -2), p + Vector2(4, 4)]),
					Color("#8d949b"))


# ---------------------------------------------------------------- input

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index, event.position)
	elif event is InputEventScreenDrag:
		_move(event.index, event.position, event.relative)
	elif event is InputEventMouseButton:
		# A real mouse (desktop). Mouse events that Godot makes up from a
		# finger on a phone are skipped, since the touch was handled above.
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(0, event.position)
			else:
				_release(0, event.position)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(event.position, 1.1)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(event.position, 1.0 / 1.1)
	elif event is InputEventMouseMotion:
		if event.device != InputEvent.DEVICE_ID_EMULATION and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_move(0, event.position, event.relative)
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.factor)
	elif event is InputEventPanGesture:
		# Two-finger scroll on a trackpad zooms.
		_zoom_at(event.position, 1.0 - event.delta.y * 0.05)


func _press(index: int, pos: Vector2) -> void:
	if _touches.is_empty():
		_moved = 0.0
	_touches[index] = pos


func _release(index: int, pos: Vector2) -> void:
	if not _touches.has(index):
		return
	if _touches.size() == 1 and _moved < TAP_SLOP:
		_tap(pos)
	_touches.erase(index)


func _move(index: int, pos: Vector2, relative: Vector2) -> void:
	if not _touches.has(index):
		return
	if _touches.size() == 1:
		_world.position += relative
		_moved += relative.length()
	elif _touches.size() == 2:
		var other: Vector2 = _touches[_other_finger(index)]
		var before: float = (_touches[index] as Vector2).distance_to(other)
		var after: float = pos.distance_to(other)
		if before > 1.0:
			_zoom_at((pos + other) / 2.0, after / before)
		_moved = TAP_SLOP
	_touches[index] = pos
	_clamp_pan()


func _other_finger(index: int) -> int:
	for i in _touches:
		if i != index:
			return i
	return index


func _zoom_at(point: Vector2, factor: float) -> void:
	var old := _world.scale.x
	var zoom := clampf(old * factor, ZOOM_MIN, ZOOM_MAX)
	_world.position = point - (point - _world.position) * (zoom / old)
	_world.scale = Vector2(zoom, zoom)
	_clamp_pan()


## Keeps part of the city on screen however far the player drags.
func _clamp_pan() -> void:
	if _bounds.size.x <= 0.0:
		return
	var zoom := _world.scale.x
	var lo := Vector2(size.x * 0.25, size.y * 0.25) - _bounds.end * zoom
	var hi := Vector2(size.x * 0.75, size.y * 0.75) - _bounds.position * zoom
	_world.position = Vector2(clampf(_world.position.x, minf(lo.x, hi.x), maxf(lo.x, hi.x)),
			clampf(_world.position.y, minf(lo.y, hi.y), maxf(lo.y, hi.y)))


func _tap(screen_pos: Vector2) -> void:
	var p := (screen_pos - _world.position) / _world.scale.x
	# Front-most first: the building lowest on screen is drawn on top.
	var best: Node2D = null
	for v in _views:
		if v.is_on_map() and (v.hit_rect() as Rect2).has_point(p - v.position) and (best == null or v.position.y > best.position.y):
			best = v
	if best != null:
		building_tapped.emit(best.building_id, screen_pos + global_position)
	else:
		ground_tapped.emit()


## Where a building sits on screen, for floating text.
func screen_pos_of(building_id: String) -> Vector2:
	for v in _views:
		if v.building_id == building_id:
			return global_position + _world.position + v.position * _world.scale.x
	return global_position + size / 2.0
