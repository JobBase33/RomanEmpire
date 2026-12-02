extends SceneTree
## Headless tests for the game math. Run from the project folder:
##   godot --headless -s tests/run_tests.gd
## Checks read their expected numbers from the data files, so they keep
## passing when the balance changes.

const GameData = preload("res://scripts/game_data.gd")
const GameStateScript = preload("res://scripts/game_state.gd")
const SaveStore = preload("res://scripts/save_store.gd")
const IsoGrid = preload("res://scripts/iso_grid.gd")
const CityLayout = preload("res://scripts/city_layout.gd")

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
		var only := OS.get_environment("ONLY_TEST")
		for t in ["production", "collect", "upgrade", "builders", "gating", "unlock_plot",
				"offline_upgrade", "hires", "save_roundtrip", "clock_backward", "signals",
				"all_levels_within_limits", "bad_save", "groups", "collect_all", "build_menu", "forge", "roads", "housing", "barracks", "towers",
				"cities", "grid", "layouts", "honest_playthrough"]:
			if only != "" and only != t:
				continue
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
	check(reqs.size() == data.gating["default"]["3"].size(), "requirements for level 3 come from the gating file")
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
	check(gs.hires(C, "farm") == unlock.size(), "all of a building's own slots can be filled at max level")
	check(gs.hire_block_reason(C, "farm") == "slot_locked", "and no more without housing")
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
	for key in ["resources", "builders", "cities", "upgrades", "strength", "defense", "purchases", "last_seen_time"]:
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


## One visit by a sensible player: collect everything, then spend on
## whatever moves the newest city's center forward. No cheating.
func bot_visit(gs: Node) -> void:
	var open_cities: Array = data.city_order.filter(func(c): return gs.is_city_unlocked(c))
	for city in open_cities:
		for site_id in gs.site_ids(city):
			gs.collect(city, site_id)
	open_cities.reverse()
	for city in open_cities:
		var center: String = gs.center_id(city)
		gs.start_upgrade(city, center)
		# What the center is waiting for comes first.
		for req in gs.center_requirements(city):
			if req["met"]:
				continue
			var best := ""
			for id in gs.building_ids(city):
				if gs.type_id(city, id) == req["type"] and (best == "" or gs.level(city, id) > gs.level(city, best)):
					best = id
			gs.start_upgrade(city, best)
		if gs.center_level(city) >= gs.max_level():
			continue
		# Then everything else, lowest level first.
		var ids: Array = gs.building_ids(city).duplicate()
		ids.sort_custom(func(a, b): return gs.level(city, a) < gs.level(city, b))
		for id in ids:
			if gs.level(city, id) <= gs.center_level(city):
				gs.start_upgrade(city, id)
		for id in ids:
			gs.hire(city, id)


## Plays from a real new game the way a casual player might: eight short
## sessions a day, every two hours from morning to evening, nothing at night.
## Proves the game never leaves the player stuck, and prints how long each
## city takes so the balance can be tuned in the data files.
func test_honest_playthrough() -> void:
	print("honest playthrough")
	var gs := fresh()
	var start: float = time[0]
	var last_city: String = data.city_order[data.city_order.size() - 1]
	var unlocked_at := {}
	var day := 0
	while day < 40 and gs.center_level(last_city) < gs.max_level():
		for session in 8:
			for action in 10:   # a ten-minute session
				time[0] += 60
				gs.tick()
				bot_visit(gs)
			time[0] += 2 * 3600 - 600
		time[0] += 8 * 3600
		day += 1
		if OS.get_environment("SIM_DEBUG") != "":
			for city in data.city_order:
				if gs.is_city_unlocked(city) and gs.center_level(city) < gs.max_level():
					var waiting := []
					for req in gs.center_requirements(city):
						if not req["met"]:
							waiting.append("%s %d/%d" % [req["type"], req["have"], req["need"]])
					print("    day %d %s center %d (%s) waiting on %s | %s" % [day, city, gs.center_level(city),
							gs.upgrade_block_reason(city, gs.center_id(city)), waiting, gs.resources])
		for city in data.city_order:
			if gs.is_city_unlocked(city) and not unlocked_at.has(city):
				unlocked_at[city] = day
	for city in data.city_order:
		check(gs.is_city_unlocked(city), "a casual player reaches %s" % data.cities[city]["name"])
		if unlocked_at.has(city) and city != data.city_order[0]:
			print("    %s opens on day %d" % [data.cities[city]["name"], unlocked_at[city]])
	check(gs.center_level(last_city) == gs.max_level(), "and can finish %s (center reached level %d)" % [data.cities[last_city]["name"], gs.center_level(last_city)])
	print("    every city finished on day %d; strength %d; villagers in the last city: %d" % [day, gs.strength, gs.villager_cap(last_city)])
	if gs.center_level(last_city) < gs.max_level():
		for city in data.city_order:
			if gs.is_city_unlocked(city) and gs.center_level(city) < gs.max_level():
				print("    stuck in %s at center level %d: %s" % [city, gs.center_level(city), gs.upgrade_block_reason(city, gs.center_id(city))])
				for req in gs.center_requirements(city):
					if not req["met"]:
						print("      needs %s level %d (has %d)" % [req["name"], req["need"], req["have"]])
				for id in gs.building_ids(city):
					print("      %s lv %d: %s" % [id, gs.level(city, id), gs.upgrade_block_reason(city, id)])
				print("      resources: %s" % [gs.resources])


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


func test_forge() -> void:
	print("forge")
	var gs := fresh()
	force(gs, "center", 5)
	force(gs, "forge_1", 1)
	var per_unit := int(data.building_types["forge"]["consumes"]["amount"])
	time[0] += 30 * 24 * 3600
	var ready: int = gs.pending(C, "forges")
	check(ready == gs.storage_cap(C, "forges") and ready > 4, "the forge builds up work like any other site")
	gs.resources["iron"] = 0
	check(gs.collectable(C, "forges") == 0 and gs.collect(C, "forges") == 0, "with no iron a tap makes nothing")
	check(gs.pending(C, "forges") == ready, "and the work is not lost")
	gs.resources["iron"] = 3 * per_unit
	check(gs.collect(C, "forges") == 3, "a tap converts only the iron in stock")
	check(gs.resource_amount("iron") == 0 and gs.resource_amount("tools") == 3, "iron goes down, tools go up")
	check(gs.pending(C, "forges") == ready - 3, "the rest keeps waiting")
	gs.resources["iron"] = 1_000_000
	check(gs.collect(C, "forges") == ready - 3, "with plenty of iron a tap converts everything waiting")
	check(gs.resource_amount("iron") == 1_000_000 - (ready - 3) * per_unit, "and uses the iron amount from data")


func test_roads() -> void:
	print("roads")
	var gs := fresh()
	rich(gs)
	var bonus := float(data.building_types["roads"]["output_bonus_per_level"])
	check(gs.is_district(C, "roads") and gs.lock_info(C, "roads").has("center_level"), "roads cover the whole city and wait for the center")
	force(gs, "center", int(data.unlocks["building_unlock_center_level"]["roads"]))
	var before: float = gs.rate_per_hour(C, "farm")
	gs.collect(C, "farm")
	time[0] += 120
	var earned: float = gs.pending_exact(C, "farm")
	var cost: Dictionary = gs.upgrade_cost(C, "roads")
	gs.start_upgrade(C, "roads")
	time[0] += cost["seconds"]
	gs.tick()
	check(near(gs.rate_per_hour(C, "farm"), before * (1.0 + bonus)), "roads raise every building's output")
	check(near(gs.pending_exact(C, "farm"), earned + before * cost["seconds"] / 3600.0), "what was earned before the roads is kept as it was")
	var upgrades: Array = gs.build_menu(C).filter(func(item): return item["building"] == "roads")
	check(upgrades.size() == 1 and upgrades[0]["upgrade"], "road upgrades are sold in the build menu")
	level_to(gs, "roads", gs.max_level())
	check(near(gs.output_multiplier(C), gs.economy(C, "output") * (1.0 + bonus * gs.max_level())), "roads go up to the max level")
	check(gs.build_menu(C).filter(func(item): return item["building"] == "roads").is_empty(), "and leave the menu when finished")


func test_housing() -> void:
	print("housing")
	var gs := fresh()
	rich(gs)
	var extra: Dictionary = data.hires["extra_slots"]
	var base: int = gs.base_hire_slots()
	force(gs, "center", 10)
	force(gs, "farm", 10)
	while gs.hire(C, "farm"):
		pass
	check(gs.hires(C, "farm") == base, "without housing a building stops at its own slots")
	var villagers: int = gs.villager_cap(C)
	force(gs, "house_1", int(extra["housing_levels_per_slot"]))
	check(gs.extra_hire_slots(C) == 1, "enough housing levels open an extra slot")
	check(gs.villager_cap(C) > villagers, "housing raises the villager cap")
	check(gs.hire_cost(C, "farm").get("coins") == int(extra["costs"][0]["coins"]), "the extra slot has its own price")
	check(gs.hire(C, "farm") and gs.hires(C, "farm") == base + 1, "and can be filled")
	check(not gs.hire(C, "farm"), "one slot per housing step")
	check(gs.hire_block_reason(C, "house_1") == "no_output", "housing itself takes no workers")
	for id in gs.building_ids(C):
		force(gs, id, 10)
		gs.cities[C]["buildings"][id]["hires"] = gs.max_hire_slots()
	check(gs.villager_cap(C) <= int(data.game["villagers"]["max_on_screen"]), "villagers never exceed the on-screen limit")
	check(gs.villager_cap(C) >= 24, "a finished city is busy (%d villagers)" % gs.villager_cap(C))


func test_barracks() -> void:
	print("barracks")
	var gs := fresh()
	rich(gs)
	check(gs.strength == 0, "no strength without barracks")
	force(gs, "center", 7)
	level_to(gs, "barracks_1", 1)
	var t: Dictionary = data.building_types["barracks"]
	check(gs.strength == int(round(t["strength_base"])), "a barracks gives strength")
	level_to(gs, "barracks_1", 3)
	check(gs.strength == int(round(t["strength_base"] * pow(t["strength_growth"], 2))), "strength grows with level")
	level_to(gs, "barracks_2", 1)
	check(gs.strength == int(round(t["strength_base"] * pow(t["strength_growth"], 2) + t["strength_base"])), "and adds up across the group")
	gs.save_game()
	var b := fresh()
	b.load_game()
	check(b.strength == gs.strength, "strength survives a save")
	check(SaveStore.read(SAVE).get("strength") == gs.strength, "and is written to the save file")


func test_cities() -> void:
	print("cities")
	var gs := fresh()
	rich(gs)
	var second: String = data.city_order[1]
	check(gs.is_city_unlocked(C) and not gs.is_city_unlocked(second), "only the first city is open at the start")
	gs.set_active_city(second)
	check(gs.active_city == C, "a locked city cannot be opened")
	for req_type in data.gating["default"]["10"]:
		for id in gs.building_ids(C):
			if gs.type_id(C, id) == req_type:
				force(gs, id, 10)
				break
	force(gs, "center", 9)
	time[0] += 3600
	var unlocked := []
	gs.city_unlocked.connect(func(city): unlocked.append(city))
	level_to(gs, "center", 10)
	check(gs.is_city_unlocked(second) and unlocked == [second], "center level 10 opens the next city")
	check(gs.level(second, gs.center_id(second)) == 1 and gs.level(second, "farm") == 1 and gs.level(second, "market_1") == 1,
			"it starts with a center, a farm and a market")
	check(gs.pending(second, "farm") == 0, "and starts producing from the moment it opens")
	var cost_scale: float = gs.economy(second, "cost")
	var out_scale: float = gs.economy(second, "output")
	var up: Dictionary = data.building_types["farm"]["upgrade"]
	check(gs.upgrade_cost(second, "farm")["coins"] == int(round(up["base_coins"] * up["cost_growth"] * cost_scale)), "a later city costs more, by its scale in data")
	check(near(gs.building_rate(second, "farm"), data.building_types["farm"]["base_rate_per_hour"] * out_scale), "and produces more")
	gs.collect(C, "farm")
	gs.set_active_city(second)
	check(gs.active_city == second, "the new city can be opened")
	time[0] += 1800
	check(gs.pending(C, "farm") > 0, "the old city keeps producing while another is on screen")
	var food: int = gs.resource_amount("food")
	gs.collect(second, "farm")
	check(gs.resource_amount("food") > food, "all cities share one stock of resources")
	gs.save_game()
	var b := fresh()
	b.load_game()
	check(b.is_city_unlocked(second) and b.active_city == second, "unlocked cities and the open tab are saved")
	var longest := 0
	for city in data.city_order:
		for id in b.building_ids(city):
			for lv in b.max_level():
				b.cities[city]["buildings"][id]["level"] = lv
				longest = maxi(longest, b.upgrade_cost(city, id)["seconds"])
	check(longest <= int(data.game["max_upgrade_seconds"]), "no timer in any city is over the limit (longest %.1f hours)" % (longest / 3600.0))
	print("    longest upgrade timer in the game: %.1f hours" % (longest / 3600.0))


func test_towers() -> void:
	print("watchtowers")
	var gs := fresh()
	rich(gs)
	var t: Dictionary = data.building_types["tower"]
	var opens := int(data.unlocks["building_unlock_center_level"]["tower"])
	check(gs.defense == 0, "no defense without towers")
	check(gs.lock_info(C, "tower_1").get("center_level") == opens, "towers wait for the center level in data")
	force(gs, "center", opens)
	var offered: Array = gs.build_menu(C).filter(func(item): return item["type"] == "tower")
	check(offered.size() == 1 and offered[0]["building"] == "tower_1", "the build menu offers the first tower")
	level_to(gs, "tower_1", 1)
	check(gs.defense == int(round(t["defense_base"])), "a tower gives defense")
	check(gs.strength == 0, "and leaves strength alone")
	level_to(gs, "tower_1", 3)
	level_to(gs, "tower_2", 1)
	var expected := int(round(t["defense_base"] * pow(t["defense_growth"], 2) + t["defense_base"]))
	check(gs.defense == expected and gs.city_defense(C) == expected, "defense grows with level and adds up")
	check(gs.hire_block_reason(C, "tower_1") == "no_output" and gs.pending(C, "towers") == 0, "towers produce nothing and take no workers")
	for req in data.gating["default"]:
		check(not data.gating["default"][req].has("tower"), "towers are optional for city center level %s" % req)
	gs.save_game()
	var b := fresh()
	b.load_game()
	check(b.defense == expected and b.level(C, "tower_1") == 3, "towers and defense survive a save")


func test_grid() -> void:
	print("grid")
	IsoGrid.configure(data.game)
	check(IsoGrid.tile_w == float(data.game["grid"]["tile_width"]) and IsoGrid.tile_h == float(data.game["grid"]["tile_height"]), "tile size comes from game.json")
	var exact := true
	for cell in [Vector2(0, 0), Vector2(3, -7), Vector2(-12, 5), Vector2(2.5, 9.25)]:
		var back: Vector2 = IsoGrid.screen_to_grid(IsoGrid.grid_to_screen(cell.x, cell.y))
		exact = exact and back.distance_to(cell) < 0.0001
	check(exact, "screen_to_grid is the inverse of grid_to_screen")
	var a: Vector2 = IsoGrid.grid_to_screen(4, 4)
	var b: Vector2 = IsoGrid.grid_to_screen(5, 3)
	check(near(a.y, b.y) and b.x > a.x, "cells with the same col + row sit at the same height on screen")
	check(IsoGrid.grid_to_screen(5, 5).y > a.y, "a larger col + row is lower on screen, so it is drawn in front")
	check(near(IsoGrid.footprint_width(2, 2), 2.0 * IsoGrid.tile_w), "a 2 by 2 footprint is two tiles wide on screen")
	check(IsoGrid.footprint_front(1, 1, 2, 2) == IsoGrid.grid_to_screen(3, 3), "a sprite stands on the front corner of its footprint")


func test_layouts() -> void:
	print("layouts")
	for type_id in data.building_types:
		var t: Dictionary = data.building_types[type_id]
		if not t.get("district", false):
			check(t.get("footprint") is Array and t.has("sprite"), "%s has a footprint and sprite tuning in data" % type_id)
	for city in data.city_order:
		var layout: Dictionary = data.cities[city]
		var problems: Array = CityLayout.problems(layout, data.building_types)
		check(problems.is_empty(), "%s: nothing overlaps and everything is on the grid %s" % [city, problems.slice(0, 3)])
		var empty: Array = CityLayout.empty_city_tiles(layout, data.building_types)
		check(empty.is_empty(), "%s: every tile inside the city is road, building or decoration (%d empty)" % [city, empty.size()])
		var roads: Dictionary = CityLayout.road_tiles(layout)
		var reachable := 0
		var total := 0
		for b in CityLayout.buildings(layout, data.building_types):
			if CityLayout.wall_tiles(layout).has(b["cell"]):
				continue   # towers stand on the wall, not on a street
			total += 1
			var touches := false
			for col in range(b["cell"].x - 1, b["cell"].x + b["size"].x + 1):
				for row in range(b["cell"].y - 1, b["cell"].y + b["size"].y + 1):
					touches = touches or roads.has(Vector2i(col, row))
			reachable += 1 if touches else 0
		check(reachable == total, "%s: every building stands beside a road (%d of %d)" % [city, reachable, total])
	# A broken layout is caught.
	var broken: Dictionary = data.cities[C].duplicate(true)
	broken["buildings"].append({"id": "clash", "type": "farm", "cell": [1, 1]})
	check(not CityLayout.problems(broken, data.building_types).is_empty(), "an overlapping building is reported")
