extends Node
## All game state and all game math. Screens only read from here and call
## the action functions (collect, start_upgrade, hire); they never do math.
##
## Nothing is simulated per frame. A building's waiting output is worked out
## from its "last collected" time whenever someone asks, which is also how
## offline earnings work. One timer ticks once a second to finish upgrades
## and to tell the screen when a number it shows has changed.

signal resource_changed(resource_id: String, amount: int)
signal builders_changed(free: int, total: int)
## Level, hires, lock state or upgrade state of a building changed.
signal building_changed(city_id: String, building_id: String)
## The whole-number amount waiting in a building, or its "full" flag, changed.
signal pending_changed(city_id: String, building_id: String, amount: int, full: bool)
signal upgrade_started(city_id: String, building_id: String, finish_time: float)
signal upgrade_finished(city_id: String, building_id: String, new_level: int)
signal city_unlocked(city_id: String)
signal active_city_changed(city_id: String)
## Once a second, for countdown labels that are on screen.
signal ticked(now: float)
signal game_loaded
signal game_saved

const GameData = preload("res://scripts/game_data.gd")
const SaveStore = preload("res://scripts/save_store.gd")

## Tests set these before calling start() or new_game().
var data: GameData = null
var clock: Callable = Callable()
var save_path := "user://save.json"
var auto_start := true

var resources: Dictionary = {}    # resource id -> whole amount
var builders_total := 0
var cities: Dictionary = {}       # city id -> { unlocked, buildings: { id -> { level, hires, last_collected } } }
var upgrades: Array = []          # [{ city, building, start_time, finish_time }]
var strength := 0                 # reserved for the Colosseum
var purchases: Dictionary = {}    # reserved for the shop
var active_city := ""

var _last_time := 0.0             # the latest time ever seen; time never goes below this
var _pending_cache: Dictionary = {}
var _started := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if auto_start:
		start()


## Loads data, loads or creates the save, and starts the timers.
func start() -> void:
	if data == null:
		data = GameData.new()
		data.load_all()
	new_game()
	load_game()
	_add_timer(float(data.game.get("tick_seconds", 1)), tick)
	_add_timer(float(data.game.get("autosave_seconds", 30)), save_game)
	_started = true
	tick()


func _add_timer(seconds: float, callback: Callable) -> void:
	var timer := Timer.new()
	timer.wait_time = maxf(seconds, 1.0)  # never faster than once a second
	timer.autostart = true
	timer.timeout.connect(callback)
	add_child(timer)


func _notification(what: int) -> void:
	if not _started:
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, \
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST:
			save_game()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			tick()


# ---------------------------------------------------------------- time

## Current time in seconds. Uses the phone's clock but never goes backward:
## if the clock is set back, time stands still until the clock catches up.
func now() -> float:
	var t: float = clock.call() if clock.is_valid() else Time.get_unix_time_from_system()
	if t > _last_time:
		_last_time = t
	return _last_time


func tick() -> void:
	var t := now()
	_complete_due_upgrades(t)
	_refresh_pending(active_city)
	ticked.emit(t)


# ---------------------------------------------------------------- lookups

func building_ids(city_id: String) -> Array:
	var ids := []
	for entry in data.cities[city_id].get("buildings", []):
		ids.append(entry["id"])
	return ids


## The building's entry in the city layout file.
func layout_entry(city_id: String, building_id: String) -> Dictionary:
	for entry in data.cities[city_id].get("buildings", []):
		if entry["id"] == building_id:
			return entry
	return {}


func type_id(city_id: String, building_id: String) -> String:
	return layout_entry(city_id, building_id).get("type", "")


func type_def(city_id: String, building_id: String) -> Dictionary:
	return data.building_types.get(type_id(city_id, building_id), {})


func building_name(city_id: String, building_id: String) -> String:
	return type_def(city_id, building_id).get("name", building_id)


func level(city_id: String, building_id: String) -> int:
	return int(_state(city_id, building_id).get("level", 0))


func hires(city_id: String, building_id: String) -> int:
	return int(_state(city_id, building_id).get("hires", 0))


func max_level() -> int:
	return int(data.game.get("max_level", 10))


func center_id(city_id: String) -> String:
	for entry in data.cities[city_id].get("buildings", []):
		if data.building_types.get(entry["type"], {}).get("is_city_center", false):
			return entry["id"]
	return ""


func center_level(city_id: String) -> int:
	return level(city_id, center_id(city_id))


func is_center(city_id: String, building_id: String) -> bool:
	return type_def(city_id, building_id).get("is_city_center", false)


func is_city_unlocked(city_id: String) -> bool:
	return cities.get(city_id, {}).get("unlocked", false)


## A plot is locked until the city center reaches the level in the layout file.
func is_unlocked(city_id: String, building_id: String) -> bool:
	var need := int(layout_entry(city_id, building_id).get("unlock_center_level", 0))
	return center_level(city_id) >= need


func unlock_center_level(city_id: String, building_id: String) -> int:
	return int(layout_entry(city_id, building_id).get("unlock_center_level", 0))


func resource_amount(resource_id: String) -> int:
	return int(resources.get(resource_id, 0))


func builders_free() -> int:
	return builders_total - upgrades.size()


func _state(city_id: String, building_id: String) -> Dictionary:
	return cities.get(city_id, {}).get("buildings", {}).get(building_id, {})


# ---------------------------------------------------------------- production

func produced_resource(city_id: String, building_id: String) -> String:
	var produces: Variant = type_def(city_id, building_id).get("produces")
	return produces if produces != null else ""


## Output per hour. Pass a level to preview another level; -1 means current.
func rate_per_hour(city_id: String, building_id: String, at_level: int = -1, with_hires: int = -1) -> float:
	var t := type_def(city_id, building_id)
	var lv := at_level if at_level >= 0 else level(city_id, building_id)
	if lv <= 0 or t.get("produces") == null:
		return 0.0
	var h := with_hires if with_hires >= 0 else hires(city_id, building_id)
	var base := float(t.get("base_rate_per_hour", 0)) * pow(float(t.get("rate_growth", 1)), lv - 1)
	return base * (1.0 + h * float(data.hires.get("output_bonus_per_hire", 0)))


func storage_cap(city_id: String, building_id: String, at_level: int = -1) -> int:
	var t := type_def(city_id, building_id)
	var lv := at_level if at_level >= 0 else level(city_id, building_id)
	if lv <= 0 or t.get("produces") == null:
		return 0
	return int(round(float(t.get("base_storage", 0)) * pow(float(t.get("storage_growth", 1)), lv - 1)))


## Exact amount waiting at time `at` (default: now), capped by storage.
func pending_exact(city_id: String, building_id: String, at: float = -1.0) -> float:
	var st := _state(city_id, building_id)
	if st.is_empty():
		return 0.0
	var t := at if at >= 0.0 else now()
	var elapsed := maxf(0.0, t - float(st["last_collected"]))
	var amount := elapsed * rate_per_hour(city_id, building_id) / 3600.0
	return minf(amount, float(storage_cap(city_id, building_id)))


## Whole units waiting, which is what the player sees and collects.
func pending(city_id: String, building_id: String) -> int:
	return int(floor(pending_exact(city_id, building_id) + 0.000001))


func is_full(city_id: String, building_id: String) -> bool:
	var cap := storage_cap(city_id, building_id)
	return cap > 0 and pending(city_id, building_id) >= cap


## Seconds until storage is full (0 when already full or not producing).
func seconds_until_full(city_id: String, building_id: String) -> float:
	var rate := rate_per_hour(city_id, building_id)
	if rate <= 0.0:
		return 0.0
	var missing := float(storage_cap(city_id, building_id)) - pending_exact(city_id, building_id)
	return maxf(0.0, missing / rate * 3600.0)


## Moves the waiting whole units into the player's resources. Returns the amount.
func collect(city_id: String, building_id: String) -> int:
	var st := _state(city_id, building_id)
	var amount := pending(city_id, building_id)
	if st.is_empty() or amount <= 0:
		return 0
	var t := now()
	var leftover := maxf(0.0, pending_exact(city_id, building_id, t) - amount)
	_set_waiting(city_id, building_id, t, leftover)
	_add_resource(produced_resource(city_id, building_id), amount)
	_refresh_pending_one(city_id, building_id)
	return amount


## Rewrites "last collected" so that exactly `amount` is waiting at time `at`
## under the building's current rate. Used when the rate changes, so that
## what was already earned is kept and nothing is earned retroactively.
func _set_waiting(city_id: String, building_id: String, at: float, amount: float) -> void:
	var st := _state(city_id, building_id)
	var rate := rate_per_hour(city_id, building_id)
	st["last_collected"] = at - amount / rate * 3600.0 if rate > 0.0 else at


func _add_resource(resource_id: String, delta: int) -> void:
	if resource_id == "" or delta == 0:
		return
	resources[resource_id] = resource_amount(resource_id) + delta
	resource_changed.emit(resource_id, resources[resource_id])


# ---------------------------------------------------------------- upgrades

## Cost and time of the next level (or of building the plot, from level 0).
## Returns { target, coins, material, material_amount, seconds }.
func upgrade_cost(city_id: String, building_id: String) -> Dictionary:
	var up: Dictionary = type_def(city_id, building_id).get("upgrade", {})
	var target := level(city_id, building_id) + 1
	var steps := target - 1
	var cost_growth := float(up.get("cost_growth", 1.5))
	var cost := {
		"target": target,
		"coins": int(round(float(up.get("base_coins", 0)) * pow(cost_growth, steps))),
		"material": up.get("material", ""),
		"material_amount": int(round(float(up.get("base_material", 0)) * pow(cost_growth, steps))),
		"seconds": float(up.get("base_seconds", 0)) * pow(float(up.get("time_growth", 1)), steps),
	}
	# Hand-tuned exceptions for single levels.
	var override: Dictionary = up.get("overrides", {}).get(str(target), {})
	for key in override:
		cost[key] = override[key]
	cost["coins"] = int(cost["coins"])
	cost["material_amount"] = int(cost["material_amount"])
	cost["seconds"] = int(round(minf(float(cost["seconds"]), float(data.game.get("max_upgrade_seconds", 43200)))))
	return cost


func upgrade_in_progress(city_id: String, building_id: String) -> Dictionary:
	for u in upgrades:
		if u["city"] == city_id and u["building"] == building_id:
			return u
	return {}


func is_upgrading(city_id: String, building_id: String) -> bool:
	return not upgrade_in_progress(city_id, building_id).is_empty()


func upgrade_seconds_left(city_id: String, building_id: String) -> float:
	var u := upgrade_in_progress(city_id, building_id)
	return maxf(0.0, float(u["finish_time"]) - now()) if not u.is_empty() else 0.0


## What the city center's next level needs.
## Returns [{ type, name, need, have, met }].
func center_requirements(city_id: String) -> Array:
	var target := center_level(city_id) + 1
	var rules: Dictionary = data.gating.get(city_id, {}).get(str(target), {})
	var out := []
	for req_type in rules:
		var have := 0
		for entry in data.cities[city_id].get("buildings", []):
			if entry["type"] == req_type:
				have = maxi(have, level(city_id, entry["id"]))
		var need := int(rules[req_type])
		out.append({
			"type": req_type,
			"name": data.building_types.get(req_type, {}).get("name", req_type),
			"need": need,
			"have": have,
			"met": have >= need,
		})
	return out


## "" when the upgrade can start, otherwise one of:
## locked, max_level, upgrading, requirements, no_builder, coins, material.
func upgrade_block_reason(city_id: String, building_id: String) -> String:
	if _state(city_id, building_id).is_empty() or not is_unlocked(city_id, building_id):
		return "locked"
	if level(city_id, building_id) >= max_level():
		return "max_level"
	if is_upgrading(city_id, building_id):
		return "upgrading"
	if is_center(city_id, building_id):
		for req in center_requirements(city_id):
			if not req["met"]:
				return "requirements"
	if builders_free() <= 0:
		return "no_builder"
	var cost := upgrade_cost(city_id, building_id)
	if resource_amount("coins") < cost["coins"]:
		return "coins"
	if resource_amount(cost["material"]) < cost["material_amount"]:
		return "material"
	return ""


func start_upgrade(city_id: String, building_id: String) -> bool:
	if upgrade_block_reason(city_id, building_id) != "":
		return false
	var cost := upgrade_cost(city_id, building_id)
	_add_resource("coins", -cost["coins"])
	_add_resource(cost["material"], -cost["material_amount"])
	var t := now()
	var u := {"city": city_id, "building": building_id, "start_time": t, "finish_time": t + cost["seconds"]}
	upgrades.append(u)
	builders_changed.emit(builders_free(), builders_total)
	building_changed.emit(city_id, building_id)
	upgrade_started.emit(city_id, building_id, u["finish_time"])
	return true


func _complete_due_upgrades(t: float) -> void:
	if upgrades.is_empty():
		return
	var due := upgrades.filter(func(u): return float(u["finish_time"]) <= t)
	if due.is_empty():
		return
	due.sort_custom(func(a, b): return float(a["finish_time"]) < float(b["finish_time"]))
	for u in due:
		upgrades.erase(u)
		_apply_level_up(u["city"], u["building"], float(u["finish_time"]))
	builders_changed.emit(builders_free(), builders_total)


## Raises the level as of time `at` (the moment the timer ran out, which may
## be long ago if the app was closed), keeping what was earned before it.
func _apply_level_up(city_id: String, building_id: String, at: float) -> void:
	var st := _state(city_id, building_id)
	if st.is_empty():
		return
	var earned := pending_exact(city_id, building_id, at)
	st["level"] = mini(level(city_id, building_id) + 1, max_level())
	_set_waiting(city_id, building_id, at, earned)
	upgrade_finished.emit(city_id, building_id, st["level"])
	if is_center(city_id, building_id):
		# A new center level can unlock plots, so refresh the whole city.
		for id in building_ids(city_id):
			building_changed.emit(city_id, id)
		if st["level"] >= max_level():
			_unlock_next_city(city_id)
	else:
		building_changed.emit(city_id, building_id)
	_refresh_pending_one(city_id, building_id)


func _unlock_next_city(city_id: String) -> void:
	var i := data.city_order.find(city_id)
	if i < 0 or i + 1 >= data.city_order.size():
		return
	var next_id: String = data.city_order[i + 1]
	if not is_city_unlocked(next_id):
		cities[next_id]["unlocked"] = true
		for id in building_ids(next_id):
			_state(next_id, id)["last_collected"] = now()
		city_unlocked.emit(next_id)


# ---------------------------------------------------------------- hires

func hire_slots_total() -> int:
	return data.hires.get("slot_unlock_levels", []).size()


## Slots opened by the building's current level.
func hire_slots_unlocked(city_id: String, building_id: String) -> int:
	var lv := level(city_id, building_id)
	var count := 0
	for need in data.hires.get("slot_unlock_levels", []):
		if lv >= int(need):
			count += 1
	return count


## Level that opens the next hire slot, or 0 if all are open.
func next_hire_slot_level(city_id: String, building_id: String) -> int:
	var levels: Array = data.hires.get("slot_unlock_levels", [])
	var open := hire_slots_unlocked(city_id, building_id)
	return int(levels[open]) if open < levels.size() else 0


## Cost of the next hire as { resource id: amount }, or {} if all are hired.
func hire_cost(city_id: String, building_id: String) -> Dictionary:
	var costs: Array = data.hires.get("slot_costs", [])
	var h := hires(city_id, building_id)
	return costs[h] if h < costs.size() else {}


## "" when a hire is possible, otherwise: locked, no_output, all_hired, slot_locked, cost.
func hire_block_reason(city_id: String, building_id: String) -> String:
	if level(city_id, building_id) <= 0:
		return "locked"
	if produced_resource(city_id, building_id) == "":
		return "no_output"
	var h := hires(city_id, building_id)
	if h >= hire_slots_total():
		return "all_hired"
	if h >= hire_slots_unlocked(city_id, building_id):
		return "slot_locked"
	var cost := hire_cost(city_id, building_id)
	for res_id in cost:
		if resource_amount(res_id) < int(cost[res_id]):
			return "cost"
	return ""


func hire(city_id: String, building_id: String) -> bool:
	if hire_block_reason(city_id, building_id) != "":
		return false
	var cost := hire_cost(city_id, building_id)
	for res_id in cost:
		_add_resource(res_id, -int(cost[res_id]))
	var t := now()
	var earned := pending_exact(city_id, building_id, t)
	var st := _state(city_id, building_id)
	st["hires"] = hires(city_id, building_id) + 1
	_set_waiting(city_id, building_id, t, earned)
	building_changed.emit(city_id, building_id)
	return true


## How many decorative villagers this city may show. They are not saved;
## the walkers (a later session) are rebuilt from this.
func villager_cap(city_id: String) -> int:
	var v: Dictionary = data.game.get("villagers", {})
	var total := int(v.get("base_cap", 0))
	for id in building_ids(city_id):
		total += hires(city_id, id) * int(v.get("cap_per_hire", 0))
	return mini(total, int(v.get("max_on_screen", total)))


# ---------------------------------------------------------------- screen updates

func set_active_city(city_id: String) -> void:
	if not is_city_unlocked(city_id) or city_id == active_city:
		return
	active_city = city_id
	_pending_cache.clear()
	active_city_changed.emit(city_id)
	_refresh_pending(city_id)


## Once a second at most: tells the screen about buildings of the city on
## screen whose visible number changed. Other cities cost nothing.
func _refresh_pending(city_id: String) -> void:
	if not cities.has(city_id):
		return
	for id in cities[city_id]["buildings"]:
		_refresh_pending_one(city_id, id)


func _refresh_pending_one(city_id: String, building_id: String) -> void:
	if city_id != active_city:
		return
	var amount := pending(city_id, building_id)
	var cap := storage_cap(city_id, building_id)
	var full := cap > 0 and amount >= cap
	var cached: Variant = _pending_cache.get(building_id)
	if cached == null or cached[0] != amount or cached[1] != full:
		_pending_cache[building_id] = [amount, full]
		pending_changed.emit(city_id, building_id, amount, full)


# ---------------------------------------------------------------- new game, save, load

func new_game() -> void:
	var t := now()
	resources.clear()
	for res_id in data.resource_ids:
		resources[res_id] = int(data.game.get("starting_resources", {}).get(res_id, 0))
	builders_total = int(data.game.get("starting_builders", 2))
	upgrades.clear()
	strength = 0
	purchases.clear()
	cities.clear()
	for city_id in data.city_order:
		var buildings := {}
		for entry in data.cities[city_id].get("buildings", []):
			buildings[entry["id"]] = _fresh_building(entry, t)
		cities[city_id] = {"unlocked": city_id == data.game.get("starting_city"), "buildings": buildings}
	active_city = data.game.get("starting_city", "")
	_pending_cache.clear()


func _fresh_building(entry: Dictionary, t: float) -> Dictionary:
	return {"level": int(entry.get("start_level", 0)), "hires": 0, "last_collected": t}


func to_save() -> Dictionary:
	return {
		"version": int(data.game.get("save_version", 1)),
		"last_seen_time": now(),
		"resources": resources.duplicate(),
		"builders": builders_total,
		"cities": cities.duplicate(true),
		"upgrades": upgrades.duplicate(true),
		"strength": strength,
		"purchases": purchases.duplicate(true),
		"active_city": active_city,
	}


## Replaces the current state with a save. Anything the save lacks (a
## building added in an update, say) keeps its new-game value.
func apply_save(save: Dictionary) -> void:
	new_game()
	# Time never goes backward, even across restarts.
	_last_time = maxf(_last_time, float(save.get("last_seen_time", 0.0)))
	var t := now()

	for res_id in save.get("resources", {}):
		if resources.has(res_id):
			resources[res_id] = maxi(0, int(save["resources"][res_id]))
	builders_total = maxi(int(save.get("builders", builders_total)), int(data.game.get("starting_builders", 2)))
	strength = int(save.get("strength", 0))
	purchases = save.get("purchases", {}).duplicate(true)

	for city_id in save.get("cities", {}):
		if not cities.has(city_id):
			continue
		var saved_city: Dictionary = save["cities"][city_id]
		cities[city_id]["unlocked"] = bool(saved_city.get("unlocked", false)) or cities[city_id]["unlocked"]
		for building_id in saved_city.get("buildings", {}):
			var st := _state(city_id, building_id)
			if st.is_empty():
				continue
			var saved: Dictionary = saved_city["buildings"][building_id]
			st["level"] = clampi(int(saved.get("level", 0)), 0, max_level())
			st["hires"] = clampi(int(saved.get("hires", 0)), 0, hire_slots_total())
			st["last_collected"] = minf(float(saved.get("last_collected", t)), t)

	for u in save.get("upgrades", []):
		if u is Dictionary and not _state(u.get("city", ""), u.get("building", "")).is_empty():
			upgrades.append({
				"city": u["city"],
				"building": u["building"],
				"start_time": float(u.get("start_time", t)),
				"finish_time": float(u.get("finish_time", t)),
			})

	var wanted: String = save.get("active_city", active_city)
	if is_city_unlocked(wanted):
		active_city = wanted
	# Upgrades that finished while the app was closed.
	_complete_due_upgrades(t)


func save_game() -> bool:
	var ok: bool = SaveStore.write(save_path, to_save())
	if ok:
		game_saved.emit()
	return ok


## Returns true if a save was found and loaded.
func load_game() -> bool:
	var raw: Dictionary = SaveStore.read(save_path)
	if raw.is_empty():
		return false
	var found_version := int(raw.get("version", 0))
	var save: Dictionary = SaveStore.migrate(raw, int(data.game.get("save_version", 1)))
	if save.is_empty():
		# Made by a newer build. Set it aside instead of overwriting it.
		DirAccess.rename_absolute(save_path, "%s.v%d" % [save_path, found_version])
		return false
	apply_save(save)
	game_loaded.emit()
	return true


## Wipes progress (for a settings button later, and for testing).
func reset_game() -> void:
	new_game()
	save_game()
	game_loaded.emit()
	tick()
