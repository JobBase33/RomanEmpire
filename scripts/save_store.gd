extends RefCounted
## Reads and writes the single JSON save file.
## Writes go to a temp file first and the previous save is kept as a backup,
## so a crash mid-write never destroys progress.


static func write(path: String, save: Dictionary) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Save: cannot open %s (error %d)" % [tmp, FileAccess.get_open_error()])
		return false
	f.store_string(JSON.stringify(save, "\t"))
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.rename_absolute(path, path + ".bak")
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_error("Save: cannot move %s into place (error %d)" % [tmp, err])
		return false
	return true


## Returns {} when there is no usable save.
static func read(path: String) -> Dictionary:
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(candidate))
		if parsed is Dictionary and parsed.has("version"):
			return parsed
		push_warning("Save: %s is unreadable, trying the backup" % candidate)
	return {}


## Brings an old save up to `target_version`, one version at a time.
## Add a step here whenever the save format changes.
## Returns {} if the save is newer than this build understands.
static func migrate(save: Dictionary, target_version: int) -> Dictionary:
	var version := int(save.get("version", 0))
	if version > target_version:
		push_warning("Save: version %d is newer than this build (%d)" % [version, target_version])
		return {}
	while version < target_version:
		match version:
			_:
				pass  # e.g. `1: save["new_field"] = default`
		version += 1
	save["version"] = target_version
	return save
