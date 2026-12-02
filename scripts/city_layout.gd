extends RefCounted
## Reads a city layout file as grid cells: which tiles are road, river or
## wall, and which tiles each building stands on. Also checks a layout for
## mistakes, for the debug overlay and the tests.


## Every tile from `from` to `to` inclusive (a line or a rectangle).
static func cells_between(from: Array, to: Array) -> Array:
	var out := []
	for col in range(mini(int(from[0]), int(to[0])), maxi(int(from[0]), int(to[0])) + 1):
		for row in range(mini(int(from[1]), int(to[1])), maxi(int(from[1]), int(to[1])) + 1):
			out.append(Vector2i(col, row))
	return out


## Road tiles as a set: { Vector2i: true }.
static func road_tiles(layout: Dictionary) -> Dictionary:
	var tiles := {}
	for road in layout.get("roads", []):
		for cell in cells_between(road["from"], road["to"]):
			tiles[cell] = true
	return tiles


static func river_tiles(layout: Dictionary) -> Dictionary:
	var tiles := {}
	var river: Dictionary = layout.get("river", {})
	if river.has("from"):
		for cell in cells_between(river["from"], river["to"]):
			tiles[cell] = true
	return tiles


## The ring of tiles the city wall stands on, without its gates.
static func wall_tiles(layout: Dictionary) -> Dictionary:
	var tiles := {}
	var wall: Dictionary = layout.get("wall", {})
	if not wall.has("min"):
		return tiles
	var lo := Vector2i(int(wall["min"][0]), int(wall["min"][1]))
	var hi := Vector2i(int(wall["max"][0]), int(wall["max"][1]))
	for col in range(lo.x, hi.x + 1):
		tiles[Vector2i(col, lo.y)] = true
		tiles[Vector2i(col, hi.y)] = true
	for row in range(lo.y, hi.y + 1):
		tiles[Vector2i(lo.x, row)] = true
		tiles[Vector2i(hi.x, row)] = true
	for gate in wall.get("gates", []):
		tiles.erase(Vector2i(int(gate[0]), int(gate[1])))
	return tiles


## Every building in the layout, groups flattened:
## [{ id, type, cell: Vector2i, size: Vector2i }]. District buildings
## (roads) have no cell and are left out.
static func buildings(layout: Dictionary, building_types: Dictionary) -> Array:
	var out := []
	for entry in layout.get("buildings", []):
		var type: Dictionary = building_types.get(entry.get("type", ""), {})
		if type.get("district", false):
			continue
		var footprint: Array = type.get("footprint", [1, 1])
		for unit in entry.get("members", [entry]):
			var cell: Array = unit.get("cell", [0, 0])
			out.append({
				"id": unit["id"],
				"type": entry["type"],
				"cell": Vector2i(int(cell[0]), int(cell[1])),
				"size": Vector2i(int(footprint[0]), int(footprint[1])),
				"on_grid": float(cell[0]) == floorf(cell[0]) and float(cell[1]) == floorf(cell[1]),
			})
	return out


## Everything wrong with a layout, as plain sentences. Empty when it is clean.
static func problems(layout: Dictionary, building_types: Dictionary) -> Array:
	var found := []
	var taken := {}   # Vector2i -> what stands there
	for cell in road_tiles(layout):
		taken[cell] = "a road"
	for cell in river_tiles(layout):
		if taken.get(cell, "") != "a road":   # a road over the river is a bridge
			taken[cell] = "the river"
	var wall := wall_tiles(layout)
	for b in buildings(layout, building_types):
		if not b["on_grid"]:
			found.append("%s is not on a whole grid cell" % b["id"])
		var on_wall := 0
		for col in range(b["cell"].x, b["cell"].x + b["size"].x):
			for row in range(b["cell"].y, b["cell"].y + b["size"].y):
				var cell := Vector2i(col, row)
				if taken.has(cell):
					found.append("%s overlaps %s at %d, %d" % [b["id"], taken[cell], col, row])
				taken[cell] = b["id"]
				if wall.has(cell):
					on_wall += 1
		# Only a building that fits on the wall line (a tower) may stand on it.
		if on_wall > 0 and on_wall < b["size"].x * b["size"].y:
			found.append("%s is partly on the city wall" % b["id"])
	for cell in wall:
		if not taken.has(cell):
			taken[cell] = "the wall"
	for list_name in ["decor", "scenery"]:
		for item in layout.get(list_name, []):
			var cell := Vector2i(int(item["cell"][0]), int(item["cell"][1]))
			if taken.has(cell):
				found.append("%s \"%s\" at %d, %d is on top of %s" % [list_name, item.get("kind", ""), cell.x, cell.y, taken[cell]])
			taken[cell] = "%s \"%s\"" % [list_name, item.get("kind", "")]
	return found


## Tiles inside the outer ring of roads that hold nothing at all. A clean
## layout has none: every block is covered by buildings or decoration.
static func empty_city_tiles(layout: Dictionary, building_types: Dictionary) -> Array:
	var roads := road_tiles(layout)
	var wall: Dictionary = layout.get("wall", {})
	if not wall.has("min"):
		return []
	var filled := roads.duplicate()
	for b in buildings(layout, building_types):
		for col in range(b["cell"].x, b["cell"].x + b["size"].x):
			for row in range(b["cell"].y, b["cell"].y + b["size"].y):
				filled[Vector2i(col, row)] = true
	for item in layout.get("decor", []):
		filled[Vector2i(int(item["cell"][0]), int(item["cell"][1]))] = true
	var empty := []
	for col in range(int(wall["min"][0]) + 1, int(wall["max"][0])):
		for row in range(int(wall["min"][1]) + 1, int(wall["max"][1])):
			if not filled.has(Vector2i(col, row)):
				empty.append(Vector2i(col, row))
	return empty
