extends Node
## All game state and all game math. Screens only read from here and call
## the action functions (collect, start_upgrade, hire); they never do math.
##
## A "site" is what the player taps to collect: a single building, or a group
## (such as the market stalls) that shares one tap, one storage pool and one
## "last collected" time. Every building has a level and hires of its own.
## A single building's site has the same id as the building.
##
## Nothing is simulated per frame. A building's waiting output is worked out
## from its "last collected" time whenever someone asks, which is also how
## offline earnings work. One timer ticks once a second to finish upgrades
## and to tell the screen when a number it shows has changed.

signal resource_changed(resource_id: String, amount: int)
signal builders_changed(free: int, total: int)
## Level, hires, lock state or upgrade state of a building changed.
signal building_changed(city_id: String, building_id: String)
## The whole-number amount waiting at a site, or its "full" flag, changed.
signal pending_changed(city_id: String, site_id: String, amount: int, full: bool)
signal upgrade_started(city_id: String, building_id: String, finish_time: float)
signal upgrade_finished(city_id: String, building_id: String, new_level: int)
signal city_unlocked(city_id: String)
signal strength_changed(amount: int)
signal defense_changed(amount: int)
signal active_city_changed(city_id: String)
## Once a second, for countdown labels that are on screen.
signal ticked(now: float)
signal game_loaded
signal game_saved

const GameData = preload("res://scripts/game_data.gd")
const SaveStore = preload("res://scripts/save_store.gd")
const IsoGrid = preload("res://scripts/iso_grid.gd")

## Tests set these before calling start() or new_game().
var data: GameData = null
var clock: Callable = Callable()
var save_path := "user://save.json"
var auto_start := true

var resources: Dictionary = {}    # resource id -> whole amount
var builders_total := 0
# city id -> { unlocked, buildings: { id -> { level, hires } }, sites: { id -> { last_collected } } }
var cities: Dictionary = {}
var upgrades: Array = []          # [{ city, building, start_time, finish_time }]
var strength := 0                 # reserved for the Colosseum
var defense := 0                  # reserved for invaders
var purchases: Dictionary = {}    # reserved for the shop
var active_city := ""

var _last_time := 0.0             # the latest time ever seen; time never goes below this
var _pending_cache: Dictionary = {}
var _index: Dictionary = {}       # city id -> { buildings: { id -> info }, sites: { id -> [building ids] } }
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
	IsoGrid.configure(data.game)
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


# ---------------------------------------------------------------- layout index

## Flattens the city layout files once so lookups are cheap.
func _build_index() -> void:
	_index.clear()
	for city_id in data.city_order:
		var buildings := {}
		var sites := {}
		var order := []
		for entry in data.cities[city_id].get("buildings", []):
			var is_group: bool = entry.has("members")
			var units: Array = entry["members"] if is_group else [entry]
			sites[entry["id"]] = []
			for i in units.size():
				var unit: Dictionary = units[i]
				buildings[unit["id"]] = {
					"id": unit["id"],
					"type": entry["type"],
					"site": entry["id"],
					"index": i,
					"in_group": is_group,
					# Top tile of the footprint on the city grid, and the footprint's size in tiles.
					"cell": unit.get("cell", [0, 0]),
					"footprint": data.building_types.get(entry["type"], {}).get("footprint", [1, 1]),
					# A district building (roads) covers the whole city and has no spot of its own.
					"district": bool(data.building_types.get(entry["type"], {}).get("district", false)),
					"start_level": int(unit.get("start_level", 0)),
				}
				sites[entry["id"]].append(unit["id"])
				order.append(unit["id"])
		# Buildings that boost the whole city's output (roads), found once.
		var boosters := order.filter(func(id): return data.building_types.get(buildings[id]["type"], {}).has("output_bonus_per_level"))
		_index[city_id] = {"buildings": buildings, "sites": sites, "order": order, "boosters": boosters}


func building_ids(city_id: String) -> Array:
	return _index[city_id]["order"]


func site_ids(city_id: String) -> Array:
	return _index[city_id]["sites"].keys()


func site_members(city_id: String, site_id: String) -> Array:
	return _index[city_id]["sites"].get(site_id, [])


func site_of(city_id: String, building_id: String) -> String:
	return building_info(city_id, building_id).get("site", "")


## { id, type, site, index, in_group, grid, start_level } from the layout file.
func building_info(city_id: String, building_id: String) -> Dictionary:
	return _index.get(city_id, {}).get("buildings", {}).get(building_id, {})


func type_id(city_id: String, building_id: String) -> String:
	return building_info(city_id, building_id).get("type", "")


func type_def(city_id: String, building_id: String) -> Dictionary:
	return data.building_types.get(type_id(city_id, building_id), {})


func building_name(city_id: String, building_id: String) -> String:
	var info := building_info(city_id, building_id)
	var type_name: String = type_def(city_id, building_id).get("name", building_id)
	return "%s %d" % [type_name, info["index"] + 1] if info.get("in_group", false) else type_name


func level(city_id: String, building_id: String) -> int:
	return int(_state(city_id, building_id).get("level", 0))


func hires(city_id: String, building_id: String) -> int:
	return int(_state(city_id, building_id).get("hires", 0))


func max_level() -> int:
	return int(data.game.get("max_level", 10))


func center_id(city_id: String) -> String:
	for id in building_ids(city_id):
		if is_center(city_id, id):
			return id
	return ""


func center_level(city_id: String) -> int:
	return level(city_id, center_id(city_id))


func is_center(city_id: String, building_id: String) -> bool:
	return type_def(city_id, building_id).get("is_city_center", false)


func is_district(city_id: String, building_id: String) -> bool:
	return building_info(city_id, building_id).get("district", false)


## A city's economy scale from its layout file: "cost", "output" or "time".
## Later cities cost more and produce more.
func economy(city_id: String, key: String) -> float:
	return float(data.cities.get(city_id, {}).get("economy", {}).get(key, 1.0))


## Everything that multiplies output in a city: its economy scale and its roads.
func output_multiplier(city_id: String) -> float:
	var bonus := 0.0
	for id in _index[city_id]["boosters"]:
		bonus += float(type_def(city_id, id).get("output_bonus_per_level", 0.0)) * level(city_id, id)
	return economy(city_id, "output") * (1.0 + bonus)


func is_city_unlocked(city_id: String) -> bool:
	return cities.get(city_id, {}).get("unlocked", false)


## Why a plot cannot be built yet. {} when it is open. Otherwise one of
##   { center_level: N }                 the city center must reach level N
##   { previous: building id, level: N } the previous building in the group must reach level N
func lock_info(city_id: String, building_id: String) -> Dictionary:
	var info := building_info(city_id, building_id)
	if info.is_empty():
		return {"center_level": 0}
	var need := int(data.unlocks.get("building_unlock_center_level", {}).get(info["type"], 0))
	if center_level(city_id) < need:
		return {"center_level": need}
	if info["index"] > 0:
		var previous: String = site_members(city_id, info["site"])[info["index"] - 1]
		var need_level := int(data.unlocks.get("group_next_member_level", 1))
		if level(city_id, previous) < need_level:
			return {"previous": previous, "level": need_level}
	return {}


func is_unlocked(city_id: String, building_id: String) -> bool:
	return lock_info(city_id, building_id).is_empty()


func resource_amount(resource_id: String) -> int:
	return int(resources.get(resource_id, 0))


func builders_free() -> int:
	return builders_total - upgrades.size()


func _state(city_id: String, building_id: String) -> Dictionary:
	return cities.get(city_id, {}).get("buildings", {}).get(building_id, {})


func _site_state(city_id: String, site_id: String) -> Dictionary:
	return cities.get(city_id, {}).get("sites", {}).get(site_id, {})


# ---------------------------------------------------------------- production

## The resource a site produces ("" for none, such as the city center).
func produced_resource(city_id: String, site_id: String) -> String:
	var members := site_members(city_id, site_id)
	if members.is_empty():
		return ""
	var produces: Variant = type_def(city_id, members[0]).get("produces")
	return produces if produces != null else ""


## One building's output per hour. Pass a level or hire count to preview; -1 means current.
func building_rate(city_id: String, building_id: String, at_level: int = -1, with_hires: int = -1) -> float:
	var t := type_def(city_id, building_id)
	var lv := at_level if at_level >= 0 else level(city_id, building_id)
	if lv <= 0 or t.get("produces") == null:
		return 0.0
	var h := with_hires if with_hires >= 0 else hires(city_id, building_id)
	var base := float(t.get("base_rate_per_hour", 0)) * pow(float(t.get("rate_growth", 1)), lv - 1)
	return base * (1.0 + h * float(data.hires.get("output_bonus_per_hire", 0))) * output_multiplier(city_id)


## One building's share of storage.
func building_storage(city_id: String, building_id: String, at_level: int = -1) -> int:
	var t := type_def(city_id, building_id)
	var lv := at_level if at_level >= 0 else level(city_id, building_id)
	if lv <= 0 or t.get("produces") == null:
		return 0
	return int(round(float(t.get("base_storage", 0)) * pow(float(t.get("storage_growth", 1)), lv - 1) * economy(city_id, "output")))


## A site's output per hour: the sum of its buildings.
func rate_per_hour(city_id: String, site_id: String) -> float:
	var total := 0.0
	for id in site_members(city_id, site_id):
		total += building_rate(city_id, id)
	return total


## A site's storage pool: the sum of its buildings.
func storage_cap(city_id: String, site_id: String) -> int:
	var total := 0
	for id in site_members(city_id, site_id):
		total += building_storage(city_id, id)
	return total


## Exact amount waiting at time `at` (default: now), capped by storage.
func pending_exact(city_id: String, site_id: String, at: float = -1.0) -> float:
	var st := _site_state(city_id, site_id)
	if st.is_empty():
		return 0.0
	var t := at if at >= 0.0 else now()
	var elapsed := maxf(0.0, t - float(st["last_collected"]))
	var amount := elapsed * rate_per_hour(city_id, site_id) / 3600.0
	return minf(amount, float(storage_cap(city_id, site_id)))


## Whole units waiting, which is what the player sees and collects.
func pending(city_id: String, site_id: String) -> int:
	return int(floor(pending_exact(city_id, site_id) + 0.000001))


func is_full(city_id: String, site_id: String) -> bool:
	var cap := storage_cap(city_id, site_id)
	return cap > 0 and pending(city_id, site_id) >= cap


## Seconds until storage is full (0 when already full or not producing).
func seconds_until_full(city_id: String, site_id: String) -> float:
	var rate := rate_per_hour(city_id, site_id)
	if rate <= 0.0:
		return 0.0
	var missing := float(storage_cap(city_id, site_id)) - pending_exact(city_id, site_id)
	return maxf(0.0, missing / rate * 3600.0)


## What a site uses up when collected: { resource, amount } per unit made,
## or {} for none. Only the forge has one (iron into tools).
func consumed_input(city_id: String, site_id: String) -> Dictionary:
	var members := site_members(city_id, site_id)
	if members.is_empty():
		return {}
	var consumes: Variant = type_def(city_id, members[0]).get("consumes")
	return consumes if consumes is Dictionary else {}


## Whole units a tap would give right now. Same as pending() except for a
## site with an input, which can only convert what the player has in stock.
func collectable(city_id: String, site_id: String) -> int:
	var amount := pending(city_id, site_id)
	var input := consumed_input(city_id, site_id)
	if not input.is_empty() and amount > 0:
		var per_unit := maxi(1, int(input.get("amount", 1)))
		amount = mini(amount, resource_amount(input["resource"]) / per_unit)
	return amount


## Moves the waiting whole units into the player's resources. Returns the
## amount. A site with an input spends that input; what it could not
## convert stays waiting.
func collect(city_id: String, site_id: String) -> int:
	var amount := collectable(city_id, site_id)
	if amount <= 0:
		return 0
	var t := now()
	var leftover := maxf(0.0, pending_exact(city_id, site_id, t) - amount)
	_set_waiting(city_id, site_id, t, leftover)
	var input := consumed_input(city_id, site_id)
	if not input.is_empty():
		_add_resource(input["resource"], -amount * maxi(1, int(input.get("amount", 1))))
	_add_resource(produced_resource(city_id, site_id), amount)
	_refresh_pending_one(city_id, site_id)
	return amount


func can_collect_all(city_id: String) -> bool:
	return center_level(city_id) >= int(data.unlocks.get("collect_all_center_level", 0))


## Collects every site in the city. Returns { resource id: amount }.
func collect_all(city_id: String) -> Dictionary:
	var got := {}
	if not can_collect_all(city_id):
		return got
	for site_id in site_ids(city_id):
		var amount := collect(city_id, site_id)
		if amount > 0:
			var res := produced_resource(city_id, site_id)
			got[res] = int(got.get(res, 0)) + amount
	return got


## Rewrites "last collected" so that exactly `amount` is waiting at time `at`
## under the site's current rate. Used when the rate changes, so that what
## was already earned is kept and nothing is earned retroactively.
func _set_waiting(city_id: String, site_id: String, at: float, amount: float) -> void:
	var st := _site_state(city_id, site_id)
	if st.is_empty():
		return
	var rate := rate_per_hour(city_id, site_id)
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
	var scale := economy(city_id, "cost")
	cost["coins"] = int(round(float(cost["coins"]) * scale))
	cost["material_amount"] = int(round(float(cost["material_amount"]) * scale))
	# Timers never exceed the limit in game.json (12 hours), whatever the data says.
	var seconds := float(cost["seconds"]) * economy(city_id, "time")
	cost["seconds"] = int(round(minf(seconds, float(data.game.get("max_upgrade_seconds", 43200)))))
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
## Returns [{ type, name, need, have, met }]. For a group, the highest building counts.
func center_requirements(city_id: String) -> Array:
	var target := center_level(city_id) + 1
	# A city without rules of its own uses the "default" set.
	var rules: Dictionary = data.gating.get(city_id, data.gating.get("default", {})).get(str(target), {})
	var out := []
	for req_type in rules:
		var have := 0
		for id in building_ids(city_id):
			if type_id(city_id, id) == req_type:
				have = maxi(have, level(city_id, id))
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
	var site_id := site_of(city_id, building_id)
	var earned := _snapshot_waiting(city_id, at)
	st["level"] = mini(level(city_id, building_id) + 1, max_level())
	_restore_waiting(city_id, at, earned)
	_update_strength()
	upgrade_finished.emit(city_id, building_id, st["level"])
	if is_center(city_id, building_id) or is_district(city_id, building_id):
		# A new center level can open buildings, and roads change every
		# building's output, so refresh the whole city.
		for id in building_ids(city_id):
			building_changed.emit(city_id, id)
		if is_center(city_id, building_id) and st["level"] >= max_level():
			_unlock_next_city(city_id)
	else:
		# A group member's level can open the next building in its group.
		for id in site_members(city_id, site_id):
			building_changed.emit(city_id, id)
	_refresh_pending(city_id)


## What every site in a city has earned at time `at`, taken before a change
## to levels or hires so that _restore_waiting() can keep it afterwards.
func _snapshot_waiting(city_id: String, at: float) -> Dictionary:
	var earned := {}
	for site_id in site_ids(city_id):
		earned[site_id] = pending_exact(city_id, site_id, at)
	return earned


func _restore_waiting(city_id: String, at: float, earned: Dictionary) -> void:
	for site_id in earned:
		_set_waiting(city_id, site_id, at, earned[site_id])


## Strength comes from barracks and defense from watchtowers, in every
## city. Both are only numbers for now: the Colosseum will use strength and
## invaders will test defense in later updates.
func _update_strength() -> void:
	var new_strength := _sum_stat("strength")
	if new_strength != strength:
		strength = new_strength
		strength_changed.emit(strength)
	var new_defense := _sum_stat("defense")
	if new_defense != defense:
		defense = new_defense
		defense_changed.emit(defense)


func _sum_stat(stat: String) -> int:
	var total := 0.0
	for city_id in data.city_order:
		for id in building_ids(city_id):
			var t := type_def(city_id, id)
			var lv := level(city_id, id)
			if lv > 0 and t.has(stat + "_base"):
				total += float(t[stat + "_base"]) * pow(float(t.get(stat + "_growth", 1)), lv - 1) * economy(city_id, "output")
	return int(round(total))


## One city's share of defense, for its building sheet.
func city_defense(city_id: String) -> int:
	var total := 0.0
	for id in building_ids(city_id):
		var t := type_def(city_id, id)
		var lv := level(city_id, id)
		if lv > 0 and t.has("defense_base"):
			total += float(t["defense_base"]) * pow(float(t.get("defense_growth", 1)), lv - 1) * economy(city_id, "output")
	return int(round(total))


func _unlock_next_city(city_id: String) -> void:
	var i := data.city_order.find(city_id)
	if i < 0 or i + 1 >= data.city_order.size():
		return
	var next_id: String = data.city_order[i + 1]
	if not is_city_unlocked(next_id):
		cities[next_id]["unlocked"] = true
		for site_id in site_ids(next_id):
			_site_state(next_id, site_id)["last_collected"] = now()
		city_unlocked.emit(next_id)


# ---------------------------------------------------------------- build menu

## What the build menu lists for a city: for each site, the next building
## that has not been bought yet. Buildings appear at fixed spots from the
## city layout file; the player buys them here and never sees empty plots.
## Returns [{ building, type, name, produces, lock, reason, cost }] where
## `lock` is lock_info() and `reason` is upgrade_block_reason().
func build_menu(city_id: String) -> Array:
	var out := []
	for site_id in site_ids(city_id):
		for id in site_members(city_id, site_id):
			if level(city_id, id) > 0 or is_upgrading(city_id, id):
				continue
			out.append(_menu_item(city_id, id, false))
			break
	# A district building has no spot to tap, so its upgrades are sold here too.
	for id in building_ids(city_id):
		if is_district(city_id, id) and level(city_id, id) > 0 and level(city_id, id) < max_level() \
				and not is_upgrading(city_id, id):
			out.append(_menu_item(city_id, id, true))
	return out


func _menu_item(city_id: String, id: String, is_upgrade: bool) -> Dictionary:
	return {
		"building": id,
		"type": type_id(city_id, id),
		"name": building_name(city_id, id),
		"produces": produced_resource(city_id, site_of(city_id, id)),
		"upgrade": is_upgrade,
		"level": level(city_id, id),
		"lock": lock_info(city_id, id),
		"reason": upgrade_block_reason(city_id, id),
		"cost": upgrade_cost(city_id, id),
	}


## How many buildings can be bought right now, resources permitting or not.
func build_menu_open_count(city_id: String) -> int:
	var count := 0
	for item in build_menu(city_id):
		if item["lock"].is_empty() and not item["upgrade"]:
			count += 1
	return count


# ---------------------------------------------------------------- hires

## Hire slots every building has, before housing adds more.
func base_hire_slots() -> int:
	return data.hires.get("slot_unlock_levels", []).size()


func housing_levels(city_id: String) -> int:
	var total := 0
	for id in building_ids(city_id):
		if type_def(city_id, id).has("villagers_per_level"):
			total += level(city_id, id)
	return total


## Extra hire slots that housing has opened for every building in the city.
func extra_hire_slots(city_id: String) -> int:
	var extra: Dictionary = data.hires.get("extra_slots", {})
	var per_slot := int(extra.get("housing_levels_per_slot", 0))
	if per_slot <= 0:
		return 0
	return mini(housing_levels(city_id) / per_slot, extra.get("costs", []).size())


## The most hires a building could ever have.
func max_hire_slots() -> int:
	return base_hire_slots() + data.hires.get("extra_slots", {}).get("costs", []).size()


## Slots a building can fill right now: those its level has opened, plus
## those housing has opened.
func hire_slots_unlocked(city_id: String, building_id: String) -> int:
	var lv := level(city_id, building_id)
	var count := 0
	for need in data.hires.get("slot_unlock_levels", []):
		if lv >= int(need):
			count += 1
	return count + extra_hire_slots(city_id)


## Level that opens the building's next own hire slot, or 0 if all are open.
func next_hire_slot_level(city_id: String, building_id: String) -> int:
	var lv := level(city_id, building_id)
	for need in data.hires.get("slot_unlock_levels", []):
		if lv < int(need):
			return int(need)
	return 0


## Cost of the next hire as { resource id: amount }, or {} if all are hired.
func hire_cost(city_id: String, building_id: String) -> Dictionary:
	var h := hires(city_id, building_id)
	var costs: Array = data.hires.get("slot_costs", []) + data.hires.get("extra_slots", {}).get("costs", [])
	if h >= costs.size():
		return {}
	var scaled := {}
	for res_id in costs[h]:
		scaled[res_id] = int(round(float(costs[h][res_id]) * economy(city_id, "cost")))
	return scaled


## "" when a hire is possible, otherwise: locked, no_output, all_hired, slot_locked, cost.
func hire_block_reason(city_id: String, building_id: String) -> String:
	if level(city_id, building_id) <= 0:
		return "locked"
	if type_def(city_id, building_id).get("produces") == null:
		return "no_output"
	var h := hires(city_id, building_id)
	if h >= max_hire_slots():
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
	var earned := _snapshot_waiting(city_id, t)
	var st := _state(city_id, building_id)
	st["hires"] = hires(city_id, building_id) + 1
	_restore_waiting(city_id, t, earned)
	building_changed.emit(city_id, building_id)
	return true


## How many decorative villagers this city shows. Hires and housing raise
## it, up to the on-screen limit. Villagers are not saved; the walkers are
## rebuilt from this number.
func villager_cap(city_id: String) -> int:
	var v: Dictionary = data.game.get("villagers", {})
	var total := float(v.get("base_cap", 0))
	for id in building_ids(city_id):
		total += hires(city_id, id) * float(v.get("cap_per_hire", 0))
		total += level(city_id, id) * float(type_def(city_id, id).get("villagers_per_level", 0))
	return mini(int(floor(total)), int(v.get("max_on_screen", 40)))


# ---------------------------------------------------------------- screen updates

func set_active_city(city_id: String) -> void:
	if not is_city_unlocked(city_id) or city_id == active_city:
		return
	active_city = city_id
	_pending_cache.clear()
	active_city_changed.emit(city_id)
	_refresh_pending(city_id)


## Once a second at most: tells the screen about sites of the city on screen
## whose visible number changed. Cities that are not on screen cost nothing.
func _refresh_pending(city_id: String) -> void:
	if not _index.has(city_id):
		return
	for site_id in site_ids(city_id):
		_refresh_pending_one(city_id, site_id)


func _refresh_pending_one(city_id: String, site_id: String) -> void:
	if city_id != active_city:
		return
	var cap := storage_cap(city_id, site_id)
	var full := cap > 0 and pending(city_id, site_id) >= cap
	var amount := collectable(city_id, site_id)
	var cached: Variant = _pending_cache.get(site_id)
	if cached == null or cached[0] != amount or cached[1] != full:
		_pending_cache[site_id] = [amount, full]
		pending_changed.emit(city_id, site_id, amount, full)


# ---------------------------------------------------------------- new game, save, load

func new_game() -> void:
	_build_index()
	var t := now()
	resources.clear()
	for res_id in data.resource_ids:
		resources[res_id] = int(data.game.get("starting_resources", {}).get(res_id, 0))
	builders_total = int(data.game.get("starting_builders", 2))
	upgrades.clear()
	strength = 0
	defense = 0
	purchases.clear()
	cities.clear()
	for city_id in data.city_order:
		var buildings := {}
		for id in building_ids(city_id):
			buildings[id] = {"level": building_info(city_id, id)["start_level"], "hires": 0}
		var sites := {}
		for site_id in site_ids(city_id):
			sites[site_id] = {"last_collected": t}
		cities[city_id] = {"unlocked": city_id == data.game.get("starting_city"), "buildings": buildings, "sites": sites}
	active_city = data.game.get("starting_city", "")
	_pending_cache.clear()


func to_save() -> Dictionary:
	return {
		"version": int(data.game.get("save_version", 1)),
		"last_seen_time": now(),
		"resources": resources.duplicate(),
		"builders": builders_total,
		"cities": cities.duplicate(true),
		"upgrades": upgrades.duplicate(true),
		"strength": strength,
		"defense": defense,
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
			st["hires"] = clampi(int(saved.get("hires", 0)), 0, max_hire_slots())
		for site_id in saved_city.get("sites", {}):
			var site := _site_state(city_id, site_id)
			if not site.is_empty():
				site["last_collected"] = minf(float(saved_city["sites"][site_id].get("last_collected", t)), t)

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
	_update_strength()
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
