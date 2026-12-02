extends Control
## The city on screen: buildings at their fixed spots on an isometric grid,
## streets, scenery and walking villagers. Drag to pan, pinch or scroll to
## zoom, tap a building to select it.

signal building_tapped(building_id: String, screen_pos: Vector2)
signal ground_tapped

const BuildingView = preload("res://scripts/ui/building_view.gd")
const Villagers = preload("res://scripts/ui/villagers.gd")
const ArtLoader = preload("res://scripts/art_loader.gd")
const IsoArt = preload("res://scripts/ui/iso_art.gd")
const Prop = preload("res://scripts/ui/prop.gd")

const TAP_SLOP := 14.0
const ZOOM_MIN := 0.35
const ZOOM_MAX := 2.2

var city_id := ""

var _world := Node2D.new()
var _ground := Node2D.new()
var _villagers := Villagers.new()
var _views: Array = []
var _props: Array = []
var _center_level := -1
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
	for prop in _props:
		prop.queue_free()
	_props.clear()
	var layout: Dictionary = GameState.data.cities[city]
	for item in layout.get("decor", []):
		var prop := Prop.new()
		prop.kind = item.get("kind", "")
		prop.art_set = layout.get("art_set", city)
		prop.center_level = int(item.get("center_level", 0))
		prop.position = _iso(item["grid"][0], item["grid"][1], BuildingView.TILE_W, BuildingView.TILE_H)
		prop.hide()
		_world.add_child(prop)
		_props.append(prop)
	_road_level = -1
	_built_count = -1
	_center_level = -1
	_villagers.populate([], 0, 1, 0)
	_refresh_city_look()
	_ground.queue_redraw()
	_fit.call_deferred()


func _on_building_changed(city: String, _id: String) -> void:
	if city == city_id:
		_refresh_city_look()


## Streets, decorations and villagers depend on what has been built.
## Redone only when the road level, the center level or the number of
## buildings on the map actually changes.
func _refresh_city_look() -> void:
	var road_level := 0
	var barracks := 0
	for id in GameState.building_ids(city_id):
		if GameState.is_district(city_id, id):
			road_level = maxi(road_level, GameState.level(city_id, id))
		elif GameState.type_def(city_id, id).has("strength_base") and GameState.level(city_id, id) > 0:
			barracks += 1
	var center_level: int = GameState.center_level(city_id)
	var spots := _walk_spots()
	if road_level != _road_level or spots.size() != _built_count or center_level != _center_level:
		_road_level = road_level
		_built_count = spots.size()
		_center_level = center_level
		_ground.queue_redraw()
		for prop in _props:
			prop.visible = center_level >= prop.center_level
	var v: Dictionary = GameState.data.game.get("villagers", {})
	_villagers.populate(spots, GameState.villager_cap(city_id), int(v.get("kinds", 5)), barracks * int(v.get("soldiers_per_barracks", 0)))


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
			var r := Rect2(hit.position + v.position, hit.size).grow_individual(90.0, 110.0, 90.0, 70.0)
			built = r if not any else built.merge(r)
			any = true
	if not any:
		return
	var zoom := clampf(minf(size.x / built.size.x, size.y * 0.55 / built.size.y), ZOOM_MIN, 1.0)
	_world.scale = Vector2(zoom, zoom)
	_world.position = Vector2(size.x / 2.0, size.y * 0.45) - built.get_center() * zoom
	_clamp_pan()


# ---------------------------------------------------------------- ground

func _draw_ground() -> void:
	var tw: float = BuildingView.TILE_W
	var th: float = BuildingView.TILE_H
	var layout: Dictionary = GameState.data.cities[city_id]
	_ground.draw_rect(Rect2(-20000, -20000, 40000, 40000), _ground_color)
	_draw_river(layout.get("river", {}), tw, th)
	_draw_backdrop(layout, tw, th, false)
	_draw_streets(tw, th)
	_draw_scenery()
	_draw_backdrop(layout, tw, th, true)


## The river and its bridge. Always there: it is the lay of the land.
func _draw_river(river: Dictionary, tw: float, th: float) -> void:
	var points: Array = river.get("points", [])
	if points.size() < 2:
		return
	var line := PackedVector2Array()
	for q in points:
		line.append(_iso(q[0], q[1], tw, th))
	var width := float(river.get("width", 1.5)) * tw * 0.6
	_ground.draw_polyline(line, Color("#2a6fb0"), width + 10.0)
	_ground.draw_polyline(line, Color("#3d9be0"), width)
	_ground.draw_polyline(line, Color("#7cc4f2"), width * 0.25)
	if river.has("bridge_v"):
		var v := float(river["bridge_v"])
		var u := float(points[0][0])
		var a := _iso(u - 1.7, v, tw, th)
		var b := _iso(u + 1.7, v, tw, th)
		_ground.draw_line(a, b, IsoArt.INK, 34.0)
		_ground.draw_line(a, b, IsoArt.STONE, 28.0)
		_ground.draw_arc(a.lerp(b, 0.5) + Vector2(0, 16), 22.0, PI, TAU, 10, IsoArt.INK, 3.0)


## The city wall and the aqueduct, which arrive at the city center levels
## given in the layout file. The far sides are drawn before the streets and
## trees, the near sides after, so they overlap the right way.
func _draw_backdrop(layout: Dictionary, tw: float, th: float, near: bool) -> void:
	var level: int = GameState.center_level(city_id)
	var wall: Dictionary = layout.get("wall", {})
	if not wall.is_empty() and level >= int(wall.get("center_level", 0)):
		var lo: Array = wall["min"]
		var hi: Array = wall["max"]
		var n := _iso(lo[0], lo[1], tw, th)
		var e := _iso(hi[0], lo[1], tw, th)
		var s := _iso(hi[0], hi[1], tw, th)
		var w := _iso(lo[0], hi[1], tw, th)
		# Gates: the wall opens where the tracks and the bridge road leave the city.
		var gate_u := inverse_lerp(lo[0], hi[0], float(wall.get("gate_u", (lo[0] + hi[0]) / 2.0)))
		var gate_v := inverse_lerp(lo[1], hi[1], float(wall.get("gate_v", (lo[1] + hi[1]) / 2.0)))
		if near:
			_wall_with_gate(w, s, gate_u)
			_wall_with_gate(e, s, gate_v)
			for corner in [w, e, s]:
				IsoArt.tower(_ground, corner)
		else:
			IsoArt.wall_run(_ground, w, n)
			_wall_with_gate(n, e, gate_u)
			IsoArt.tower(_ground, n)
	var aq: Dictionary = layout.get("aqueduct", {})
	if not near and not aq.is_empty() and level >= int(aq.get("center_level", 0)):
		IsoArt.aqueduct(_ground, _iso(aq["to"][0], aq["to"][1], tw, th), _iso(aq["from"][0], aq["from"][1], tw, th))


func _iso(gx: float, gy: float, tw: float, th: float) -> Vector2:
	return Vector2((gx - gy) * tw / 2.0, (gx + gy) * th / 2.0)


## Streets run between the building blocks once roads are bought, and get
## wider as roads are upgraded. They reach as far as the city has grown.
func _draw_streets(tw: float, th: float) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in _views:
		var info: Dictionary = GameState.building_info(city_id, v.building_id)
		# The street grid covers the city; buildings outside the wall get a track.
		if v.is_on_map() and not info.get("outside", false):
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
	# Dirt tracks until roads are bought, then paving that widens with each level.
	var color := Color(road_type.get("color", "#c9c3b4")) if _road_level > 0 else Color("#b99a66")
	var width := 22.0 + 2.2 * _road_level if _road_level > 0 else 14.0
	var paths: Array = GameState.data.cities[city_id].get("paths", [])
	for pass_color in [[color.darkened(0.3), width + 7.0], [color, width]]:
		for path in paths:
			_ground.draw_line(_iso(path[0][0], path[0][1], tw, th), _iso(path[1][0], path[1][1], tw, th), pass_color[0], pass_color[1])
		var x := x0
		while x <= x1 + 0.01:
			_ground.draw_line(_iso(x, y0, tw, th), _iso(x, y1, tw, th), pass_color[0], pass_color[1])
			x += step
		var y := y0
		while y <= y1 + 0.01:
			_ground.draw_line(_iso(x0, y, tw, th), _iso(x1, y, tw, th), pass_color[0], pass_color[1])
			y += step
	if _road_level > 0:   # paving joints
		var joint := color.darkened(0.18)
		var gx := x0
		while gx <= x1 + 0.01:
			var gy := y0 + 0.25
			while gy < y1:
				var m := _iso(gx, gy, tw, th)
				_ground.draw_line(m + Vector2(-width * 0.3, -width * 0.15), m + Vector2(width * 0.3, width * 0.15), joint, 2.0)
				gy += 0.5
			gx += step
		var hy := y0
		while hy <= y1 + 0.01:
			var hx := x0 + 0.25
			while hx < x1:
				var m := _iso(hx, hy, tw, th)
				_ground.draw_line(m + Vector2(-width * 0.3, width * 0.15), m + Vector2(width * 0.3, -width * 0.15), joint, 2.0)
				hx += 0.5
			hy += step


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
		IsoArt.prop(_ground, kind, p)


func _wall_with_gate(a: Vector2, b: Vector2, t: float) -> void:
	var gap := 46.0 / maxf(a.distance_to(b), 1.0)
	var left := a.lerp(b, clampf(t - gap, 0.0, 1.0))
	var right := a.lerp(b, clampf(t + gap, 0.0, 1.0))
	IsoArt.wall_run(_ground, a, left)
	IsoArt.wall_run(_ground, right, b)
	IsoArt.tower(_ground, left)
	IsoArt.tower(_ground, right)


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
