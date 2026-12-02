extends Node2D
## Decorative villagers. They never eat, earn or get saved: the city view
## tells this node how many to show and where buildings are, and they
## wander between them. Figures are created once and reused.
##
## Movement uses tweens, so no script runs per frame here.
## Art is optional: res://art/villagers/villager_<NN>.png (01, 02, ...).

const ArtLoader = preload("res://scripts/art_loader.gd")

const SPEED := 38.0   # pixels per second, in city coordinates
const COLORS := ["#d1495b", "#3d7ea6", "#edae49", "#66a182", "#8e6bb8", "#c06c3e"]

var _pool: Array = []
var _spots: Array = []
var _active := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


## Shows `count` villagers walking between `spots`. Cheap to call again
## with the same numbers.
## The first `soldiers` of them are drawn as soldiers.
func populate(spots: Array, count: int, kinds: int, soldiers: int) -> void:
	_spots = spots
	if _spots.is_empty():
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
		# Soldiers are spread through the crowd, not bunched at the front.
		var soldier := soldiers > 0 and i % 3 == 0 and i / 3 < soldiers
		if soldier != figure.soldier:
			figure.soldier = soldier
			figure.queue_redraw()
		if i < count and not figure.visible:
			figure.position = _random_spot()
			figure.show()
			_walk(figure)
		elif i >= count and figure.visible:
			figure.hide()
			if figure.tween != null:
				figure.tween.kill()
	_active = count


func _random_spot() -> Vector2:
	var spot: Vector2 = _spots[_rng.randi() % _spots.size()]
	return spot + Vector2(_rng.randf_range(-45, 45), _rng.randf_range(-6, 16))


func _walk(figure: Figure) -> void:
	if not figure.visible or _spots.is_empty():
		return
	var target := _random_spot()
	var seconds := maxf(0.5, figure.position.distance_to(target) / SPEED)
	figure.facing_left = target.x < figure.position.x
	figure.queue_redraw()
	if figure.tween != null:
		figure.tween.kill()
	figure.tween = figure.create_tween()
	figure.tween.tween_property(figure, "position", target, seconds)
	figure.tween.tween_interval(_rng.randf_range(0.5, 4.0))
	figure.tween.tween_callback(_walk.bind(figure))


class Figure extends Node2D:
	var kind := 0
	var color := Color.WHITE
	var texture: Texture2D = null
	var facing_left := false
	var soldier := false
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
