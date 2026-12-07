extends TabContainer

const ConstructionValues = preload("res://ui/construction_values.gd")
const TAB_TITLES: Array[StringName] = [&"PAUSE_TAB_STATS", &"PAUSE_TAB_ABILITIES", &"PAUSE_TAB_PERKS"]
const ACTIVE_COLOR := Color("9fe1ae")
const INACTIVE_COLOR := Color("e6bc89")

var _player: PlayerController
var _loadout: AbilityLoadout
var _perks: PerkSystem
var _stats_rows: VBoxContainer
var _ability_rows: VBoxContainer
var _perk_rows: VBoxContainer
var _refresh_queued: bool


func configure(player: PlayerController, loadout: AbilityLoadout, perks: PerkSystem) -> void:
	_player = player
	_loadout = loadout
	_perks = perks


func _ready() -> void:
	custom_minimum_size.y = 500
	tab_alignment = TabBar.ALIGNMENT_CENTER
	clip_tabs = false
	add_theme_font_size_override("font_size", 31)
	_stats_rows = _add_page(&"Stats")
	_ability_rows = _add_page(&"Abilities")
	_perk_rows = _add_page(&"Perks")
	var touch_height := preload("res://ui/hud_safe_area.gd").get_minimum_touch_size(get_window()).y
	var text_height := get_theme_font("font").get_height(get_theme_font_size("font_size"))
	for state: StringName in [&"tab_selected", &"tab_unselected", &"tab_hovered"]:
		var style := get_theme_stylebox(state).duplicate() as StyleBox
		style.content_margin_top = maxf(style.get_margin(SIDE_TOP), ceilf((touch_height - text_height) / 2))
		style.content_margin_bottom = maxf(style.get_margin(SIDE_BOTTOM), ceilf((touch_height - text_height) / 2))
		add_theme_stylebox_override(state, style)
	_translate_tabs()
	get_tab_bar().gui_input.connect(_on_tab_input)
	visibility_changed.connect(_queue_refresh)
	_player.health.health_changed.connect(_on_health_changed)
	_player.stats.changed.connect(_queue_refresh)
	_loadout.changed.connect(_queue_refresh)
	_perks.changed.connect(_queue_refresh)
	_refresh_if_visible()


func _on_tab_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		var tab_bar := get_tab_bar()
		var index := tab_bar.get_tab_idx_at_point(event.position)
		if index >= 0:
			current_tab = index
			tab_bar.accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_translate_tabs()
		_queue_refresh()


func _translate_tabs() -> void:
	for index: int in TAB_TITLES.size():
		set_tab_title(index, tr(TAB_TITLES[index]))


func _add_page(page_name: StringName) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = page_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var padding := MarginContainer.new()
	padding.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge: String in ["left", "top", "right", "bottom"]:
		padding.add_theme_constant_override("margin_" + edge, 16)
	scroll.add_child(padding)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.add_theme_constant_override("separation", 14)
	padding.add_child(rows)
	add_child(scroll)
	return rows


func _on_health_changed(_current: float, _maximum: float) -> void:
	_queue_refresh()


func _queue_refresh() -> void:
	if is_visible_in_tree() and not _refresh_queued:
		_refresh_queued = true
		_refresh_if_visible.call_deferred()


func _refresh_if_visible() -> void:
	_refresh_queued = false
	if not is_visible_in_tree():
		return
	for rows: VBoxContainer in [_stats_rows, _ability_rows, _perk_rows]:
		for row: Node in rows.get_children():
			rows.remove_child(row)
			row.queue_free()
	_refresh_stats()
	_refresh_abilities()
	_refresh_perks()


func _refresh_stats() -> void:
	var state := _player.state
	_add_stat(tr("PAUSE_STAT_LEVEL"), str(state.level))
	_add_stat(tr("PAUSE_STAT_HEALTH"), "%s / %s" % [_number(state.health), _number(state.max_health)])
	for stat: String in PerkData.PLAYER_STATS:
		if stat == "max_health":
			continue
		var value := _player.stats.value(StringName(stat))
		var formatted := _number(value)
		match stat:
			"armor", "dodge_chance":
				formatted = _number(value * 100.0) + "%"
			"experience_multiplier":
				formatted = "×" + formatted
		_add_stat(tr("BUILD_VALUE_STAT_" + stat.to_upper()), formatted)


func _add_stat(title: String, value: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	var caption := _label(title, 30)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	var reading := _label(value, 30)
	reading.add_theme_color_override("font_color", Color("f6da82"))
	row.add_child(reading)
	_stats_rows.add_child(row)


func _refresh_abilities() -> void:
	for ability_id: StringName in _loadout.levels:
		var ability := _loadout.find(ability_id)
		var rank: int = _loadout.levels[ability_id]
		if ability == null or rank < 1 or rank > ability.levels.size() or ability.levels[rank - 1] == null:
			continue
		var stats := _perks.ability_stats(ability)
		var text := AbilityDescriptions.current_details(ability, rank, stats)
		_add_card(_ability_rows, text, ability.icon)
	if _ability_rows.get_child_count() == 0:
		_ability_rows.add_child(_label(tr("PAUSE_ABILITIES_EMPTY"), 30))


func _refresh_perks() -> void:
	for source: Dictionary in _perks.sources:
		var perk: PerkData = source.perk
		var slot: BuildingSlot = source.slot
		var title := tr("PAUSE_PERK_SANDBOX")
		var reason: String = source.reason
		if slot != null:
			title = "%s [%s]" % [tr(slot.building.display_name), slot.slot_id]
			if slot.runtime_destroyed:
				reason = "BUILD_STATE_DESTROYED"
			elif slot.runtime_state == BuildingSlot.InitialState.EMPTY:
				reason = "BUILD_STATE_EMPTY"
		if source.active and not source.in_range:
			reason = "PERK_OUT_OF_RANGE"
		var text := title + "\n" + ConstructionValues.perk_description(perk, source.value)
		var body := _add_card(_perk_rows, text, perk.icon)
		var status := _label(tr(reason), 26)
		status.add_theme_color_override("font_color", ACTIVE_COLOR if reason == "PERK_ACTIVE" else INACTIVE_COLOR)
		body.add_child(status)
	if _perks.sources.is_empty():
		_perk_rows.add_child(_label(tr("PERK_NONE"), 30))


func _add_card(rows: VBoxContainer, text: String, texture: Texture2D) -> VBoxContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = &"HudPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	if texture != null:
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(64, 64)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		icon.texture = texture
		row.add_child(icon)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var description := _label(text, 28)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(description)
	row.add_child(body)
	card.add_child(row)
	rows.add_child(card)
	return body


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override("font_size", font_size)
	label.text = text
	return label


func _number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	var digits := String.num(value, 2)
	return digits.replace(".", ",") if TranslationServer.get_locale().begins_with("ru") else digits
