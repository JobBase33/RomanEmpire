extends Node2D
## Decorative villagers. They never eat, earn or get saved: the city view
## tells this node how many to show and which tiles are road, and they
## stroll from road tile to neighbouring road tile. Figures are created
## once and reused.
##
## Movement uses tweens, so no script runs per frame here.
## Art is optional: res://art/villagers/villager_<NN>.png (01, 02, ...).

const IsoGrid = preload("res://scripts/iso_grid.gd")
const ArtLoader = preload("res://scripts/art_loader.gd")

const SECONDS_PER_TILE := 2.6
const COLORS := ["#d1495b", "#3d7ea6", "#edae49", "#66a182", "#8e6bb8", "#c06c3e"]
const STEPS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var _pool: Array = []
var _roads: Dictionary = {}     # Vector2i -> true
var _road_list: Array = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


## Shows `count` villagers walking the `roads` tiles; the first `soldiers`
## of them (spread through the crowd) are drawn as soldiers. Cheap to call
## again with the same numbers.
func populate(roads: Dictionary, count: int, kinds: int, soldiers: int) -> void:
	if roads != _roads:
		_roads = roads
		_road_list = roads.keys()
		for figure in _pool:   # a different city: everyone starts somewhere new
			figure.hide()
	if _road_list.is_empty():
		count = 0
	while _pool.size() < count:
		var figure := Figure.new()
		figure.kind = _pool.size() % maxi(kinds, 1)
		figure.texture = ArtLoader.plain_texture("res://art/villagers/villager_%02d.png" % (figure.kind + 1))
		figure.color = Color(COLORS[figure.kind % COLORS.size()])
		figure.hide()
		add_child(figure)
		_pool.append(figure)
	for i in _pool.size():
		var figure: Figure = _pool[i]
		var soldier := soldiers > 0 and i % 3 == 0 and i / 3 < soldiers
		if soldier != figure.soldier:
			figure.soldier = soldier
			figure.queue_redraw()
		if i < count and not figure.visible:
			figure.cell = _road_list[_rng.randi() % _road_list.size()]
			# Each keeps to its own line within the road, so they do not walk in single file.
			figure.lane = Vector2(_rng.randf_range(0.25, 0.75), _rng.randf_range(0.25, 0.75))
			figure.position = _spot(figure)
			figure.show()
			_walk(figure)
		elif i >= count and figure.visible:
			figure.hide()
			if figure.tween != null:
				figure.tween.kill()


func _spot(figure: Figure) -> Vector2:
	return IsoGrid.grid_to_screen(figure.cell.x + figure.lane.x, figure.cell.y + figure.lane.y)


func _walk(figure: Figure) -> void:
	if not figure.visible or _road_list.is_empty():
		return
	# Prefer to keep going; turn at junctions and dead ends.
	var options := []
	for step in STEPS:
		if _roads.has(figure.cell + step) and step != -figure.heading:
			options.append(step)
	if options.is_empty():
		options = [-figure.heading] if _roads.has(figure.cell - figure.heading) else [Vector2i.ZERO]
	var step: Vector2i = figure.heading if options.has(figure.heading) and _rng.randf() < 0.7 else options[_rng.randi() % options.size()]
	figure.heading = step
	figure.cell += step
	var target := _spot(figure)
	figure.facing_left = target.x < figure.position.x
	figure.queue_redraw()
	if figure.tween != null:
		figure.tween.kill()
	figure.tween = figure.create_tween()
	figure.tween.tween_property(figure, "position", target, SECONDS_PER_TILE * _rng.randf_range(0.85, 1.2))
	if _rng.randf() < 0.15:
		figure.tween.tween_interval(_rng.randf_range(0.5, 3.0))
	figure.tween.tween_callback(_walk.bind(figure))


class Figure extends Node2D:
	var kind := 0
	var color := Color.WHITE
	var texture: Texture2D = null
	var facing_left := false
	var soldier := false
	var cell := Vector2i.ZERO
	var heading := Vector2i.ZERO
	var lane := Vector2(0.5, 0.5)
	var tween: Tween = null

	func _draw() -> void:
		if texture != null:
			var w := 30.0
			var h := w * texture.get_height() / float(texture.get_width())
			draw_set_transform(Vector2.ZERO, 0.0, Vector2(-1 if facing_left else 1, 1))
			draw_texture_rect(texture, Rect2(-w / 2.0, -h, w, h), false)
			return
		var outline := Color("#2b2118")
		var side := -1.0 if facing_left else 1.0
		draw_circle(Vector2(0, 0), 7.0, Color(0, 0, 0, 0.15))             # shadow
		draw_rect(Rect2(-6, -20, 12, 18), outline)                         # body
		draw_rect(Rect2(-4, -18, 8, 14), Color("#b9bcc2") if soldier else color)
		draw_circle(Vector2(0, -25), 7.0, outline)                         # head
		draw_circle(Vector2(0, -25), 5.0, Color("#f1c9a5"))
		if soldier:
			draw_rect(Rect2(-6, -31, 12, 5), Color("#9aa0a8"))             # helmet
			draw_rect(Rect2(-2, -36, 4, 6), Color("#d62828"))              # crest
			draw_rect(Rect2(side * 5 - 4, -19, 8, 13), outline)            # shield
			draw_rect(Rect2(side * 5 - 3, -18, 6, 11), Color("#c1272d"))
