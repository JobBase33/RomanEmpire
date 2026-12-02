extends Node2D
## One thing standing on a tile: a tree, a rock, a statue, a stretch of city
## wall or aqueduct. Each is its own node placed on the front corner of its
## tile, so it sorts with the buildings by col + row.
## Art is optional: res://art/<art set>/<group>_<kind>.png, where group is
## "scenery" or "decor".

const IsoGrid = preload("res://scripts/iso_grid.gd")
const IsoArt = preload("res://scripts/ui/iso_art.gd")
const ArtLoader = preload("res://scripts/art_loader.gd")

var kind := ""
var group := "decor"
var art_set := ""
var center_level := 0          # shown once the city center reaches this level
var cell := Vector2i.ZERO
var nudge := Vector2.ZERO      # shift inside the tile, in tile fractions
var segment: Array = []        # for walls and aqueducts: two grid points to span


func place() -> void:
	position = IsoGrid.grid_to_screen(cell.x + 1, cell.y + 1)


func _local(col: float, row: float) -> Vector2:
	return IsoGrid.grid_to_screen(col, row) - position


func _draw() -> void:
	if kind == "wall":
		IsoArt.wall_run(self, _local(segment[0].x, segment[0].y), _local(segment[1].x, segment[1].y))
		return
	if kind == "aqueduct":
		IsoArt.aqueduct(self, _local(segment[0].x, segment[0].y), _local(segment[1].x, segment[1].y))
		return
	var at := _local(cell.x + 0.5 + nudge.x, cell.y + 0.5 + nudge.y)
	var tex: Texture2D = ArtLoader.plain_texture("res://art/%s/%s_%s.png" % [art_set, group, kind])
	if tex != null:
		var w := IsoGrid.tile_w * 0.6
		var h := w * tex.get_height() / float(tex.get_width())
		draw_texture_rect(tex, Rect2(at.x - w / 2.0, at.y - h, w, h), false)
	else:
		IsoArt.prop(self, kind, at)
