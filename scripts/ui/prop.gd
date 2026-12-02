extends Node2D
## One city decoration (statue, brazier, cypress, banner...). It is its own
## node so it sorts correctly in front of and behind buildings.
## Art is optional: res://art/<art set>/decor_<kind>.png.

const IsoArt = preload("res://scripts/ui/iso_art.gd")
const ArtLoader = preload("res://scripts/art_loader.gd")

var kind := ""
var art_set := ""
var center_level := 0


func _draw() -> void:
	var tex: Texture2D = ArtLoader.plain_texture("res://art/%s/decor_%s.png" % [art_set, kind])
	if tex != null:
		var w := 60.0
		var h := w * tex.get_height() / float(tex.get_width())
		draw_texture_rect(tex, Rect2(-w / 2.0, -h, w, h), false)
	else:
		IsoArt.prop(self, kind, Vector2.ZERO)
