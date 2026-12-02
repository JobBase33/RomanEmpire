extends Control
## The city on screen: fixed plots on an isometric grid, drag to pan,
## pinch or mouse wheel to zoom, tap a building to select it.

signal building_tapped(building_id: String, screen_pos: Vector2)
signal ground_tapped

const BuildingView = preload("res://scripts/ui/building_view.gd")

const TAP_SLOP := 14.0
const ZOOM_MIN := 0.6
const ZOOM_MAX := 2.2

var city_id := ""

var _world := Node2D.new()
var _ground := Node2D.new()
var _views: Array = []
var _touches: Dictionary = {}   # finger index -> position
var _moved := 0.0
var _bounds := Rect2()
var _ground_color := Color("#8fbf6a")


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_world.y_sort_enabled = true
	add_child(_world)
	_ground.z_index = -10
	_ground.draw.connect(_draw_ground)
	_world.add_child(_ground)
	resized.connect(_clamp_pan)


func show_city(city: String) -> void:
	city_id = city
	for v in _views:
		v.queue_free()
	_views.clear()
	_ground_color = Color(GameState.data.cities[city].get("ground_color", "#8fbf6a"))
	_bounds = Rect2()
	for id in GameState.building_ids(city):
		var view := BuildingView.new()
		_world.add_child(view)
		view.setup(city, id)
		_views.append(view)
		var r := Rect2(view.position - Vector2(95, 110), Vector2(190, 190))
		_bounds = r if _views.size() == 1 else _bounds.merge(r)
	_ground.queue_redraw()
	queue_redraw()
	_fit.call_deferred()


## Zooms so the whole city fits, and centers it in the space between the bars.
func _fit() -> void:
	if _bounds.size.x <= 0.0:
		return
	var zoom := clampf(minf(size.x / _bounds.size.x, size.y * 0.55 / _bounds.size.y), ZOOM_MIN, ZOOM_MAX)
	_world.scale = Vector2(zoom, zoom)
	_world.position = Vector2(size.x / 2.0, size.y * 0.42) - _bounds.get_center() * zoom


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _ground_color)


func _draw_ground() -> void:
	# A faint tile grid so the isometric layout reads without any art.
	var line := Color(0, 0, 0, 0.07)
	var tw: float = BuildingView.TILE_W
	var th: float = BuildingView.TILE_H
	for i in range(-10, 15):
		_ground.draw_line(Vector2((i + 10) * tw / 2, (i - 10) * th / 2), Vector2((i - 14) * tw / 2, (i + 14) * th / 2), line, 2.0)
		_ground.draw_line(Vector2((-10 - i) * tw / 2, (-10 + i) * th / 2), Vector2((14 - i) * tw / 2, (14 + i) * th / 2), line, 2.0)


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
