extends PanelContainer
## In-game debug commands and readings for the common Sandbox.

const SandboxReport = preload("res://scripts/runtime/sandbox_report.gd")

var level: Node2D
var sandbox: Node
var _rows: VBoxContainer
var _status: Label
var _meter: Label
var _enemy: OptionButton
var _health: SpinBox
var _previous_sample: int = 0
var _geometry: Node2D


func configure(session_level: Node2D, runtime: Node) -> void:
	level = session_level
	sandbox = runtime
	name = "SandboxCommands"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 20.0
	offset_top = 155.0
	offset_right = -20.0
	offset_bottom = -24.0
	process_mode = Node.PROCESS_MODE_ALWAYS
	var body := VBoxContainer.new()
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_status)
	_button(header, "Close", hide)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 12)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	_build_session()
	_build_enemies()
	_build_player()
	_build_base()
	_build_meter()
	hide()


func toggle() -> void:
	visible = not visible
	if visible:
		_update_meter()


func _row(heading: String) -> HFlowContainer:
	var label := Label.new()
	label.text = heading
	_rows.add_child(label)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	_rows.add_child(row)
	return row


func _button(row: Container, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 58
	button.add_theme_font_size_override("font_size", 25)
	button.pressed.connect(action)
	row.add_child(button)


func _picker(row: Container, values: Array) -> OptionButton:
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(220, 58)
	picker.clip_text = true
	picker.add_theme_font_size_override("font_size", 25)
	row.add_child(picker)
	for value: Variant in values:
		var label: String = value.resource_path.get_file().get_basename() if value is PackedScene else String(value.id)
		picker.add_item(label)
		picker.set_item_metadata(picker.item_count - 1, value)
	picker.disabled = values.is_empty()
	return picker


func _text_field(row: Container, hint: String, initial: String = "", width: float = 155.0) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = hint
	field.text = initial
	field.tooltip_text = hint
	field.custom_minimum_size = Vector2(width, 58)
	field.add_theme_font_size_override("font_size", 25)
	row.add_child(field)
	return field


func _number(row: Container, initial: float, low: float, high: float) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = low
	field.max_value = high
	field.value = initial
	field.custom_minimum_size = Vector2(125, 58)
	field.get_line_edit().add_theme_font_size_override("font_size", 25)
	row.add_child(field)
	return field


func _selected(picker: OptionButton) -> Variant:
	return picker.get_item_metadata(picker.selected) if picker.selected >= 0 else null


func _build_session() -> void:
	var row := _row("Map and session")
	var maps: Array[PackedScene] = []
	for directory: String in ["res://scenes/maps", "res://scenes/maps/campaign"]:
		for entry: String in ResourceLoader.list_directory(directory):
			if entry.ends_with(".tscn"):
				var map := load(directory.path_join(entry)) as PackedScene
				if map != null:
					maps.append(map)
	var map_picker := _picker(row, maps)
	_button(row, "Open map", func() -> void: sandbox.open_map(_selected(map_picker)))
	_button(row, "Restart", level._restart)
	_button(row, "Clear enemies", sandbox.clear_enemies)
	_button(row, "Finish wave", sandbox.finish_wave)
	row = _row("First wave, last wave and seed")
	var wave_count: int = level.session.sequence.waves.size()
	var first := _number(row, level.session.wave, 1, wave_count)
	var last := _number(row, level.session.last_wave, 1, wave_count)
	var seed_input := _text_field(row, "Seed", str(level.session_seed), 185)
	_button(row, "Apply range", func() -> void:
		var ok: bool = seed_input.text.is_valid_int() and sandbox.select_range(int(first.value), int(last.value), int(seed_input.text))
		_status.text = "Wave range and seed applied" if ok else "Choose an unsettled wave range during preparation and enter an integer seed"
	)
	_button(row, "Start wave", func() -> void:
		if level.session.start_wave():
			hide()
		else:
			_status.text = level.scheduler.last_error if not level.scheduler.last_error.is_empty() else "Cannot start during the current phase"
	)
	row = _row("Time scale")
	for scale: float in [0.5, 1.0, 2.0, 4.0]:
		_button(row, "%s×" % str(scale), _set_speed.bind(scale))


func _set_speed(value: float) -> void:
	sandbox.set_time_scale(value)
	_status.text = "Time scale %s×" % str(value)


func _build_enemies() -> void:
	var row := _row("Enemy type, count and optional world position")
	_enemy = _picker(row, sandbox.enemies)
	var count := _number(row, 1, 1, 500)
	var x := _text_field(row, "X")
	var y := _text_field(row, "Y")
	var spawn := func(dummy: bool) -> void:
		var template: EnemyData = _selected(_enemy)
		if template == sandbox.configured_enemy and sandbox.runtime_enemy != null:
			template = sandbox.runtime_enemy
		var point := Vector2.INF
		if x.text.is_valid_float() and y.text.is_valid_float():
			point = Vector2(float(x.text), float(y.text))
		var spawned: int = sandbox.spawn_enemies(template, int(count.value), point, dummy)
		_status.text = "Spawned %d / %d" % [spawned, count.value]
	_button(row, "Spawn", spawn.bind(false))
	_button(row, "Training target", spawn.bind(true))
	row = _row("Enemy max HP on next spawn")
	var template: EnemyData = _selected(_enemy)
	_health = _number(row, template.max_health if template != null else 1, 1, 10000000)
	_enemy.item_selected.connect(func(_index: int) -> void:
		var selected: EnemyData = _selected(_enemy)
		_health.value = sandbox.runtime_enemy.max_health if selected == sandbox.configured_enemy and sandbox.runtime_enemy != null else selected.max_health
	)
	_button(row, "Apply to Sandbox", func() -> void:
		var applied: bool = sandbox.edit_enemy_health(_selected(_enemy), _health.value)
		_status.text = "Max HP changed for newly spawned enemies" if applied else "Enemy max HP could not be applied"
	)
	_button(row, "Stage patch for editor", func() -> void:
		if _selected(_enemy) != sandbox.configured_enemy:
			_status.text = "Apply the selected enemy change before staging it"
			return
		var result: Error = sandbox.stage_enemy_health()
		_status.text = "Patch staged for editor confirmation" if result == OK else error_string(result)
	)


func _build_player() -> void:
	var row := _row("Player health, level, XP and invulnerability")
	var hp := _number(row, level.player.state.health, 1, 10000000)
	var rank := _number(row, level.experience.level, 1, 1000000)
	var xp := _number(row, 10, 1, 1000000)
	_button(row, "Set HP", func() -> void: sandbox.set_health(level.player.health, hp.value))
	_button(row, "Set level", func() -> void: sandbox.set_player_level(int(rank.value)))
	_button(row, "Add XP", func() -> void: level.experience.add_experience(xp.value))
	_button(row, "Ghost", level._debug_ghost)
	var invulnerable := CheckButton.new()
	invulnerable.text = "Player invulnerable"
	invulnerable.toggled.connect(func(on: bool) -> void:
		level.god_mode = on
		sandbox.set_invulnerable(level.player.health, on)
	)
	row.add_child(invulnerable)
	row = _row("Ability and rank (0 removes)")
	var ability := _picker(row, sandbox.library)
	var ability_rank := _number(row, 1, 0, 1000)
	var details := Label.new()
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var refresh := func() -> void:
		var selected := _selected(ability) as AbilityData
		if selected != null:
			ability_rank.max_value = selected.level_cap()
			var stats: StatBlock = level.perks.ability_stats(selected, selected.id == level.loadout.starting_id)
			details.text = AbilityDescriptions.current_details(selected, maxi(1, int(ability_rank.value)), stats)
	ability.item_selected.connect(func(_index: int) -> void: refresh.call())
	ability_rank.value_changed.connect(func(_value: float) -> void: refresh.call())
	_button(row, "Set ability rank", func() -> void:
		sandbox.set_ability_rank(_selected(ability), int(ability_rank.value))
		refresh.call()
	)
	_rows.add_child(details)
	refresh.call()
	row = _row("Perk")
	var perk := _picker(row, sandbox.perk_library)
	_button(row, "Grant", func() -> void: sandbox.set_perk(_selected(perk), true))
	_button(row, "Remove", func() -> void: sandbox.set_perk(_selected(perk), false))


func _build_base() -> void:
	var row := _row("Base")
	var coins := _number(row, level.construction.wallet.balance, 0, 1000000000)
	_button(row, "Set coins", func() -> void: level.construction.wallet.exchange(int(coins.value) - level.construction.wallet.balance))
	_button(row, "Restore base", level.construction.restore_buildings)
	var slot := OptionButton.new()
	row.add_child(slot)
	for building: BuildingSlot in level.construction.slots:
		slot.add_item(String(building.slot_id))
		slot.set_item_metadata(slot.item_count - 1, building)
		if building.building.is_headquarters():
			var hq_invulnerable := CheckButton.new()
			hq_invulnerable.text = "HQ invulnerable"
			hq_invulnerable.toggled.connect(func(on: bool) -> void: sandbox.set_invulnerable(building.health, on))
			row.add_child(hq_invulnerable)
	_button(row, "Build slot", func() -> void:
		var selected: BuildingSlot = _selected(slot)
		if selected != null and selected.runtime_state == BuildingSlot.InitialState.EMPTY:
			selected._construct(0)
	)
	var hp := _number(row, 100, 1, 10000000)
	_button(row, "Set slot HP", func() -> void:
		var selected: BuildingSlot = _selected(slot)
		if selected != null:
			sandbox.set_health(selected.health, hp.value)
	)
	var upgrades := _text_field(row, "Upgrade IDs, comma separated", "", 425)
	_button(row, "Set upgrades", func() -> void:
		var ids: Array[StringName] = []
		for id: String in upgrades.text.split(",", false):
			ids.append(StringName(id.strip_edges()))
		_status.text = "Upgrades set" if sandbox.set_building_upgrades(_selected(slot), ids) else "Select a built slot and valid upgrade IDs"
	)


func _build_meter() -> void:
	var row := _row("Damage meter and simulation")
	_button(row, "Reset meter", sandbox.report.reset_damage)
	_button(row, "Export CSV", func() -> void:
		var result: Error = sandbox.report.write_session()
		_status.text = ProjectSettings.globalize_path(sandbox.report.path) if result == OK else error_string(result)
	)
	var overlay := CheckButton.new()
	overlay.text = "Geometry and paths"
	overlay.toggled.connect(func(on: bool) -> void:
		level._set_debug_view(on)
		_geometry.visible = on
	)
	row.add_child(overlay)
	_geometry = Node2D.new()
	_geometry.z_index = 100
	_geometry.draw.connect(_draw_geometry)
	level.add_child(_geometry)
	_geometry.hide()
	_meter = Label.new()
	_meter.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meter.add_theme_font_size_override("font_size", 24)
	_rows.add_child(_meter)
	row = _row("Compare saved sessions")
	var first := OptionButton.new()
	var second := OptionButton.new()
	for picker: OptionButton in [first, second]:
		picker.clip_text = true
		picker.custom_minimum_size = Vector2(310, 58)
		row.add_child(picker)
	_button(row, "Refresh", _list_reports.bind(first, second))
	var comparison := Label.new()
	comparison.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(row, "Compare", _compare_reports.bind(first, second, comparison))
	_rows.add_child(comparison)
	_list_reports(first, second)


func _list_reports(first: OptionButton, second: OptionButton) -> void:
	var files := PackedStringArray()
	if DirAccess.dir_exists_absolute(SandboxReport.REPORT_DIR):
		files = DirAccess.get_files_at(SandboxReport.REPORT_DIR)
	files.reverse()
	for picker: OptionButton in [first, second]:
		picker.clear()
		for file: String in files:
			if file.ends_with(".csv"):
				picker.add_item(file.trim_suffix(".csv"))
				picker.set_item_metadata(picker.item_count - 1, SandboxReport.REPORT_DIR.path_join(file))
	if second.item_count > 1:
		second.select(1)


func _compare_reports(first: OptionButton, second: OptionButton, output: Label) -> void:
	if first.selected < 0 or second.selected < 0:
		output.text = "Export two sessions to compare their metrics"
		return
	var left := SandboxReport.read_session(_selected(first))
	var right := SandboxReport.read_session(_selected(second))
	if left.is_empty() or right.is_empty():
		output.text = "Both reports need a session summary"
		return
	var lines := PackedStringArray(["First / second / change from first to second"])
	for name: String in ["game_seconds", "killed", "player_dps", "building_dps", "xp_collected", "end_balance", "peak_enemies"]:
		lines.append("%s · %s / %s / %+.2f" % [name.replace("_", " "), left[name], right[name], float(right[name]) - float(left[name])])
	output.text = "\n".join(lines)


func _process(_delta: float) -> void:
	if _geometry.visible:
		_geometry.queue_redraw()
	if visible and Time.get_ticks_msec() - _previous_sample >= 250:
		_previous_sample = Time.get_ticks_msec()
		_update_meter()


func _update_meter() -> void:
	var seconds: float = sandbox.report.damage_elapsed()
	var lines := PackedStringArray([
		"Wave %d · queue %d · enemies %d · projectiles %d" % [level.session.wave, level.scheduler.queue.size(), level.registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY), level.projectiles.get_child_count()],
		"%d FPS · %.2f ms process time · %.2f game seconds since reset" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000, seconds],
		"Theoretical direct player DPS %.2f (stationary target, all hits land)" % sandbox.report.theoretical_dps(),
	])
	for source: String in sandbox.report.live_damage:
		var damage: float = sandbox.report.live_damage[source]
		lines.append("%s · %.2f damage · %.2f DPS" % [source, damage, damage / seconds if seconds > 0.0 else 0.0])
	for source: String in sandbox.report.ability_samples:
		var sample: Vector2i = sandbox.report.ability_samples[source]
		lines.append("%s · %d/%d · %.2f per sample" % [source, sample.x, sample.y, float(sample.x) / sample.y])
	for weapon: AutoWeapon in level.weapons.values():
		if weapon.enabled:
			lines.append("%s · cooldown %.2f s" % [weapon.ability.id, weapon.cooldown_remaining])
	lines.append("Perk sources\n" + level.perks.source_text())
	_meter.text = "\n".join(lines)


func _draw_geometry() -> void:
	for region: SpawnRegion in level.map.find_children("*", "SpawnRegion", true, false):
		var color := Color("df93ee")
		if region.shape == SpawnRegion.Shape.POINT:
			_geometry.draw_circle(_geometry.to_local(region.global_position), 8.0, color)
			continue
		var points := PackedVector2Array()
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
			points.append(_geometry.to_local(region.to_global(region.size * corner / 2.0)))
		_geometry.draw_polyline(points, color, 2.0, true)
	for weapon: AutoWeapon in level.weapons.values():
		if weapon.enabled:
			var start := _geometry.to_local(weapon.owner_health.global_position)
			var values := weapon.current_values()
			if weapon.ability.delivery == AbilityData.Delivery.ORBIT:
				_geometry.draw_arc(start, weapon.owner_stats.resolve(&"area", values.orbit_radius), 0.0, TAU, 64, Color.YELLOW, 1.0)
				if values.orbit_outer_radius > 0.0:
					_geometry.draw_arc(start, weapon.owner_stats.resolve(&"area", values.orbit_outer_radius), 0.0, TAU, 64, Color.LIGHT_BLUE, 1.0)
				if is_instance_valid(weapon.orbit):
					for point: Vector2 in weapon.orbit._points:
						_geometry.draw_arc(start + point, values.blade_radius, 0.0, TAU, 24, Color.YELLOW, 1.0)
			elif weapon.ability.targeting != AbilityData.Targeting.SELF:
				var radius := weapon.search_range(values)
				_geometry.draw_arc(start, radius, 0.0, TAU, 64, Color.YELLOW, 1.0)
				_geometry.draw_line(start, start + weapon.last_aim_direction * radius, Color.YELLOW, 1.0)
	for enemy: EnemyController in level.map.find_children("*", "EnemyController", true, false):
		var point := _geometry.to_local(enemy.global_position)
		_geometry.draw_arc(point, enemy.data.collision_radius, 0.0, TAU, 24, Color.ORANGE, 1.0)
		_geometry.draw_arc(point, enemy.data.hitbox_radius, 0.0, TAU, 24, Color.CYAN, 1.0)
		var attack := enemy.attack_controller.attack_data()
		_geometry.draw_arc(point, attack.reach_from_center(enemy.data.collision_radius), 0.0, TAU, 48, Color.CORAL, 1.0)
