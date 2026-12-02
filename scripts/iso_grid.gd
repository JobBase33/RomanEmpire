extends RefCounted
## The one isometric grid. Every road, building, tree and decoration is
## placed through grid_to_screen(); nothing on the map has a pixel position
## of its own.
##
## A tile is a diamond `tile_w` wide and `tile_h` tall (set in game.json).
## grid_to_screen(col, row) is the TOP corner of tile (col, row); whole
## numbers land on tile corners and fractions land inside tiles.

static var tile_w := 128.0
static var tile_h := 74.0


static func configure(game: Dictionary) -> void:
	var grid: Dictionary = game.get("grid", {})
	tile_w = float(grid.get("tile_width", tile_w))
	tile_h = float(grid.get("tile_height", tile_h))


static func grid_to_screen(col: float, row: float) -> Vector2:
	return Vector2((col - row) * tile_w / 2.0, (col + row) * tile_h / 2.0)


## The inverse of grid_to_screen(). floor() the result to get a tile.
static func screen_to_grid(point: Vector2) -> Vector2:
	return Vector2(point.x / tile_w + point.y / tile_h, point.y / tile_h - point.x / tile_w)


static func tile_center(col: float, row: float) -> Vector2:
	return grid_to_screen(col + 0.5, row + 0.5)


## Corners of a footprint `w` tiles by `h` tiles whose top tile is (col, row):
## top, right, bottom, left.
static func footprint(col: float, row: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([grid_to_screen(col, row), grid_to_screen(col + w, row),
			grid_to_screen(col + w, row + h), grid_to_screen(col, row + h)])


## The front (bottom) corner of a footprint: where its sprite stands, and
## what draw order is sorted by, since its height on screen grows with col + row.
static func footprint_front(col: float, row: float, w: float, h: float) -> Vector2:
	return grid_to_screen(col + w, row + h)


## Width on screen of a footprint's diamond.
static func footprint_width(w: float, h: float) -> float:
	return (w + h) * tile_w / 2.0
