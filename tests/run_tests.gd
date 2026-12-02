extends SceneTree
## Headless tests for the game math. Run from the project folder:
##   godot --headless -s tests/run_tests.gd
## Checks read their expected numbers from the data files, so they keep
## passing when the balance changes.

const GameData = preload("res://scripts/game_data.gd")
const GameStateScript = preload("res://scripts/game_state.gd")
const SaveStore = preload("res://scripts/save_store.gd")

const SAVE := "user://test_save.json"
const C := "village"

var failures := 0
var checks := 0
var time := [1_000_000.0]   # the fake clock, in a list so lambdas can change it
var data: GameData
var made := []


func _init() -> void:
	data = GameData.new()
	check(data.load_all(), "data files load without errors: %s" % [data.errors])
	if failures == 0:
		for t in ["production", "collect", "upgrade", "builders", "gating", "unlock_plot",
				"offline_upgrade", "hires", "save_roundtrip", "clock_backward", "signals",
				"all_levels_within_limits", "bad_save", "groups", "collect_all", "build_menu", "honest_playthrough"]:
			_clean()
			call("test_" + t)
	_clean()
	for gs in made:
		gs.free()
	print("\n%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("  FAIL  " + label)


func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.001


func _clean() -> void:
	for suffix in ["", ".bak", ".tmp", ".v99"]:
		if FileAccess.file_exists(SAVE + suffix):
			DirAccess.remove_absolute(SAVE + suffix)


func fresh() -> Node:
	var gs = GameStateScript.new()
	gs.auto_start = false
	gs.data = data
	gs.clock = func(): return time[0]
	gs.save_path = SAVE
	gs.new_game()
	made.append(gs)
	return gs


func rich(gs: Node) -> void:
	for id in gs.resources:
		gs.resources[id] = 100_000_000


## Sets a level directly, to set a scene up quickly.
func force(gs: Node, id: String, target: int) -> void:
	gs.cities[C]["buildings"][id]["level"] = target


## Upgrades a building to `target`, skipping the wait.
func level_to(gs: Node, id: String, target: int) -> void:
	while gs.level(C, id) < target:
		assert(gs.start_upgrade(C, id), "could not upgrade %s: %s" % [id, gs.upgrade_block_reason(C, id)])
		time[0] += 13 * 3600
		gs.tick()


func test_production() -> void:
	print("production")
	var gs := fresh()
	var farm: Dictionary = data.building_types["farm"]
	check(near(gs.rate_per_hour(C, "farm"), farm["base_rate_per_hour"]), "level 1 rate is the base rate")
	check(near(gs.building_rate(C, "farm", 3), farm["base_rate_per_hour"] * pow(farm["rate_growth"], 2)), "rate grows per level")
	check(gs.building_storage(C, "farm", 2) > gs.building_storage(C, "farm", 1), "storage grows with level")
	check(gs.pending(C, "farm") == 0, "nothing waiting at the start")
	time[0] += 600
	check(gs.pending(C, "farm") == int(floor(farm["base_rate_per_hour"] / 6.0)), "ten minutes of output is waiting")
	time[0] += 30 * 24 * 3600
	check(gs.pending(C, "farm") == gs.storage_cap(C, "farm"), "a month away is capped by storage")
	check(gs.is_full(C, "farm"), "building reports full")
	check(gs.rate_per_hour(C, "quarry") == 0.0 and gs.pending(C, "quarry") == 0, "an unbuilt plot produces nothing")
	check(gs.pending(C, "center") == 0 and gs.collect(C, "center") == 0, "the city center produces nothing")


func test_collect() -> void:
	print("collect")
	var gs := fresh()
	var before: int = gs.resource_amount("food")
	time[0] += 90
	var exact: float = gs.pending_exact(C, "farm")
	var got: int = gs.collect(C, "farm")
	check(got == int(floor(exact)) and got > 0, "collect returns the whole units waiting")
	check(gs.resource_amount("food") == before + got, "collected amount is added")
	check(near(gs.pending_exact(C, "farm"), exact - got), "the fraction left over is kept")
	check(gs.collect(C, "farm") == 0, "collecting again gives nothing")
	check(gs.resource_amount("food") == before + got, "and adds nothing")


func test_upgrade() -> void:
	print("upgrade")
	var gs := fresh()
	rich(gs)
	var up: Dictionary = data.building_types["farm"]["upgrade"]
	var cost: Dictionary = gs.upgrade_cost(C, "farm")
	check(cost["target"] == 2, "next level is 2")
	check(cost["coins"] == int(round(up["base_coins"] * up["cost_growth"])), "coin cost uses the growth value from data")
	check(cost["material"] == up["material"], "costs one material")
	var coins: int = gs.resource_amount("coins")
	var mat: int = gs.resource_amount(cost["material"])
	time[0] += 120
	var earned: float = gs.pending_exact(C, "farm")
	check(gs.start_upgrade(C, "farm"), "upgrade starts")
	check(gs.resource_amount("coins") == coins - cost["coins"], "coins are spent")
	check(gs.resource_amount(cost["material"]) == mat - cost["material_amount"], "material is spent")
	check(gs.is_upgrading(C, "farm") and gs.level(C, "farm") == 1, "level does not change until the timer ends")
	check(not gs.start_upgrade(C, "farm"), "cannot upgrade the same building twice at once")
	time[0] += cost["seconds"] - 1
	gs.tick()
	check(gs.level(C, "farm") == 1, "not finished one second early")
	earned = gs.pending_exact(C, "farm")
	time[0] += 1
	gs.tick()
	check(gs.level(C, "farm") == 2 and not gs.is_upgrading(C, "farm"), "finished on time")
	check(near(gs.pending_exact(C, "farm"), earned + gs.building_rate(C, "farm", 1) / 3600.0), "output earned before the level-up is kept, not recalculated")

	var center: Dictionary = gs.upgrade_cost(C, "center")
	var override: Dictionary = data.building_types["city_center"]["upgrade"].get("overrides", {}).get("2", {})
	if override.has("material"):
		check(center["material"] == override["material"], "hand-tuned exception overrides the material")

	var poor := fresh()
	for id in poor.resources:
		poor.resources[id] = 0
	check(poor.upgrade_block_reason(C, "farm") == "coins", "blocked without coins")
	poor.resources["coins"] = 1_000_000
	check(poor.upgrade_block_reason(C, "farm") == "material", "blocked without the material")
	check(not poor.start_upgrade(C, "farm") and poor.resource_amount("coins") == 1_000_000, "a blocked upgrade spends nothing")


func test_builders() -> void:
	print("builders")
	var gs := fresh()
	rich(gs)
	check(gs.builders_total == int(data.game["starting_builders"]), "starts with the builder count from data")
	force(gs, "center", 3)
	check(gs.start_upgrade(C, "farm") and gs.start_upgrade(C, "market_1"), "two upgrades at once")
	check(gs.builders_free() == 0, "no builder left")
	check(gs.upgrade_block_reason(C, "quarry") == "no_builder", "third upgrade is refused")
	time[0] += 13 * 3600
	gs.tick()
	check(gs.builders_free() == gs.builders_total, "builders come back")
	check(gs.start_upgrade(C, "quarry"), "and can be used again")


func test_gating() -> void:
	print("gating")
	var gs := fresh()
	rich(gs)
	force(gs, "center", 2)
	var reqs: Array = gs.center_requirements(C)
	check(reqs.size() == data.gating[C]["3"].size(), "requirements for level 3 come from the gating file")
	check(gs.upgrade_block_reason(C, "center") == "requirements", "center is blocked until they are met")
	for req in reqs:
		for id in gs.building_ids(C):
			if gs.type_id(C, id) == req["type"]:
				level_to(gs, id, req["need"])
				break
	check(gs.upgrade_block_reason(C, "center") == "", "center unblocks once they are met")


func test_unlock_plot() -> void:
	print("locked plot")
	var gs := fresh()
	rich(gs)
	var need := int(data.unlocks["building_unlock_center_level"]["quarry"])
	check(gs.lock_info(C, "quarry").get("center_level") == need, "quarry plot is locked until the center level in data")
	check(gs.upgrade_block_reason(C, "quarry") == "locked", "a locked plot cannot be built")
	force(gs, "center", need - 1)
	check(not gs.is_unlocked(C, "quarry"), "still locked one level short")
	force(gs, "center", need)
	check(gs.is_unlocked(C, "quarry") and gs.level(C, "quarry") == 0, "the center level opens the plot")
	level_to(gs, "quarry", 1)
	time[0] += 600
	check(gs.pending(C, "quarry") > 0, "once built it produces")


func test_offline_upgrade() -> void:
	print("upgrade finishing while away")
	var gs := fresh()
	rich(gs)
	level_to(gs, "farm", 4)
	gs.collect(C, "farm")
	var cost: Dictionary = gs.upgrade_cost(C, "farm")
	gs.start_upgrade(C, "farm")
	gs.save_game()
	# Away for the timer plus one more minute; storage does not fill in that time.
	time[0] += cost["seconds"] + 60
	var back := fresh()
	check(back.load_game(), "save loads")
	check(back.level(C, "farm") == 5, "the upgrade finished while away")
	var expected: float = (cost["seconds"] * back.building_rate(C, "farm", 4) + 60 * back.building_rate(C, "farm", 5)) / 3600.0
	expected = minf(expected, back.storage_cap(C, "farm"))
	check(near(back.pending_exact(C, "farm"), expected), "old rate before the finish time, new rate after it")


func test_hires() -> void:
	print("hires")
	var gs := fresh()
	rich(gs)
	var unlock: Array = data.hires["slot_unlock_levels"]
	if int(unlock[0]) > 1:
		check(gs.hire_block_reason(C, "farm") == "slot_locked", "no hire slot at level 1")
	level_to(gs, "farm", int(unlock[0]))
	check(gs.hire_slots_unlocked(C, "farm") == 1, "first slot opens at the level from data")
	var coins: int = gs.resource_amount("coins")
	var rate: float = gs.rate_per_hour(C, "farm")
	check(gs.hire(C, "farm"), "hire succeeds")
	check(gs.resource_amount("coins") == coins - int(data.hires["slot_costs"][0].get("coins", 0)), "hire cost is paid")
	check(near(gs.rate_per_hour(C, "farm"), rate * (1.0 + data.hires["output_bonus_per_hire"])), "each hire adds output")
	if unlock.size() > 1 and int(unlock[1]) > int(unlock[0]):
		check(not gs.hire(C, "farm"), "second slot is still locked")
	level_to(gs, "farm", int(data.game["max_level"]))
	while gs.hire(C, "farm"):
		pass
	check(gs.hires(C, "farm") == unlock.size(), "all slots can be filled at max level")
	check(gs.hire_block_reason(C, "farm") == "all_hired", "and no more after that")
	check(gs.villager_cap(C) > int(data.game["villagers"]["base_cap"]), "hires raise the villager cap")


func test_save_roundtrip() -> void:
	print("save and load")
	var gs := fresh()
	rich(gs)
	level_to(gs, "farm", 3)
	gs.hire(C, "farm")
	gs.resources["wood"] = 4321
	gs.start_upgrade(C, "market_1")
	time[0] += 5
	check(gs.save_game(), "save is written")
	var raw: Dictionary = SaveStore.read(SAVE)
	check(int(raw.get("version", 0)) == int(data.game["save_version"]), "save has a version number")
	for key in ["resources", "builders", "cities", "upgrades", "strength", "purchases", "last_seen_time"]:
		check(raw.has(key), "save has \"%s\"" % key)
	var b := fresh()
	check(b.load_game(), "save loads")
	check(b.resource_amount("wood") == 4321, "resources restored")
	check(b.level(C, "farm") == 3 and b.hires(C, "farm") == 1, "level and hires restored")
	check(b.is_upgrading(C, "market_1") and b.builders_free() == b.builders_total - 1, "upgrade queue restored")
	check(near(b.pending_exact(C, "farm"), gs.pending_exact(C, "farm")), "waiting output restored")
	gs.save_game()
	check(FileAccess.file_exists(SAVE + ".bak"), "previous save is kept as a backup")


func test_clock_backward() -> void:
	print("clock going backward")
	var gs := fresh()
	rich(gs)
	gs.collect(C, "farm")
	time[0] += 60
	var waiting: float = gs.pending_exact(C, "farm")
	var t_before: float = gs.now()
	gs.start_upgrade(C, "farm")
	var left: float = gs.upgrade_seconds_left(C, "farm")
	time[0] -= 5 * 3600
	gs.tick()
	check(gs.now() == t_before, "time does not go backward")
	check(near(gs.pending_exact(C, "farm"), waiting), "waiting output does not shrink")
	check(near(gs.upgrade_seconds_left(C, "farm"), left), "upgrade timer does not grow")
	time[0] += 3600
	check(gs.now() == t_before, "time stands still until the clock catches up")
	# Clock set back while the app was closed.
	time[0] = t_before + 100
	gs.save_game()
	time[0] = t_before - 9999
	var b := fresh()
	b._last_time = 0.0
	b.load_game()
	check(b.now() == t_before + 100, "a save remembers the latest time seen")
	# Clock set forward gives the earnings, but they are capped by storage.
	time[0] = t_before + 365 * 24 * 3600
	check(b.pending(C, "farm") == b.storage_cap(C, "farm"), "a clock set far forward only fills storage")


func test_signals() -> void:
	print("signals")
	var gs := fresh()
	var pend := []
	var res := []
	gs.pending_changed.connect(func(_c, id, amount, _full): pend.append([id, amount]))
	gs.resource_changed.connect(func(id, amount): res.append([id, amount]))
	gs.tick()
	var first := pend.size()
	check(first == gs.site_ids(C).size(), "first tick reports each site once")
	gs.tick()
	check(pend.size() == first, "a tick with no visible change sends nothing")
	time[0] += 3600.0 / gs.rate_per_hour(C, "farm") + 0.01
	gs.tick()
	check(pend.size() > first, "a tick sends an update when a whole unit is added")
	check(res.is_empty(), "resources do not signal until something is collected or spent")
	gs.collect(C, "farm")
	check(res.size() == 1 and res[0][0] == "food", "collect signals the one resource that changed")


func test_all_levels_within_limits() -> void:
	print("every building, every level")
	var gs := fresh()
	rich(gs)
	var max_seconds := int(data.game["max_upgrade_seconds"])
	check(max_seconds <= 12 * 3600, "the timer limit in data is 12 hours or less")
	var longest := 0
	var guard := 0
	while gs.center_level(C) < gs.max_level() and guard < 200:
		guard += 1
		var progressed := false
		for id in gs.building_ids(C):
			if gs.upgrade_block_reason(C, id) == "":
				var cost: Dictionary = gs.upgrade_cost(C, id)
				longest = maxi(longest, cost["seconds"])
				check(cost["seconds"] <= max_seconds and cost["seconds"] > 0, "%s level %d timer within the limit" % [id, cost["target"]])
				check(cost["coins"] > 0 and cost["material_amount"] > 0, "%s level %d costs coins plus a material" % [id, cost["target"]])
				gs.start_upgrade(C, id)
				progressed = true
		time[0] += 13 * 3600
		gs.tick()
		if not progressed:
			break
	check(gs.center_level(C) == gs.max_level(), "the village can be played through to city center level %d (stuck at %d)" % [gs.max_level(), gs.center_level(C)])
	print("    longest upgrade timer in the village: %.1f hours" % (longest / 3600.0))


func test_bad_save() -> void:
	print("damaged and too-new saves")
	var gs := fresh()
	gs.resources["wood"] = 777
	gs.save_game()
	gs.save_game()   # now there is a backup too
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	var b := fresh()
	check(b.load_game() and b.resource_amount("wood") == 777, "a damaged save falls back to the backup")
	_clean()
	f = FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 99, "resources": {"wood": 5}}))
	f.close()
	var c := fresh()
	check(not c.load_game(), "a save from a newer build is not loaded")
	check(FileAccess.file_exists(SAVE + ".v99"), "and is set aside, not overwritten")


func test_groups() -> void:
	print("groups")
	var gs := fresh()
	rich(gs)
	var open_at := int(data.unlocks["group_next_member_level"])
	check(gs.site_of(C, "market_2") == "markets", "stalls belong to the market group")
	check(gs.level(C, "market_1") == 1 and gs.level(C, "market_2") == 0, "the group starts with one stall")
	var lock: Dictionary = gs.lock_info(C, "market_2")
	check(lock.get("previous") == "market_1" and lock.get("level") == open_at, "the next stall waits for the previous one")
	level_to(gs, "market_1", open_at - 1)
	check(not gs.is_unlocked(C, "market_2"), "still closed one level short")
	level_to(gs, "market_1", open_at)
	check(gs.is_unlocked(C, "market_2") and not gs.is_unlocked(C, "market_3"), "stalls open one at a time")
	gs.collect(C, "markets")
	time[0] += 120
	var earned: float = gs.pending_exact(C, "markets")
	level_to(gs, "market_2", 1)
	check(near(gs.rate_per_hour(C, "markets"), gs.building_rate(C, "market_1") + gs.building_rate(C, "market_2")), "group output is the sum of its buildings")
	check(gs.storage_cap(C, "markets") == gs.building_storage(C, "market_1") + gs.building_storage(C, "market_2"), "group storage is one shared pool")
	check(gs.level(C, "market_1") == open_at and gs.level(C, "market_2") == 1, "each building keeps its own level")
	check(gs.pending_exact(C, "markets") >= earned, "building a new stall keeps what the group had earned")
	time[0] += 30 * 24 * 3600
	var coins: int = gs.resource_amount("coins")
	var got: int = gs.collect(C, "markets")
	check(got == gs.storage_cap(C, "markets") and gs.resource_amount("coins") == coins + got, "one tap collects the whole group")
	check(gs.hire(C, "market_1") and gs.hires(C, "market_2") == 0, "hires belong to one building")
	gs.save_game()
	var b := fresh()
	b.load_game()
	check(b.level(C, "market_2") == 1 and b.hires(C, "market_1") == 1, "group members are saved")


func test_collect_all() -> void:
	print("collect all")
	var gs := fresh()
	var need := int(data.unlocks["collect_all_center_level"])
	time[0] += 3600
	check(not gs.can_collect_all(C) and gs.collect_all(C).is_empty(), "collect all is locked at the start")
	force(gs, "center", need)
	check(gs.can_collect_all(C), "it unlocks at the center level in data")
	var got: Dictionary = gs.collect_all(C)
	check(got.get("food", 0) > 0 and got.get("coins", 0) > 0, "it collects every site")
	check(gs.pending(C, "farm") == 0 and gs.pending(C, "markets") == 0, "nothing is left waiting")


## Plays the village from a real new game with no cheating: check in every
## five minutes, collect, and upgrade whatever is affordable. Proves the
## starting pile and the costs never leave the player stuck.
func test_honest_playthrough() -> void:
	print("honest playthrough")
	var gs := fresh()
	var start: float = time[0]
	var limit := 60 * 24 * 3600.0
	while gs.center_level(C) < gs.max_level() and time[0] - start < limit:
		time[0] += 300
		gs.tick()
		for site_id in gs.site_ids(C):
			gs.collect(C, site_id)
		gs.start_upgrade(C, "center")
		# Lowest level first, so nothing the center needs is left behind.
		var ids: Array = gs.building_ids(C).duplicate()
		ids.sort_custom(func(a, b): return gs.level(C, a) < gs.level(C, b))
		for id in ids:
			gs.start_upgrade(C, id)
	check(gs.center_level(C) == gs.max_level(), "a new game can reach city center level %d without getting stuck (reached %d)" % [gs.max_level(), gs.center_level(C)])
	print("    checking in every 5 minutes around the clock, the village takes %.1f days" % ((time[0] - start) / 86400.0))


func test_build_menu() -> void:
	print("build menu")
	var gs := fresh()
	rich(gs)
	var by_id := func(menu: Array) -> Dictionary:
		var d := {}
		for item in menu:
			d[item["building"]] = item
		return d
	var menu: Dictionary = by_id.call(gs.build_menu(C))
	check(not menu.has("farm") and not menu.has("market_1") and not menu.has("center"), "bought buildings are not on the menu")
	check(menu.has("lumber") and menu["lumber"]["lock"].has("center_level"), "a building the center has not opened is listed as locked")
	check(menu.has("market_2") and not menu.has("market_3"), "a group offers only its next building")
	check(gs.build_menu_open_count(C) == 0, "nothing can be bought at the very start")
	force(gs, "center", int(data.unlocks["building_unlock_center_level"]["lumber_camp"]))
	menu = by_id.call(gs.build_menu(C))
	check(menu["lumber"]["lock"].is_empty() and menu["lumber"]["reason"] == "", "it can be bought once the center opens it")
	check(menu["lumber"]["cost"]["target"] == 1 and menu["lumber"]["cost"]["coins"] > 0, "the menu carries the price")
	check(gs.build_menu_open_count(C) == 1, "the count of buyable buildings follows")
	gs.start_upgrade(C, "lumber")
	check(not by_id.call(gs.build_menu(C)).has("lumber"), "a building under construction leaves the menu")
	level_to(gs, "market_1", int(data.unlocks["group_next_member_level"]))
	level_to(gs, "market_2", 1)
	menu = by_id.call(gs.build_menu(C))
	check(menu.has("market_3") and not menu.has("market_2"), "after buying one, the group offers the next")
