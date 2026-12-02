extends Control
## The city on screen. Everything is placed through IsoGrid: ground and road
## tiles, buildings on their footprints, props on their tiles. Drag to pan,
## pinch or scroll to zoom, tap a building to select it.
##
## Draw order: flat things (ground, river, roads) are painted first. Every
## standing thing is a node placed on the front corner of its tiles inside a
## container sorted by height on screen, which is the same as sorting by
## col + row, so whatever is in front covers what is behind.

signal building_tapped(building_id: String, screen_pos: Vector2)
signal ground_tapped

const IsoGrid = preload("res://scripts/iso_grid.gd")
const CityLayout = preload("res://scripts/city_layout.gd")
const BuildingView = preload("res://scripts/ui/building_view.gd")
const Villagers = preload("res://scripts/ui/villagers.gd")
const IsoArt = preload("res://scripts/ui/iso_art.gd")
const Prop = preload("res://scripts/ui/prop.gd")

const TAP_SLOP := 14.0
const ZOOM_MIN := 0.3
const ZOOM_MAX := 2.2
const GROUND_MARGIN := 18     # tiles of ground drawn around the city

var city_id := ""
var debug_overlay := false

var _world := Node2D.new()
var _ground := Node2D.new()
var _debug := Node2D.new()
var _villagers := Villagers.new()
var _views: Array = []
var _props: Array = []
var _touches: Dictionary = {}   # finger index -> position
var _moved := 0.0
var _bounds := Rect2()
var _layout: Dictionary = {}
var _roads: Dictionary = {}     # Vector2i -> true
var _road_level := -1
var _center_level := -1
var _built_count := -1


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_world.y_sort_enabled = true
	add_child(_world)
	# The ground is painted before everything that stands on it.
	_ground.z_index = -10
	_ground.draw.connect(_draw_ground)
	_world.add_child(_ground)
	_villagers.y_sort_enabled = true
	_world.add_child(_villagers)
	_debug.z_index = 100
	_debug.draw.connect(_draw_debug)
	_world.add_child(_debug)
	resized.connect(_clamp_pan)
	GameState.building_changed.connect(_on_building_changed)


func show_city(city: String) -> void:
	city_id = city
	IsoArt.configure()
	_layout = GameState.data.cities[city]
	_roads = CityLayout.road_tiles(_layout)
	for node in _views + _props:
		node.queue_free()
	_views.clear()
	_props.clear()

	for id in GameState.building_ids(city):
		if GameState.is_district(city, id):
			continue   # roads cover the whole city and are drawn as road tiles
		var view := BuildingView.new()
		_world.add_child(view)
		view.setup(city, id)
		_views.append(view)

	var art_set: String = _layout.get("art_set", city)
	for group in ["decor", "scenery"]:
		for item in _layout.get(group, []):
			var prop := _add_prop(item.get("kind", ""), Vector2i(int(item["cell"][0]), int(item["cell"][1])))
			prop.group = group
			prop.art_set = art_set
			prop.center_level = int(item.get("center_level", 0))
			var nudge: Array = item.get("nudge", [0, 0])
			prop.nudge = Vector2(nudge[0], nudge[1])
	_add_wall()
	_add_aqueduct()

	# The camera may roam over the city and a little beyond it.
	var wall: Dictionary = _layout.get("wall", {})
	var lo: Array = wall.get("min", [-8, -8])
	var hi: Array = wall.get("max", [8, 8])
	var corners := IsoGrid.footprint(lo[0] - 6, lo[1] - 6, hi[0] - lo[0] + 13, hi[1] - lo[1] + 13)
	_bounds = Rect2(corners[0], Vector2.ZERO)
	for corner in corners:
		_bounds = _bounds.expand(corner)

	_road_level = -1
	_built_count = -1
	_center_level = -1
	_villagers.populate({}, 0, 1, 0)
	_refresh_city_look()
	_ground.queue_redraw()
	_debug.queue_redraw()
	_fit.call_deferred()


func _add_prop(kind: String, cell: Vector2i) -> Node2D:
	var prop := Prop.new()
	prop.kind = kind
	prop.cell = cell
	prop.place()
	_world.add_child(prop)
	_props.append(prop)
	return prop


## The city wall: one piece per tile of its ring, each spanning the middle
## of its tile, so wall pieces sort among the buildings like anything else.
func _add_wall() -> void:
	var wall: Dictionary = _layout.get("wall", {})
	if not wall.has("min"):
		return
	var lo := Vector2i(int(wall["min"][0]), int(wall["min"][1]))
	var hi := Vector2i(int(wall["max"][0]), int(wall["max"][1]))
	for cell in CityLayout.wall_tiles(_layout):
		var middle := Vector2(cell.x + 0.5, cell.y + 0.5)
		var along_cols: bool = cell.y == lo.y or cell.y == hi.y
		var along_rows: bool = cell.x == lo.x or cell.x == hi.x
		var ends := []
		if along_cols and along_rows:   # a corner: two half pieces meeting in the middle
			ends = [Vector2(cell.x + (1.0 if cell.x == lo.x else 0.0), middle.y), Vector2(middle.x, cell.y + (1.0 if cell.y == lo.y else 0.0))]
		elif along_cols:
			ends = [Vector2(cell.x, middle.y), Vector2(cell.x + 1.0, middle.y)]
		else:
			ends = [Vector2(middle.x, cell.y), Vector2(middle.x, cell.y + 1.0)]
		for end in (ends if along_cols and along_rows else [ends[0]]):
			var prop := _add_prop("wall", cell)
			prop.center_level = int(wall.get("center_level", 0))
			prop.segment = [middle, end] if along_cols and along_rows else ends


func _add_aqueduct() -> void:
	var aqueduct: Dictionary = _layout.get("aqueduct", {})
	if not aqueduct.has("from"):
		return
	for cell in CityLayout.cells_between(aqueduct["from"], aqueduct["to"]):
		var prop := _add_prop("aqueduct", cell)
		prop.center_level = int(aqueduct.get("center_level", 0))
		prop.segment = [Vector2(cell.x + 0.5, cell.y), Vector2(cell.x + 0.5, cell.y + 1.0)]


func _on_building_changed(city: String, _id: String) -> void:
	if city == city_id:
		_refresh_city_look()


## Roads, decorations and villagers depend on what has been built. Redone
## only when the road level, the center level or the number of buildings
## on the map actually changes.
func _refresh_city_look() -> void:
	var road_level := 0
	var barracks := 0
	var built := 0
	for id in GameState.building_ids(city_id):
		if GameState.is_district(city_id, id):
			road_level = maxi(road_level, GameState.level(city_id, id))
			continue
		if GameState.level(city_id, id) > 0:
			built += 1
			if GameState.type_def(city_id, id).has("strength_base"):
				barracks += 1
	var center_level: int = GameState.center_level(city_id)
	if road_level != _road_level or built != _built_count or center_level != _center_level:
		_road_level = road_level
		_built_count = built
		_center_level = center_level
		_ground.queue_redraw()
		_debug.queue_redraw()
		for prop in _props:
			prop.visible = center_level >= prop.center_level
	var v: Dictionary = GameState.data.game.get("villagers", {})
	_villagers.populate(_roads, GameState.villager_cap(city_id), int(v.get("kinds", 5)), barracks * int(v.get("soldiers_per_barracks", 0)))


## Zooms so the built part of the city fits, centered between the bars.
func _fit() -> void:
	var built := Rect2()
	var any := false
	for v in _views:
		if v.is_on_map():
			var hit: Rect2 = v.hit_rect()
			var r := Rect2(hit.position + v.position, hit.size).grow(IsoGrid.tile_w)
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
	if _layout.is_empty():
		return
	var ground := Color(_layout.get("ground_color", "#63b83a"))
	var wall: Dictionary = _layout.get("wall", {})
	var lo: Array = wall.get("min", [-8, -8])
	var hi: Array = wall.get("max", [8, 8])
	var c0: int = int(lo[0]) - GROUND_MARGIN
	var c1: int = int(hi[0]) + GROUND_MARGIN
	var r0: int = int(lo[1]) - GROUND_MARGIN
	var r1: int = int(hi[1]) + GROUND_MARGIN
	# Base colour far past the tiles, then ground tiles in two shades.
	var far := IsoGrid.footprint(c0 - 200, r0 - 200, c1 - c0 + 400, r1 - r0 + 400)
	_ground.draw_colored_polygon(far, ground)
	var shade := ground.darkened(0.035)
	for col in range(c0, c1 + 1):
		for row in range(r0, r1 + 1):
			if (col + row) % 2 == 0:
				_ground.draw_colored_polygon(IsoGrid.footprint(col, row, 1, 1), shade)
	_draw_river()
	_draw_roads()


func _draw_river() -> void:
	var water := CityLayout.river_tiles(_layout)
	for cell in water:
		_ground.draw_colored_polygon(IsoGrid.footprint(cell.x, cell.y, 1, 1), Color("#3d9be0"))
	# Banks: a darker edge wherever water meets land.
	for cell in water:
		_draw_tile_edges(cell, water, Color("#2a6fb0"), 5.0)
	for cell in water:
		if (cell.x + cell.y * 3) % 4 == 0:   # a few ripples
			var m := IsoGrid.tile_center(cell.x, cell.y)
			_ground.draw_line(IsoGrid.grid_to_screen(cell.x + 0.3, cell.y + 0.5), m, Color("#7cc4f2"), 3.0)


## Roads are whole tiles. They start as dirt and are paved as the city's
## roads are upgraded. Junctions come out clean because every road tile is
## the same diamond; edges are drawn only where a road meets something else.
func _draw_roads() -> void:
	var road_type: Dictionary = {}
	for id in GameState.building_ids(city_id):
		if GameState.is_district(city_id, id):
			road_type = GameState.type_def(city_id, id)
	var paved := _road_level > 0
	var surface := Color(road_type.get("color", "#c9c3b4")) if paved else Color("#b99a66")
	var water := CityLayout.river_tiles(_layout)
	for cell in _roads:
		var bridge: bool = water.has(cell)
		_ground.draw_colored_polygon(IsoGrid.footprint(cell.x, cell.y, 1, 1), IsoArt.STONE if bridge else surface)
	var joint := surface.darkened(0.12 + 0.012 * _road_level)
	for cell in _roads:
		_draw_tile_edges(cell, _roads, surface.darkened(0.35), 4.0 if paved else 2.5)
		if paved and not water.has(cell):
			# Paving joints: more of them as the roads improve.
			var cuts := 1 + _road_level / 4
			for i in range(1, cuts + 1):
				var t := float(i) / (cuts + 1)
				_ground.draw_line(IsoGrid.grid_to_screen(cell.x + t, cell.y), IsoGrid.grid_to_screen(cell.x + t, cell.y + 1), joint, 1.5)
				_ground.draw_line(IsoGrid.grid_to_screen(cell.x, cell.y + t), IsoGrid.grid_to_screen(cell.x + 1, cell.y + t), joint, 1.5)


## Outlines the sides of a tile that do not touch another tile of the same set.
func _draw_tile_edges(cell: Vector2i, tiles: Dictionary, color: Color, width: float) -> void:
	var corners := IsoGrid.footprint(cell.x, cell.y, 1, 1)   # top, right, bottom, left
	var sides := [[Vector2i(0, -1), 0, 1], [Vector2i(1, 0), 1, 2], [Vector2i(0, 1), 2, 3], [Vector2i(-1, 0), 3, 0]]
	for side in sides:
		if not tiles.has(cell + side[0]):
			_ground.draw_line(corners[side[1]], corners[side[2]], color, width)


# ---------------------------------------------------------------- debug overlay

func set_debug_overlay(on: bool) -> void:
	debug_overlay = on
	_debug.queue_redraw()


## Problems with this city's layout and sprites, as plain sentences.
func debug_report() -> Array:
	var report: Array = CityLayout.problems(_layout, GameState.data.building_types)
	var empty: Array = CityLayout.empty_city_tiles(_layout, GameState.data.building_types)
	if not empty.is_empty():
		report.append("%d tiles inside the city hold nothing, first at %d, %d" % [empty.size(), empty[0].x, empty[0].y])
	for v in _views:
		if not v.is_on_map() or GameState.level(city_id, v.building_id) <= 0:
			continue
		var tuning: Dictionary = v.sprite_tuning()
		if tuning["scale"] != 1.0 or tuning["offset"] != Vector2.ZERO:
			report.append("%s sprite is tuned: scale %.2f, offset %d, %d" % [v.building_id, tuning["scale"], tuning["offset"].x, tuning["offset"].y])
	return report


func _draw_debug() -> void:
	if not debug_overlay or _layout.is_empty():
		return
	var wall: Dictionary = _layout.get("wall", {})
	var lo: Array = wall.get("min", [-8, -8])
	var hi: Array = wall.get("max", [8, 8])
	var c0: int = int(lo[0]) - 8
	var c1: int = int(hi[0]) + 9
	var r0: int = int(lo[1]) - 8
	var r1: int = int(hi[1]) + 9
	var line := Color(1, 1, 1, 0.28)
	for col in range(c0, c1 + 1):
		_debug.draw_line(IsoGrid.grid_to_screen(col, r0), IsoGrid.grid_to_screen(col, r1), line, 1.0)
	for row in range(r0, r1 + 1):
		_debug.draw_line(IsoGrid.grid_to_screen(c0, row), IsoGrid.grid_to_screen(c1, row), line, 1.0)
	# The grid origin, so cell numbers can be read off.
	_debug.draw_circle(IsoGrid.grid_to_screen(0, 0), 6.0, Color.WHITE)

	# Tiles claimed twice show in red.
	var claimed := {}
	var clashes := {}
	for v in _views:
		for col in range(v.cell.x, v.cell.x + v.size.x):
			for row in range(v.cell.y, v.cell.y + v.size.y):
				var cell := Vector2i(col, row)
				if claimed.has(cell) or _roads.has(cell):
					clashes[cell] = true
				claimed[cell] = true
	for cell in clashes:
		_debug.draw_colored_polygon(IsoGrid.footprint(cell.x, cell.y, 1, 1), Color(1, 0, 0, 0.55))

	var font := ThemeDB.fallback_font
	for v in _views:
		var built: bool = GameState.level(city_id, v.building_id) > 0
		var outline := IsoGrid.footprint(v.cell.x, v.cell.y, v.size.x, v.size.y)
		outline.append(outline[0])
		# Built: yellow. Bought later: blue.
		_debug.draw_polyline(outline, Color("#ffe14d") if built else Color("#4db8ff"), 3.0 if built else 1.5)
		_debug.draw_circle(v.position, 5.0, Color("#ff3df2"))   # the anchor: front corner of the footprint
		if built and v.hit_rect().has_area():
			var r: Rect2 = v.hit_rect()
			_debug.draw_rect(Rect2(r.position + v.position, r.size), Color(1, 1, 1, 0.7), false, 1.5)
			_debug.draw_string(font, v.position + Vector2(-40, -6), v.building_id, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)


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
	# Front-most first: the building furthest down the screen is drawn on top.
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
			var middle: Vector2 = v.position + (v.hit_rect() as Rect2).get_center()
			return global_position + _world.position + middle * _world.scale.x
	return global_position + size / 2.0
