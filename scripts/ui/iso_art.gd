extends RefCounted
## Stand-in art, drawn with shapes: isometric buildings, props and trees in
## a thick-outline cartoon style. Used only where no image file exists, so
## real art replaces it piece by piece.
##
## Which shape a building uses comes from its "look" in building_types.json
## (shape, wall, roof, accent). Nothing here knows what a "forum" or a
## "temple" is called; it only knows shapes.

const IsoGrid = preload("res://scripts/iso_grid.gd")

# Half a tile's width and height on screen, taken from the one grid.
static var A := 64.0
static var B := 37.0


static func configure() -> void:
	A = IsoGrid.tile_w / 2.0
	B = IsoGrid.tile_h / 2.0
const INK := Color("#2b2118")
const STONE := Color("#cfc8b8")
const WOOD := Color("#8a5a33")


## Screen offset of a point `u, v` tiles from the middle, `z` pixels up.
static func p(u: float, v: float, z: float = 0.0) -> Vector2:
	return Vector2((u - v) * A, (u + v) * B - z)


static func poly(ci: CanvasItem, pts: Array, color: Color, line: float = 2.5) -> void:
	var arr := PackedVector2Array(pts)
	ci.draw_colored_polygon(arr, color)
	if line > 0.0:
		arr.append(arr[0])
		ci.draw_polyline(arr, INK, line)


## A block with two visible walls and a flat top, centered at tile offset `c`.
static func box(ci: CanvasItem, c: Vector2, hu: float, hv: float, z0: float, h: float, wall: Color, top: Variant = null) -> void:
	var w := p(c.x - hu, c.y + hv)
	var s := p(c.x + hu, c.y + hv)
	var e := p(c.x + hu, c.y - hv)
	var n := p(c.x - hu, c.y - hv)
	var up := Vector2(0, -z0)
	var up2 := Vector2(0, -z0 - h)
	poly(ci, [w + up, s + up, s + up2, w + up2], wall)
	poly(ci, [s + up, e + up, e + up2, s + up2], wall.darkened(0.2))
	if top != null:
		poly(ci, [n + up2, e + up2, s + up2, w + up2], top)


## A pitched roof whose gable end faces the viewer's right.
static func gable(ci: CanvasItem, c: Vector2, hu: float, hv: float, z: float, rh: float, roof: Color, wall: Color) -> void:
	var o := 0.07
	var w := p(c.x - hu - o, c.y + hv + o, z)
	var s := p(c.x + hu + o, c.y + hv + o, z)
	var e := p(c.x + hu + o, c.y - hv - o, z)
	var n := p(c.x - hu - o, c.y - hv - o, z)
	var r1 := p(c.x - hu - o, c.y, z + rh)
	var r2 := p(c.x + hu + o, c.y, z + rh)
	poly(ci, [n, e, r2, r1], roof.darkened(0.3))
	poly(ci, [p(c.x + hu, c.y + hv, z), p(c.x + hu, c.y - hv, z), p(c.x + hu, c.y, z + rh * 0.92)], wall.darkened(0.1))
	poly(ci, [w, s, r2, r1], roof)
	for i in range(1, 5):   # rows of tiles
		var t := i / 5.0
		ci.draw_line(w.lerp(r1, t), s.lerp(r2, t), roof.darkened(0.25), 1.5)


static func columns(ci: CanvasItem, from: Vector2, to: Vector2, count: int, z0: float, h: float) -> void:
	for i in count:
		var t := (i + 0.5) / count
		var base := p(lerpf(from.x, to.x, t), lerpf(from.y, to.y, t), z0)
		ci.draw_rect(Rect2(base.x - 4.5, base.y - h, 9, h), INK)
		ci.draw_rect(Rect2(base.x - 2.5, base.y - h + 2, 5, h - 4), Color("#f3eedf"))


static func patch(ci: CanvasItem, c: Vector2, hu: float, hv: float, color: Color) -> void:
	poly(ci, [p(c.x - hu, c.y - hv), p(c.x + hu, c.y - hv), p(c.x + hu, c.y + hv), p(c.x - hu, c.y + hv)], color, 2.0)


static func house(ci: CanvasItem, c: Vector2, hu: float, hv: float, h: float, rh: float, wall: Color, roof: Color) -> void:
	box(ci, c, hu, hv, 0, h, wall)
	var door := p(c.x, c.y + hv)
	ci.draw_rect(Rect2(door.x - 5, door.y - 15, 10, 15), INK)
	gable(ci, c, hu, hv, h, rh, roof, wall)


static func tent(ci: CanvasItem, c: Vector2, size: float, color: Color) -> void:
	var apex := p(c.x, c.y, size * 95.0)
	var w := p(c.x - size, c.y + size)
	var s := p(c.x + size, c.y + size)
	var e := p(c.x + size, c.y - size)
	poly(ci, [s, e, apex], color.darkened(0.25))
	poly(ci, [w, s, apex], color)
	var mid := w.lerp(s, 0.5)
	poly(ci, [mid + Vector2(-6, 0), mid + Vector2(6, 0), mid.lerp(apex, 0.45)], INK, 0.0)
	ci.draw_line(apex, apex + Vector2(0, -12), INK, 2.5)
	ci.draw_rect(Rect2(apex.x, apex.y - 12, 9, 6), Color("#d62828"))


static func stall(ci: CanvasItem, c: Vector2, color: Color) -> void:
	box(ci, c, 0.2, 0.14, 0, 12, WOOD, Color("#6fae3f"))
	var w := p(c.x - 0.26, c.y + 0.2, 26)
	var s := p(c.x + 0.26, c.y + 0.2, 26)
	var e := p(c.x + 0.26, c.y - 0.2, 38)
	var n := p(c.x - 0.26, c.y - 0.2, 38)
	for corner: Vector2 in [p(c.x - 0.24, c.y + 0.18), p(c.x + 0.24, c.y + 0.18)]:
		ci.draw_line(corner, corner + Vector2(0, -26), INK, 3.0)
	poly(ci, [n, e, s, w], Color("#f6efe2"))
	for i in [0, 2, 4]:   # stripes
		var t0: float = i / 5.0
		var t1: float = (i + 1) / 5.0
		poly(ci, [n.lerp(e, t0), n.lerp(e, t1), w.lerp(s, t1), w.lerp(s, t0)], color, 1.5)


static func barrel(ci: CanvasItem, at: Vector2) -> void:
	ci.draw_rect(Rect2(at.x - 7, at.y - 14, 14, 14), INK)
	ci.draw_rect(Rect2(at.x - 5, at.y - 12, 10, 10), WOOD)
	ci.draw_line(at + Vector2(-5, -7), at + Vector2(5, -7), INK, 1.5)


static func blob(ci: CanvasItem, at: Vector2, w: float, h: float, color: Color) -> void:
	var pts := []
	for i in 12:
		var a := TAU * i / 12.0
		pts.append(at + Vector2(cos(a) * w, -h + sin(a) * h))
	poly(ci, pts, color)


# ---------------------------------------------------------------- buildings

## Draws a building around the canvas item's origin (the middle of its
## footprint). `stage` is 0..3, one per look milestone.
static func building(ci: CanvasItem, look: Dictionary, stage: int, tiles: float) -> void:
	var wall := Color(look.get("wall", "#efe3c8"))
	var roof := Color(look.get("roof", "#d2562b"))
	var accent := Color(look.get("accent", "#d62828"))
	var k: float = [0.74, 0.84, 0.93, 1.0][clampi(stage, 0, 3)] * tiles
	var zero := Vector2.ZERO
	match look.get("shape", "house"):
		"temple":
			var hu := 0.66 * k
			var hv := 0.5 * k
			var h := (30.0 + 9.0 * stage) * minf(tiles, 1.6)
			box(ci, zero, hu + 0.1, hv + 0.1, 0, 9, STONE, STONE.lightened(0.15))
			box(ci, zero, hu * 0.74, hv * 0.74, 9, h, wall)
			columns(ci, Vector2(-hu, hv), Vector2(hu, hv), 4 + stage, 9, h)
			columns(ci, Vector2(hu, hv), Vector2(hu, -hv), 3 + stage, 9, h)
			if stage >= 1:   # banners between the front columns
				for t: float in [0.3, 0.7]:
					var at := p(hu, lerpf(hv, -hv, t), 9 + h * 0.75)
					ci.draw_rect(Rect2(at.x - 5, at.y, 10, h * 0.45), accent)
					ci.draw_rect(Rect2(at.x - 5, at.y, 10, h * 0.45), INK, false, 1.5)
			gable(ci, zero, hu, hv, 9 + h, 20.0 + 6.0 * stage, roof, wall)
			if stage >= 2:   # gold ornament on the gable
				var tip := p(hu, 0, 9 + h + 22.0 + 6.0 * stage)
				ci.draw_circle(tip, 8.0, INK)
				ci.draw_circle(tip, 6.0, Color("#f2c230"))
		"house":
			if stage >= 2:
				house(ci, Vector2(-0.22 * k, -0.2 * k), 0.34 * k, 0.3 * k, 30, 15, wall, roof)
			house(ci, Vector2(0.06 * k, 0.1 * k) if stage >= 2 else zero, 0.52 * k, 0.36 * k, 24.0 + 4.0 * stage, 16, wall, roof)
		"stall":
			var spots := [[zero], [Vector2(-0.3, -0.1), Vector2(0.28, 0.16)],
				[Vector2(-0.34, -0.2), Vector2(0.3, -0.05), Vector2(-0.05, 0.3)],
				[Vector2(-0.36, -0.3), Vector2(0.3, -0.22), Vector2(-0.3, 0.24), Vector2(0.32, 0.3)]]
			for at: Vector2 in spots[clampi(stage, 0, 3)]:
				stall(ci, at, accent)
			barrel(ci, p(0.5, 0.05))
			barrel(ci, p(-0.5, 0.42))
		"field":
			patch(ci, zero, 0.8, 0.8, Color("#d9b84a"))
			for i in range(1, 6):
				var t := -0.8 + 1.6 * i / 6.0
				ci.draw_line(p(t, -0.8), p(t, 0.8), Color("#b8962e"), 2.0)
			house(ci, Vector2(-0.38, -0.38), 0.26, 0.22, 18, 12, wall, roof)
			for i in stage + 1:
				blob(ci, p(0.42 - 0.3 * i, 0.3 + 0.12 * i), 13, 10, Color("#e8cf6a"))
		"lumber":
			patch(ci, zero, 0.75, 0.75, Color("#a98a5c"))
			house(ci, Vector2(-0.34, -0.34), 0.28, 0.24, 20, 12, wall, roof)
			for i in stage + 1:
				var at := p(0.36 - 0.34 * i, 0.3 + 0.1 * i)
				for log_at: Vector2 in [Vector2(-11, 0), Vector2(11, 0), Vector2(0, -15)]:
					ci.draw_circle(at + log_at + Vector2(0, -10), 11.0, INK)
					ci.draw_circle(at + log_at + Vector2(0, -10), 9.0, WOOD)
					ci.draw_circle(at + log_at + Vector2(0, -10), 4.0, Color("#d9b384"))
		"quarry":
			patch(ci, zero, 0.75, 0.75, Color("#a8a39a"))
			var m := p(-0.2, -0.25)
			poly(ci, [m + Vector2(-58, 8), m + Vector2(-40, -48), m + Vector2(-4, -70), m + Vector2(38, -44), m + Vector2(56, 10)], Color("#8d949b"))
			poly(ci, [m + Vector2(-40, -48), m + Vector2(-4, -70), m + Vector2(4, -30), m + Vector2(-24, -14)], Color("#b3bac0"), 2.0)
			for i in stage + 1:
				box(ci, Vector2(0.4 - 0.3 * i, 0.38 + 0.08 * i), 0.11, 0.11, 0, 14, STONE, STONE.lightened(0.2))
		"mine":
			patch(ci, zero, 0.75, 0.75, Color("#8f8474"))
			var m := p(-0.15, -0.2)
			poly(ci, [m + Vector2(-66, 12), m + Vector2(-48, -42), m + Vector2(-6, -72), m + Vector2(44, -46), m + Vector2(62, 12)], Color("#6f6a66"))
			var d := m + Vector2(-2, 12)
			poly(ci, [d + Vector2(-20, 0), d + Vector2(-20, -30), d + Vector2(0, -42), d + Vector2(20, -30), d + Vector2(20, 0)], Color("#1d1714"))
			for x: float in [-20.0, 20.0]:
				ci.draw_line(d + Vector2(x, 0), d + Vector2(x, -32), WOOD, 5.0)
			ci.draw_line(d + Vector2(-23, -32), d + Vector2(23, -32), WOOD, 5.0)
			for i in stage + 1:
				blob(ci, p(0.45 - 0.28 * i, 0.4 + 0.06 * i), 11, 7, Color(look.get("accent", "#5f7d95")))
		"workshop":
			box(ci, zero, 0.5 * k, 0.4 * k, 0, 28, wall)
			var glow := p(0.5 * k, 0)
			ci.draw_rect(Rect2(glow.x - 9, glow.y - 20, 18, 20), INK)
			ci.draw_rect(Rect2(glow.x - 6, glow.y - 17, 12, 15), Color("#ff8c1a"))
			gable(ci, zero, 0.5 * k, 0.4 * k, 28, 16, roof, wall)
			for i in (2 if stage >= 3 else 1):
				var c := Vector2(-0.22 * k + 0.3 * k * i, -0.18 * k)
				box(ci, c, 0.08, 0.08, 36, 26, STONE.darkened(0.25), INK)
				var top := p(c.x, c.y, 68)
				ci.draw_circle(top + Vector2(4, -10), 8.0, Color(1, 1, 1, 0.55))
				ci.draw_circle(top + Vector2(12, -24), 11.0, Color(1, 1, 1, 0.4))
		"tents":
			var spots := [[zero], [Vector2(-0.3, -0.12), Vector2(0.28, 0.16)],
				[Vector2(-0.32, -0.26), Vector2(0.3, -0.08), Vector2(-0.08, 0.3)],
				[Vector2(-0.38, -0.1), Vector2(0.02, 0.34), Vector2(0.4, 0.1)]]
			if stage >= 3:   # watchtower at the back
				box(ci, Vector2(0.05, -0.4), 0.13, 0.13, 0, 64, WOOD, WOOD.lightened(0.2))
				gable(ci, Vector2(0.05, -0.4), 0.18, 0.18, 64, 16, roof, WOOD)
			var i := 0
			for at: Vector2 in spots[clampi(stage, 0, 3)]:
				tent(ci, at, 0.25, accent if i % 2 == 0 else Color("#d8c690"))
				i += 1
			prop(ci, "banner", p(0.55, 0.45))
		"tower":
			# Wooden lookout first, then stone, then a ballista on top.
			var stone := stage >= 2
			var body := wall if stone else WOOD
			var h := 46.0 + 16.0 * stage
			var half := 0.2 + 0.03 * stage
			if stone:
				box(ci, zero, half + 0.05, half + 0.05, 0, 10, body.darkened(0.15), body)
			box(ci, zero, half, half, 0, h, body)
			var slit := p(0, half, h * 0.55)
			ci.draw_rect(Rect2(slit.x - 3, slit.y - 14, 6, 14), INK)
			box(ci, zero, half + 0.07, half + 0.07, h, 9, body.lightened(0.08), body.lightened(0.2))
			if stone:
				for corner: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
					box(ci, corner * (half + 0.03), 0.045, 0.045, h + 9, 9, body, body.lightened(0.2))
			else:
				gable(ci, zero, half + 0.1, half + 0.1, h + 22, 16, roof, WOOD)
				for corner: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]:
					var post := p(corner.x * (half + 0.05), corner.y * (half + 0.05), h + 9)
					ci.draw_line(post, post + Vector2(0, -15), INK, 3.0)
			if stage >= 3:   # ballista
				var top := p(0, 0, h + 18)
				ci.draw_line(top + Vector2(-20, -4), top + Vector2(20, -12), INK, 6.0)
				ci.draw_line(top + Vector2(-20, -4), top + Vector2(20, -12), WOOD, 3.0)
				ci.draw_arc(top + Vector2(12, -10), 15.0, -2.2, 0.9, 10, INK, 3.5)
				ci.draw_line(top, top + Vector2(0, 10), WOOD, 5.0)
			if stage >= 1:
				prop(ci, "banner", p(0, 0, h + (18 if stone else 38)) + Vector2(-half * A - 4, 0))
		_:
			box(ci, zero, 0.5 * k, 0.4 * k, 0, 30, wall, roof)


# ---------------------------------------------------------------- props

## Trees, rocks and city decorations, drawn standing on `at`.
static func prop(ci: CanvasItem, kind: String, at: Vector2) -> void:
	match kind:
		"tree":
			ci.draw_rect(Rect2(at.x - 4, at.y - 20, 8, 20), INK)
			ci.draw_rect(Rect2(at.x - 2, at.y - 20, 4, 18), WOOD)
			ci.draw_circle(at + Vector2(0, -36), 23.0, INK)
			ci.draw_circle(at + Vector2(0, -36), 20.5, Color("#2f8f3a"))
			ci.draw_arc(at + Vector2(0, -36), 11.0, 0.5, 5.2, 14, Color("#1f6a2b"), 3.0)
			ci.draw_circle(at + Vector2(-2, -38), 4.0, Color("#49ad4e"))
		"pine":
			ci.draw_rect(Rect2(at.x - 3, at.y - 12, 6, 12), WOOD)
			for i in 3:
				var y := -10.0 - 20.0 * i
				var half := 22.0 - 5.0 * i
				poly(ci, [at + Vector2(-half, y), at + Vector2(half, y), at + Vector2(0, y - 30)], Color("#22783a"), 2.0)
		"cypress":
			ci.draw_rect(Rect2(at.x - 2, at.y - 8, 4, 8), WOOD)
			var pts := []
			for i in 12:
				var a := TAU * i / 12.0
				pts.append(at + Vector2(cos(a) * 10.0, -34.0 + sin(a) * 28.0))
			poly(ci, pts, Color("#1f7a3c"))
			ci.draw_line(at + Vector2(-3, -52), at + Vector2(-3, -22), Color("#3aa055"), 2.5)
		"bush":
			blob(ci, at, 13, 9, Color("#3f9a45"))
		"rock":
			poly(ci, [at + Vector2(-15, 0), at + Vector2(-9, -14), at + Vector2(6, -17), at + Vector2(16, -3), at + Vector2(5, 4)], Color("#8d949b"), 2.0)
		"statue":
			ci.draw_rect(Rect2(at.x - 10, at.y - 14, 20, 14), INK)
			ci.draw_rect(Rect2(at.x - 8, at.y - 12, 16, 10), STONE)
			ci.draw_rect(Rect2(at.x - 6, at.y - 38, 12, 26), INK)
			ci.draw_rect(Rect2(at.x - 4, at.y - 36, 8, 22), Color("#e9e4d6"))
			ci.draw_circle(at + Vector2(0, -44), 7.0, INK)
			ci.draw_circle(at + Vector2(0, -44), 5.0, Color("#e9e4d6"))
		"eagle":
			ci.draw_rect(Rect2(at.x - 9, at.y - 20, 18, 20), INK)
			ci.draw_rect(Rect2(at.x - 7, at.y - 18, 14, 16), STONE)
			poly(ci, [at + Vector2(-16, -36), at + Vector2(-5, -26), at + Vector2(0, -40), at + Vector2(5, -26), at + Vector2(16, -36), at + Vector2(6, -20), at + Vector2(-6, -20)], Color("#f2c230"), 2.0)
		"brazier":
			ci.draw_line(at, at + Vector2(0, -12), INK, 4.0)
			poly(ci, [at + Vector2(-11, -20), at + Vector2(11, -20), at + Vector2(7, -10), at + Vector2(-7, -10)], Color("#3a3230"), 2.0)
			ci.draw_circle(at + Vector2(0, -25), 8.0, Color("#ff8c1a"))
			ci.draw_circle(at + Vector2(0, -24), 4.5, Color("#ffd23f"))
		"banner":
			ci.draw_line(at, at + Vector2(0, -46), INK, 3.5)
			ci.draw_rect(Rect2(at.x - 8, at.y - 46, 16, 22), INK)
			ci.draw_rect(Rect2(at.x - 6, at.y - 44, 12, 18), Color("#c1272d"))
			ci.draw_circle(at + Vector2(0, -35), 3.5, Color("#f2c230"))
		"tent":
			var c := Vector2((at.x / A + at.y / B) / 2.0, (at.y / B - at.x / A) / 2.0)
			tent(ci, c, 0.2, Color("#c1272d"))
		"barrel":
			barrel(ci, at)
		_:
			ci.draw_circle(at + Vector2(0, -6), 6.0, STONE)


# ---------------------------------------------------------------- backdrop

## A crenellated wall from grid point `a` to `b` (already in screen space).
static func wall_run(ci: CanvasItem, a: Vector2, b: Vector2) -> void:
	var up := Vector2(0, -24)
	poly(ci, [a, b, b + up, a + up], STONE.darkened(0.08))
	var steps := int(a.distance_to(b) / 26.0)
	for i in steps:
		if i % 2 == 0:
			var q := a.lerp(b, (i + 0.5) / maxf(steps, 1))
			ci.draw_rect(Rect2(q.x - 7, q.y - 34, 14, 10), INK)
			ci.draw_rect(Rect2(q.x - 5, q.y - 32, 10, 8), STONE)


static func tower(ci: CanvasItem, at: Vector2) -> void:
	ci.draw_rect(Rect2(at.x - 20, at.y - 58, 40, 62), INK)
	ci.draw_rect(Rect2(at.x - 17, at.y - 55, 34, 56), STONE.darkened(0.15))
	ci.draw_rect(Rect2(at.x - 17, at.y - 55, 17, 56), STONE)
	for x: float in [-17.0, -4.0, 9.0]:
		ci.draw_rect(Rect2(at.x + x, at.y - 66, 9, 10), INK)
		ci.draw_rect(Rect2(at.x + x + 1.5, at.y - 64.5, 6, 8), STONE)
	ci.draw_rect(Rect2(at.x - 3, at.y - 40, 6, 12), INK)


## Arches carrying water from `a` to `b` (screen space).
static func aqueduct(ci: CanvasItem, a: Vector2, b: Vector2) -> void:
	var height := 86.0
	var steps := maxi(2, int(a.distance_to(b) / 62.0))
	for i in steps + 1:
		var q := a.lerp(b, float(i) / steps)
		ci.draw_rect(Rect2(q.x - 10, q.y - height, 20, height), INK)
		ci.draw_rect(Rect2(q.x - 8, q.y - height, 16, height - 2), STONE.darkened(0.12))
		ci.draw_rect(Rect2(q.x - 8, q.y - height, 8, height - 2), STONE)
	var up := Vector2(0, -height)
	poly(ci, [a + up, b + up, b + up + Vector2(0, -20), a + up + Vector2(0, -20)], STONE)
	ci.draw_line(a + up + Vector2(0, -20), b + up + Vector2(0, -20), Color("#3aa0e0"), 7.0)
	for i in steps:
		var m := a.lerp(b, (i + 0.5) / steps) + up
		ci.draw_arc(m + Vector2(0, 16), 19.0, PI, TAU, 10, INK, 3.0)
