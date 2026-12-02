extends RefCounted
## Loads and checks every JSON file under res://data.
## It holds no game rules: the rules live in game_state.gd and read their
## numbers from here.

const CityLayout = preload("res://scripts/city_layout.gd")

const DATA_DIR := "res://data/"

var game: Dictionary = {}
var resources: Array = []            # ordered: [{id, name, short, color}]
var resource_ids: Array = []
var resources_by_id: Dictionary = {}
var building_types: Dictionary = {}  # type id -> definition
var hires: Dictionary = {}
var gating: Dictionary = {}          # city id -> { "<center level>": { type id: min level } }
var unlocks: Dictionary = {}         # what each city center level opens
var cities: Dictionary = {}          # city id -> layout
var city_order: Array = []
var errors: Array = []


func load_all(dir: String = DATA_DIR) -> bool:
	errors.clear()
	game = _as_dict(_read(dir + "game.json"), "game.json")
	resources = _as_array(_read(dir + "resources.json"), "resources.json")
	building_types = _as_dict(_read(dir + "building_types.json"), "building_types.json")
	hires = _as_dict(_read(dir + "hires.json"), "hires.json")
	gating = _as_dict(_read(dir + "gating.json"), "gating.json")
	unlocks = _as_dict(_read(dir + "unlocks.json"), "unlocks.json")

	resource_ids.clear()
	resources_by_id.clear()
	for r in resources:
		resource_ids.append(r["id"])
		resources_by_id[r["id"]] = r

	cities.clear()
	city_order = game.get("cities", [])
	for city_id in city_order:
		var layout := _as_dict(_read(dir + "cities/%s.json" % city_id), "cities/%s.json" % city_id)
		cities[city_id] = layout

	_validate()
	for e in errors:
		push_error("Data: " + e)
	return errors.is_empty()


func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		errors.append("missing file " + path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


func _as_dict(v: Variant, label: String) -> Dictionary:
	if v is Dictionary:
		return v
	if v != null:
		errors.append(label + " should be an object")
	return {}


func _as_array(v: Variant, label: String) -> Array:
	if v is Array:
		return v
	if v != null:
		errors.append(label + " should be a list")
	return []


func _validate() -> void:
	for key in ["cities", "starting_city", "starting_builders", "max_level", "art_milestones", "max_upgrade_seconds"]:
		if not game.has(key):
			errors.append("game.json is missing \"%s\"" % key)
	if not cities.has(game.get("starting_city", "")):
		errors.append("starting_city is not in the cities list")

	for type_id in building_types:
		var t: Dictionary = building_types[type_id]
		var produces: Variant = t.get("produces")
		if produces != null and not resources_by_id.has(produces):
			errors.append("%s produces unknown resource \"%s\"" % [type_id, produces])
		var consumes: Variant = t.get("consumes")
		if consumes is Dictionary and not resources_by_id.has(consumes.get("resource")):
			errors.append("%s consumes unknown resource \"%s\"" % [type_id, consumes.get("resource")])
		var up: Dictionary = t.get("upgrade", {})
		for key in ["material", "base_coins", "base_material", "cost_growth", "base_seconds", "time_growth"]:
			if not up.has(key):
				errors.append("%s upgrade is missing \"%s\"" % [type_id, key])
		if up.has("material") and not resources_by_id.has(up["material"]):
			errors.append("%s upgrade uses unknown material \"%s\"" % [type_id, up["material"]])
		for level_key in up.get("overrides", {}):
			var o: Dictionary = up["overrides"][level_key]
			if o.has("material") and not resources_by_id.has(o["material"]):
				errors.append("%s level %s override uses unknown material" % [type_id, level_key])

	for city_id in cities:
		var seen := {}
		var centers := 0
		for b in cities[city_id].get("buildings", []):
			if not building_types.has(b.get("type")):
				errors.append("%s entry \"%s\" has unknown type \"%s\"" % [city_id, b.get("id"), b.get("type")])
			elif building_types[b["type"]].get("is_city_center", false):
				centers += 1
			# A group lists its buildings under "members"; a single building is its own entry.
			var units: Array = b.get("members", [])
			for unit in units + [b]:
				if seen.has(unit.get("id")):
					errors.append("%s has two entries with id \"%s\"" % [city_id, unit.get("id")])
				seen[unit.get("id")] = true
			var district: bool = building_types.get(b.get("type"), {}).get("district", false)
			for unit in (units if b.has("members") else [b]):
				if not district and not (unit.get("cell") is Array and unit["cell"].size() == 2):
					errors.append("%s building \"%s\" needs a grid cell [col, row]" % [city_id, unit.get("id")])
		if centers != 1:
			errors.append("%s needs exactly one city center, found %d" % [city_id, centers])
		for problem in CityLayout.problems(cities[city_id], building_types):
			errors.append("%s layout: %s" % [city_id, problem])

	for rules_id in gating:
		if rules_id != "default" and not cities.has(rules_id):
			errors.append("gating.json has rules for unknown city \"%s\"" % rules_id)
		for level_key in gating[rules_id]:
			for type_id in gating[rules_id][level_key]:
				if not building_types.has(type_id):
					errors.append("gating for %s level %s names unknown type \"%s\"" % [rules_id, level_key, type_id])

	for cost in hires.get("slot_costs", []) + hires.get("extra_slots", {}).get("costs", []):
		for res_id in cost:
			if not resources_by_id.has(res_id):
				errors.append("hires.json uses unknown resource \"%s\"" % res_id)
	if hires.get("slot_costs", []).size() != hires.get("slot_unlock_levels", []).size():
		errors.append("hires.json: slot_costs and slot_unlock_levels must be the same length")
