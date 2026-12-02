extends Control
## The one screen of Phase 1, in portrait: top bar, city tabs, the city,
## and the building sheet. It builds its own layout and holds no game math.

const CityView = preload("res://scripts/ui/city_view.gd")
const BuildingSheet = preload("res://scripts/ui/building_sheet.gd")
const BuildMenu = preload("res://scripts/ui/build_menu.gd")
const Fmt = preload("res://scripts/ui/fmt.gd")

const FLOAT_POOL_SIZE := 12

var _city := CityView.new()
var _sheet := BuildingSheet.new()
var _build_menu := BuildMenu.new()
var _build_button := Button.new()
var _settings := PanelContainer.new()
var _settings_info := Label.new()
var _reset_button := Button.new()
var _overlay_button := Button.new()
var _debug_report := Label.new()
var _resource_labels: Dictionary = {}
var _builders := Label.new()
var _tabs := HBoxContainer.new()
var _collect_all := Button.new()
var _toast := Label.new()
var _toast_tween: Tween
var _float_layer := Control.new()
var _float_pool: Array = []
var _float_next := 0


func _ready() -> void:
	theme = _make_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_city.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_city)

	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	top.add_child(_make_top_bar())
	top.add_child(_make_tab_row())

	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.position.y = 300
	_toast.add_theme_font_size_override("font_size", 30)
	_toast.add_theme_color_override("font_outline_color", Color("#2b2118"))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.modulate.a = 0.0
	add_child(_toast)

	_build_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_build_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_build_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_build_button.custom_minimum_size = Vector2(210, 96)
	_build_button.position -= Vector2(24, 40)
	_build_button.add_theme_font_size_override("font_size", 30)
	_build_button.pressed.connect(_on_build_pressed)
	add_child(_build_button)

	_sheet.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_sheet.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_sheet)

	_build_menu.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_build_menu.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_build_menu)

	_debug_report.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_debug_report.position.y = 190
	_debug_report.add_theme_font_size_override("font_size", 17)
	_debug_report.add_theme_color_override("font_outline_color", Color("#2b2118"))
	_debug_report.add_theme_constant_override("outline_size", 6)
	_debug_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debug_report.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_report.hide()
	add_child(_debug_report)

	_make_settings()

	_float_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_float_layer)
	for i in FLOAT_POOL_SIZE:
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 32)
		label.add_theme_color_override("font_outline_color", Color("#2b2118"))
		label.add_theme_constant_override("outline_size", 8)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.hide()
		_float_layer.add_child(label)
		_float_pool.append(label)

	_city.building_tapped.connect(_on_building_tapped)
	_city.ground_tapped.connect(_close_sheets)
	GameState.resource_changed.connect(_on_resource_changed)
	GameState.builders_changed.connect(_on_builders_changed)
	GameState.upgrade_finished.connect(_on_upgrade_finished)
	GameState.building_changed.connect(func(_c, _id): _refresh_collect_all(); _refresh_build_button())
	GameState.city_unlocked.connect(_on_city_unlocked)
	GameState.active_city_changed.connect(_show_city)
	GameState.game_loaded.connect(_show_everything)
	_show_everything()


func _show_everything() -> void:
	for res_id in _resource_labels:
		_on_resource_changed(res_id, GameState.resource_amount(res_id))
	_on_builders_changed(GameState.builders_free(), GameState.builders_total)
	_rebuild_tabs()
	_show_city(GameState.active_city)


func _show_city(city_id: String) -> void:
	_close_sheets()
	_city.show_city(city_id)
	_rebuild_tabs()
	_refresh_collect_all()
	_refresh_build_button()
	_refresh_debug_report()


func _close_sheets() -> void:
	_sheet.close()
	_build_menu.close()
	_settings.hide()


func _on_city_unlocked(city_id: String) -> void:
	_rebuild_tabs()
	_show_toast("%s is open! Find it in the tabs above." % GameState.data.cities[city_id].get("name", city_id))


# ---------------------------------------------------------------- settings

func _make_settings() -> void:
	_settings.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_settings.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_settings.add_child(box)
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 34)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(_settings.hide)
	header.add_child(title)
	header.add_child(close_button)
	box.add_child(header)
	_settings_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_settings_info)
	_overlay_button.custom_minimum_size = Vector2(0, 72)
	_overlay_button.text = "Grid overlay (G)"
	_overlay_button.pressed.connect(func(): _settings.hide(); _toggle_overlay())
	box.add_child(_overlay_button)
	_reset_button.custom_minimum_size = Vector2(0, 72)
	_reset_button.pressed.connect(_on_reset_pressed)
	box.add_child(_reset_button)
	_settings.hide()
	add_child(_settings)


func _open_settings() -> void:
	_close_sheets()
	var open_cities := 0
	for city_id in GameState.data.city_order:
		if GameState.is_city_unlocked(city_id):
			open_cities += 1
	_settings_info.text = "Cities open: %d of %d\nStrength: %s\nDefense: %s\nThe game saves by itself every %d seconds and when you leave the app." % [
		open_cities, GameState.data.city_order.size(), Fmt.num(GameState.strength), Fmt.num(GameState.defense),
		int(GameState.data.game.get("autosave_seconds", 30))]
	_reset_button.text = "Start over"
	_reset_button.set_meta("armed", false)
	_settings.show()


## The layout debug overlay: grid, footprints, anchors and a list of
## anything that overlaps or sits off the grid.
func _toggle_overlay() -> void:
	_city.set_debug_overlay(not _city.debug_overlay)
	_refresh_debug_report()


func _refresh_debug_report() -> void:
	_debug_report.visible = _city.debug_overlay
	if not _city.debug_overlay:
		return
	var report: Array = _city.debug_report()
	var lines := ["GRID OVERLAY  -  yellow: footprint  -  pink dot: anchor  -  white: sprite  -  red: overlap"]
	lines.append("No overlaps, nothing off the grid, no empty tiles." if report.is_empty() else "%d things to look at:" % report.size())
	lines.append_array(report.slice(0, 12))
	_debug_report.text = "\n".join(lines)
	for line in report:
		print("Layout check, %s: %s" % [GameState.active_city, line])


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		_toggle_overlay()


## Erasing progress takes two taps.
func _on_reset_pressed() -> void:
	if not _reset_button.get_meta("armed", false):
		_reset_button.set_meta("armed", true)
		_reset_button.text = "Tap again to erase all progress"
		return
	_settings.hide()
	GameState.reset_game()


func _on_build_pressed() -> void:
	_close_sheets()
	_build_menu.open(GameState.active_city)


## The button shows how many buildings are ready to buy, since nothing on
## the map hints at them.
func _refresh_build_button() -> void:
	var count: int = GameState.build_menu_open_count(GameState.active_city)
	_build_button.text = "Build (%d)" % count if count > 0 else "Build"


# ---------------------------------------------------------------- layout

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 24
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#3a2c22")
	panel.border_color = Color("#2b2118")
	panel.set_border_width_all(3)
	panel.set_content_margin_all(16)
	t.set_stylebox("panel", "PanelContainer", panel)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var b := StyleBoxFlat.new()
		b.bg_color = {"normal": Color("#c8553d"), "hover": Color("#d6644c"), "pressed": Color("#a8432e"), "disabled": Color("#5d5048")}[state]
		b.border_color = Color("#2b2118")
		b.set_border_width_all(3)
		b.set_corner_radius_all(10)
		b.set_content_margin_all(10)
		t.set_stylebox(state, "Button", b)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(color_name, "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("#b8aca2"))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	return t


func _make_top_bar() -> Control:
	var panel := PanelContainer.new()
	var column := VBoxContainer.new()
	panel.add_child(column)
	# Keep clear of a phone's notch or status bar.
	var inset := Control.new()
	var safe := DisplayServer.get_display_safe_area()
	var window := DisplayServer.window_get_size()
	if window.y > 0 and safe.position.y > 0:
		inset.custom_minimum_size.y = safe.position.y * get_viewport_rect().size.y / float(window.y)
	column.add_child(inset)

	var row := HBoxContainer.new()
	column.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	row.add_child(grid)
	for res in GameState.data.resources:
		var chip := HBoxContainer.new()
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var swatch := ColorRect.new()   # stands in for the resource icon
		swatch.color = Color(res.get("color", "#ffffff"))
		swatch.custom_minimum_size = Vector2(22, 22)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var label := Label.new()
		chip.add_child(swatch)
		chip.add_child(label)
		grid.add_child(chip)
		_resource_labels[res["id"]] = label
	_builders.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_builders)
	return panel


func _make_tab_row() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_tabs)
	_collect_all.text = "Collect all"
	_collect_all.pressed.connect(_on_collect_all)
	row.add_child(_collect_all)
	var settings_button := Button.new()
	settings_button.text = "Menu"
	settings_button.pressed.connect(_open_settings)
	row.add_child(settings_button)
	return margin


func _rebuild_tabs() -> void:
	for child in _tabs.get_children():
		child.queue_free()
	for city_id in GameState.data.city_order:
		var tab := Button.new()
		tab.text = GameState.data.cities[city_id].get("name", city_id)
		tab.tooltip_text = "" if GameState.is_city_unlocked(city_id) else "Opens when the previous city center reaches level %d" % GameState.max_level()
		tab.toggle_mode = true
		tab.button_pressed = city_id == GameState.active_city
		tab.disabled = not GameState.is_city_unlocked(city_id)
		tab.pressed.connect(GameState.set_active_city.bind(city_id))
		_tabs.add_child(tab)


func _refresh_collect_all() -> void:
	_collect_all.visible = GameState.can_collect_all(GameState.active_city)


# ---------------------------------------------------------------- reacting

func _on_resource_changed(res_id: String, amount: int) -> void:
	if _resource_labels.has(res_id):
		var res: Dictionary = GameState.data.resources_by_id[res_id]
		_resource_labels[res_id].text = "%s %s" % [res.get("name", res_id), Fmt.num(amount)]


func _on_builders_changed(free: int, total: int) -> void:
	_builders.text = "Builders\n%d / %d free" % [free, total]


func _on_building_tapped(building_id: String, screen_pos: Vector2) -> void:
	var city: String = GameState.active_city
	var site: String = GameState.site_of(city, building_id)
	var amount: int = GameState.collect(city, site)
	if amount > 0:
		_float_gain(GameState.produced_resource(city, site), amount, screen_pos)
	elif GameState.pending(city, site) > 0:
		# Work is waiting but the input (iron, for a forge) has run out.
		var input: Dictionary = GameState.consumed_input(city, site)
		_float_note("Needs " + GameState.data.resources_by_id.get(input.get("resource", ""), {}).get("name", "input"), screen_pos)
	_close_sheets()
	_sheet.open(city, building_id)


func _on_collect_all() -> void:
	var got: Dictionary = GameState.collect_all(GameState.active_city)
	var pos := _collect_all.global_position + Vector2(0, _collect_all.size.y + 10)
	for res_id in got:
		_float_gain(res_id, got[res_id], pos)
		pos.y += 44


func _on_upgrade_finished(city_id: String, building_id: String, new_level: int) -> void:
	var name_text: String = GameState.building_name(city_id, building_id)
	_show_toast("%s built!" % name_text if new_level == 1 else "%s reached level %d!" % [name_text, new_level])


func _show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween != null:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.5)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


## "+12 Food" drifting up from where the player tapped. Labels are reused.
func _float_gain(res_id: String, amount: int, screen_pos: Vector2) -> void:
	var res: Dictionary = GameState.data.resources_by_id.get(res_id, {})
	_float_text("+%s %s" % [Fmt.num(amount), res.get("name", res_id)], Color(res.get("color", "#ffffff")), screen_pos)


func _float_note(text: String, screen_pos: Vector2) -> void:
	_float_text(text, Color("#ff9a8a"), screen_pos)


func _float_text(text: String, color: Color, screen_pos: Vector2) -> void:
	var label: Label = _float_pool[_float_next]
	_float_next = (_float_next + 1) % _float_pool.size()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.reset_size()
	label.position = screen_pos - Vector2(label.size.x / 2.0, 70)
	label.modulate.a = 1.0
	label.show()
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 110, 1.0)
	tween.tween_property(label, "modulate:a", 0.0, 1.0).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(label.hide)
