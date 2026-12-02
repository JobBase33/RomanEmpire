extends PanelContainer
## Bottom sheet for one building: level, output, storage, hires and the
## upgrade button. It reads everything from GameState and refreshes only
## when a signal says a value it shows has changed.

const Fmt = preload("res://scripts/ui/fmt.gd")

const REASONS := {
	"locked": "Locked",
	"max_level": "Maximum level reached",
	"upgrading": "Upgrade in progress",
	"requirements": "City center requirements not met",
	"no_builder": "All builders are busy",
}

var city_id := ""
var building_id := ""

var _title := Label.new()
var _close := Button.new()
var _stats := Label.new()
var _storage := Label.new()
var _requirements := RichTextLabel.new()
var _hire_label := Label.new()
var _hire_button := Button.new()
var _progress := ProgressBar.new()
var _upgrade_button := Button.new()
var _note := Label.new()


func _ready() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)

	var header := HBoxContainer.new()
	_title.add_theme_font_size_override("font_size", 34)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close.text = "Close"
	_close.pressed.connect(close)
	header.add_child(_title)
	header.add_child(_close)
	box.add_child(header)

	_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_stats)
	box.add_child(_storage)

	_requirements.bbcode_enabled = true
	_requirements.fit_content = true
	_requirements.scroll_active = false
	_requirements.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_requirements)

	var hire_row := HBoxContainer.new()
	_hire_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hire_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hire_button.custom_minimum_size = Vector2(250, 64)
	_hire_button.pressed.connect(func(): GameState.hire(city_id, building_id))
	hire_row.add_child(_hire_label)
	hire_row.add_child(_hire_button)
	box.add_child(hire_row)

	_progress.custom_minimum_size = Vector2(0, 30)
	_progress.show_percentage = false
	box.add_child(_progress)

	_upgrade_button.custom_minimum_size = Vector2(0, 96)
	_upgrade_button.pressed.connect(func(): GameState.start_upgrade(city_id, building_id))
	box.add_child(_upgrade_button)

	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.add_theme_color_override("font_color", Color("#ffd27a"))
	box.add_child(_note)

	GameState.building_changed.connect(func(city, _id): if city == city_id: _refresh())
	GameState.resource_changed.connect(func(_id, _amount): _refresh())
	GameState.builders_changed.connect(func(_free, _total): _refresh())
	GameState.strength_changed.connect(func(_amount): _refresh())
	GameState.defense_changed.connect(func(_amount): _refresh())
	GameState.pending_changed.connect(_on_pending_changed)
	GameState.ticked.connect(_on_ticked)
	hide()


func open(city: String, id: String) -> void:
	city_id = city
	building_id = id
	show()
	_refresh()


func close() -> void:
	hide()
	building_id = ""


func _on_pending_changed(city: String, site: String, _amount: int, _full: bool) -> void:
	if visible and city == city_id and site == GameState.site_of(city_id, building_id):
		_refresh_storage()


func _on_ticked(_now: float) -> void:
	if visible and GameState.is_upgrading(city_id, building_id):
		_refresh_progress()


func _res_name(res_id: String) -> String:
	return GameState.data.resources_by_id.get(res_id, {}).get("name", res_id)


func _refresh() -> void:
	if not visible or building_id == "":
		return
	var gs := GameState
	var level: int = gs.level(city_id, building_id)
	var site: String = gs.site_of(city_id, building_id)
	var res_id: String = gs.produced_resource(city_id, site)
	var in_group: bool = gs.building_info(city_id, building_id).get("in_group", false)
	var built := level > 0

	_title.text = gs.building_name(city_id, building_id) + ("   Level %d" % level if built else "")

	# Output
	_stats.visible = built
	var type: Dictionary = gs.type_def(city_id, building_id)
	if gs.is_center(city_id, building_id):
		_stats.text = "Reach level %d to unlock the next city." % gs.max_level()
	elif type.has("strength_base"):
		_stats.text = "Trains soldiers. Total strength: %s\nStrength will matter when the Colosseum opens." % Fmt.num(gs.strength)
	elif type.has("defense_base"):
		_stats.text = "Guards the city. Defense here: %s (all cities: %s)\nDefense will matter when invaders arrive." % [
			Fmt.num(gs.city_defense(city_id)), Fmt.num(gs.defense)]
	elif type.has("villagers_per_level"):
		var per_slot := int(gs.data.hires.get("extra_slots", {}).get("housing_levels_per_slot", 0))
		_stats.text = "Homes bring more villagers to the city (%d now)." % gs.villager_cap(city_id)
		var max_extra: int = gs.max_hire_slots() - gs.base_hire_slots()
		if per_slot > 0 and gs.extra_hire_slots(city_id) >= max_extra:
			_stats.text += "\nHousing has opened all %d extra worker slots in every building." % max_extra
		elif per_slot > 0:
			_stats.text += "\nEvery %d housing levels open an extra worker slot in every building (%d more to go)." % [
				per_slot, per_slot - gs.housing_levels(city_id) % per_slot]
	elif res_id == "":
		_stats.text = ""
	else:
		_stats.text = "Output: %s %s per hour" % [Fmt.num(gs.building_rate(city_id, building_id)), _res_name(res_id)]
		if level < gs.max_level():
			_stats.text += "  (next level: %s)" % Fmt.num(gs.building_rate(city_id, building_id, level + 1))
		if in_group:
			_stats.text += "\nWhole group: %s per hour" % Fmt.num(gs.rate_per_hour(city_id, site))
		var input: Dictionary = gs.consumed_input(city_id, site)
		if not input.is_empty():
			_stats.text += "\nTap to turn %s into %s (%d %s each). You have %s %s." % [
				_res_name(input["resource"]), _res_name(res_id), int(input.get("amount", 1)), _res_name(input["resource"]),
				Fmt.num(gs.resource_amount(input["resource"])), _res_name(input["resource"])]
	_refresh_storage()

	# City center requirements
	_requirements.visible = false
	if gs.is_center(city_id, building_id) and level < gs.max_level():
		var lines := []
		for req in gs.center_requirements(city_id):
			var color := "#9be37a" if req["met"] else "#ff9a8a"
			lines.append("[color=%s]%s  %s level %d  (now %d)[/color]" % [
				color, "OK" if req["met"] else "--", req["name"], req["need"], req["have"]])
		if not lines.is_empty():
			_requirements.text = "Needed for level %d:\n%s" % [level + 1, "\n".join(lines)]
			_requirements.visible = true

	# Hires
	var hire_reason: String = gs.hire_block_reason(city_id, building_id)
	var show_hires := built and hire_reason != "no_output"
	_hire_label.get_parent().visible = show_hires
	if show_hires:
		var bonus := int(round(float(gs.data.hires.get("output_bonus_per_hire", 0)) * 100))
		_hire_label.text = "Workers %d / %d   (+%d%% output each)" % [
			gs.hires(city_id, building_id), gs.base_hire_slots() + gs.extra_hire_slots(city_id), bonus]
		_hire_button.disabled = hire_reason != ""
		match hire_reason:
			"all_hired":
				_hire_button.text = "All hired"
			"slot_locked":
				var next_level: int = gs.next_hire_slot_level(city_id, building_id)
				_hire_button.text = "Next slot at Lv %d" % next_level if next_level > 0 else "More housing needed"
			_:
				_hire_button.text = "Hire: " + _cost_text(gs.hire_cost(city_id, building_id))

	# Upgrade
	var reason: String = gs.upgrade_block_reason(city_id, building_id)
	var upgrading: bool = gs.is_upgrading(city_id, building_id)
	_progress.visible = upgrading
	_upgrade_button.visible = not upgrading and reason != "max_level" and reason != "locked"
	_note.text = ""
	if upgrading:
		_refresh_progress()
	elif reason == "locked":
		var lock: Dictionary = gs.lock_info(city_id, building_id)
		if lock.has("previous"):
			_note.text = "Opens when %s reaches level %d." % [gs.building_name(city_id, lock["previous"]), lock["level"]]
		else:
			_note.text = "Opens at City Center level %d." % lock.get("center_level", 0)
	elif reason == "max_level":
		_note.text = REASONS[reason]
	else:
		var cost: Dictionary = gs.upgrade_cost(city_id, building_id)
		_upgrade_button.text = "%s\n%s Coins + %s %s   -   %s" % [
			"Upgrade to level %d" % cost["target"] if built else "Build",
			Fmt.num(cost["coins"]), Fmt.num(cost["material_amount"]), _res_name(cost["material"]),
			Fmt.duration(cost["seconds"])]
		_upgrade_button.disabled = reason != ""
		match reason:
			"coins":
				_note.text = "Not enough Coins"
			"material":
				_note.text = "Not enough " + _res_name(cost["material"])
			_:
				_note.text = REASONS.get(reason, "")
	_note.visible = _note.text != ""


func _refresh_storage() -> void:
	var site: String = GameState.site_of(city_id, building_id)
	var cap: int = GameState.storage_cap(city_id, site)
	_storage.visible = cap > 0
	if cap > 0:
		var amount: int = GameState.pending(city_id, site)
		_storage.text = "Storage: %s / %s%s" % [Fmt.num(amount), Fmt.num(cap), "   FULL - tap the building" if amount >= cap else ""]


func _refresh_progress() -> void:
	var u: Dictionary = GameState.upgrade_in_progress(city_id, building_id)
	if u.is_empty():
		return
	var total := maxf(1.0, float(u["finish_time"]) - float(u["start_time"]))
	var left: float = GameState.upgrade_seconds_left(city_id, building_id)
	_progress.max_value = total
	_progress.value = total - left
	_note.text = "%s: %s left" % ["Upgrading" if GameState.level(city_id, building_id) > 0 else "Building", Fmt.duration(left)]
	_note.visible = true


func _cost_text(cost: Dictionary) -> String:
	var parts := []
	for res_id in cost:
		parts.append("%s %s" % [Fmt.num(cost[res_id]), _res_name(res_id)])
	return " + ".join(parts)
