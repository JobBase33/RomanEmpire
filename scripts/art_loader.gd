extends RefCounted
## The art contract: res://art/<city art set>/<building type id>_L<NN>.png
## where NN is the highest look milestone (from game.json, e.g. 01 04 07 10)
## at or below the building's level. Returns null when the file is missing,
## and the caller draws a placeholder box instead.

static var _cache: Dictionary = {}


static func milestone(level: int, milestones: Array) -> int:
	var best := int(milestones[0]) if not milestones.is_empty() else 1
	for m in milestones:
		if level >= int(m) and int(m) > best:
			best = int(m)
	return best


static func art_path(art_set: String, building_type: String, level: int, milestones: Array) -> String:
	return "res://art/%s/%s_L%02d.png" % [art_set, building_type, milestone(level, milestones)]


static func texture(art_set: String, building_type: String, level: int, milestones: Array) -> Texture2D:
	return plain_texture(art_path(art_set, building_type, level, milestones))


## Loads any optional image by path (scenery, villagers). Null when missing.
static func plain_texture(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	elif FileAccess.file_exists(path):
		# Dropped into the folder but not imported by the editor yet.
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null:
			tex = ImageTexture.create_from_image(img)
	_cache[path] = tex
	return tex
