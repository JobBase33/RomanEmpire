extends PanelContainer
## The build menu: a bottom sheet listing the buildings that can be bought
## next in this city. Buying one makes it appear at its fixed spot. The list
## comes from GameState.build_menu(); this file only shows it.

const Fmt = preload("res://scripts/ui/fmt.gd")

var city_id := ""

var _rows := VBoxContainer.new()
var _empty := Label.new()


func _ready() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	add_child(box)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Build"
	title.add_theme_font_size_override("font_size", 34)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(close)
	header.add_child(title)
	header.add_child(close_button)
	box.add_child(header)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 340)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 12)
	scroll.add_child(_rows)

	_empty.text = "Everything in this city has been built."
	_empty.hide()
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_empty)

	GameState.building_changed.connect(func(city, _id): if city == city_id: _refresh())
	GameState.resource_changed.connect(func(_id, _amount): _refresh())
	GameState.builders_changed.connect(func(_free, _total): _refresh())
	hide()


func open(city: String) -> void:
	city_id = city
	show()
	_refresh()


func close() -> void:
	hide()


func _res_name(res_id: String) -> String:
	return GameState.data.resources_by_id.get(res_id, {}).get("name", res_id)


func _refresh() -> void:
	if not visible:
		return
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var menu: Array = GameState.build_menu(city_id)
	# Buildings that can be bought now come first.
	menu.sort_custom(func(a, b): return a["lock"].is_empty() and not b["lock"].is_empty())
	_empty.visible = menu.is_empty()
	for item in menu:
		_rows.add_child(_make_row(item))


func _make_row(item: Dictionary) -> Control:
	var type: Dictionary = GameState.data.building_types.get(item["type"], {})
	var locked: bool = not item["lock"].is_empty()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)

	var swatch := ColorRect.new()   # stands in for the building's picture
	swatch.color = Color(type.get("color", "#888888"))
	swatch.custom_minimum_size = Vector2(64, 64)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)

	var text := Label.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cost: Dictionary = item["cost"]
	var lines := [item["name"]]
	if item["upgrade"]:
		lines[0] += "  level %d  -  upgrade" % item["level"]
	if item["produces"] != "":
		lines[0] += "  -  makes " + _res_name(item["produces"])
	elif type.has("output_bonus_per_level"):
		lines[0] += "  -  +%d%% output for every building" % int(round(float(type["output_bonus_per_level"]) * 100))
	elif type.has("villagers_per_level"):
		lines[0] += "  -  more villagers and worker slots"
	elif type.has("strength_base"):
		lines[0] += "  -  adds strength"
	elif type.has("defense_base"):
		lines[0] += "  -  adds defense"
	if locked:
		var lock: Dictionary = item["lock"]
		if lock.has("previous"):
			lines.append("Opens when %s reaches level %d" % [GameState.building_name(city_id, lock["previous"]), lock["level"]])
		else:
			lines.append("Opens at City Center level %d" % lock.get("center_level", 0))
		text.modulate.a = 0.6
		swatch.modulate.a = 0.4
	else:
		lines.append("%s Coins + %s %s   -   %s" % [Fmt.num(cost["coins"]), Fmt.num(cost["material_amount"]),
				_res_name(cost["material"]), Fmt.duration(cost["seconds"])])
		match item["reason"]:
			"coins":
				lines.append("Not enough Coins")
			"material":
				lines.append("Not enough " + _res_name(cost["material"]))
			"no_builder":
				lines.append("All builders are busy")
	text.text = "\n".join(lines)
	row.add_child(text)

	if not locked:
		var buy := Button.new()
		buy.text = "Upgrade" if item["upgrade"] else "Build"
		buy.custom_minimum_size = Vector2(140, 72)
		buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		buy.disabled = item["reason"] != ""
		buy.pressed.connect(GameState.start_upgrade.bind(city_id, item["building"]))
		row.add_child(buy)
	return row
