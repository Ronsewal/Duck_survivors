extends "res://scripts/test_level.gd"
## Playable session presentation; simulation remains in the shared controllers.

const SandboxRuntime = preload("res://scripts/runtime/sandbox_runtime.gd")
const SandboxPanel = preload("res://ui/sandbox_panel.gd")

@export var sandbox_enabled: bool = false
@export var sandbox_options: Dictionary = {}
var campaign: Array[CampaignMap] = []
var campaign_index: int = -1
var _weapon_picker: StartingWeaponPicker

const HudSafeArea = preload("res://ui/hud_safe_area.gd")
const WavePreview = preload("res://scripts/runtime/wave_preview.gd")
const PHASE_KEYS := ["SESSION_DAY", "SESSION_NIGHT", "SESSION_CLEANUP", "SESSION_COMPLETE", "SESSION_VICTORY", "HQ_DESTROYED"]

@onready var session_status: Label = $HUD/Layout/Info/Readouts/Phase
@onready var health_status: Label = $HUD/Layout/Info/Readouts/Headquarters
@onready var integrity: ProgressBar = $HUD/Layout/Info/Readouts/Integrity
@onready var warning_status: Label = $HUD/Layout/Info/Readouts/Warning
@onready var forecast_status: Label = $HUD/Layout/Info/Readouts/Forecast
@onready var preview_status: Label = $HUD/Layout/Info/Readouts/Preview
@onready var coins_button: Button = $HUD/Layout/Header/Row/Coins
@onready var start_button: Button = $HUD/Layout/StartWave
@onready var threats = $HUD/Layout/Threats
var _headquarters: BuildingSlot
var _spawn_regions: Array[SpawnRegion] = []
var _warning_seconds := 0.0
var _boss_warning := false
var _warning_groups: Array[StringName] = []
var _hit_tween: Tween
var result_panel: ColorRect
var result_title: Label
var result_summary: Label
var debug_wave: SpinBox
var sandbox: SandboxRuntime
var _music: AudioStreamPlayer


func _enter_tree() -> void:
	if OS.is_debug_build() and sandbox_enabled and not SandboxRuntime.next_settings.is_empty():
		sandbox_options = SandboxRuntime.next_settings.duplicate()
		SandboxRuntime.next_settings.clear()
		map_scene = sandbox_options.get("map") as PackedScene
		sandbox_options.erase("map")
		var preview := sandbox_options.get("ability") as AbilityData
		if preview != null and not preview.armory_affix.is_empty():
			starting_weapon_override = preview
	super._enter_tree()
	if not OS.is_debug_build() or not sandbox_enabled:
		return
	SandboxRuntime.prepare_map(get_node_or_null("Map") as LevelMap, sandbox_options)
	debug_free_combat = not sandbox_options.has("wave_first") and not sandbox_options.has("sequence")
	session_first_wave = int(sandbox_options.get("wave_first", 1))
	session_last_wave = int(sandbox_options.get("wave_last", 0))
	spawn_seed_override = sandbox_options.get("seed")
	if spawn_seed_override != null:
		session_seed = int(spawn_seed_override)
	seed(session_seed)
	var offered: Array[AbilityData] = SandboxRuntime.build_library(sandbox_options)
	for ability: AbilityData in offered:
		for index: int in range(sandbox_abilities.size() - 1, -1, -1):
			if sandbox_abilities[index].id == ability.id:
				sandbox_abilities.remove_at(index)
		sandbox_abilities.append(ability)


func _exit_tree() -> void:
	if OS.is_debug_build() and sandbox_enabled:
		Engine.time_scale = 1.0
		randomize()


func _open_menu() -> void:
	if sandbox != null:
		sandbox.report.write_session("exit")
	super._open_menu()


func _restart() -> void:
	if campaign_index >= 0:
		CampaignMap.launch(get_tree(), campaign, campaign_index, starting_weapon_override)
		return
	if sandbox != null:
		sandbox.report.write_session("exit")
		SandboxRuntime.next_settings = sandbox_options.duplicate()
		SandboxRuntime.next_settings["map"] = map_scene
	super._restart()


func _next_map() -> void:
	if session.phase != SessionController.Phase.VICTORY or campaign_index < 0 or campaign_index + 1 >= campaign.size() or is_instance_valid(_weapon_picker):
		return
	_weapon_picker = StartingWeaponPicker.new()
	_weapon_picker.picked.connect(func(starter: AbilityData) -> void: CampaignMap.launch(get_tree(), campaign, campaign_index + 1, starter), CONNECT_ONE_SHOT)
	_weapon_picker.cancelled.connect(_close_weapon_picker)
	result_panel.hide()
	$HUD/Layout.add_child(_weapon_picker)


func _close_weapon_picker() -> void:
	_weapon_picker.hide()
	_weapon_picker.queue_free()
	_weapon_picker = null
	result_panel.show()
	var next := result_panel.get_node_or_null("%Next") as Button
	if next != null:
		next.grab_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and _headquarters != null:
		_refresh_session_ui()
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and _headquarters != null:
		_apply_safe_area.call_deferred()
	if what == NOTIFICATION_WM_CLOSE_REQUEST and sandbox != null:
		sandbox.report.write_session("exit")


func _ready() -> void:
	super._ready()
	if session == null:
		return
	if OS.is_debug_build() and sandbox_enabled:
		sandbox = SandboxRuntime.new()
		sandbox.name = "SandboxRuntime"
		add_child(sandbox)
		sandbox.configure(self, sandbox_options)
	_music = AudioStreamPlayer.new()
	_music.name = "LevelMusic"
	add_child(_music)
	_set_music(map.data.music)
	_build_session_ui()
	session.phase_changed.connect(func(phase: SessionController.Phase) -> void:
		_warning_groups.clear()
		_boss_warning = false
		_warning_seconds = 0
		threats.clear()
		coins_button.set_pressed_no_signal(false)
		if phase == SessionController.Phase.DAY:
			_set_music(map.data.music)
		_refresh_session_ui())
	session.wave_started.connect(func(_wave: int, config: WaveData) -> void:
		_set_music(config.music if config.music != null else map.data.music))
	session.ended.connect(_show_result)
	scheduler.warning.connect(_show_warning)
	scheduler.spawned.connect(_mark_spawn)
	construction.wallet.changed.connect(_refresh_wallet)
	_refresh_session_ui()
	if sandbox != null:
		sandbox.spawn_initial.call_deferred()


func _set_music(track: AudioStream) -> void:
	if _music.stream == track:
		return
	_music.stop()
	_music.stream = track
	if track != null:
		_music.play()


func _button(label: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(0, 104)
	button.pressed.connect(callback)
	return button


func _build_session_ui() -> void:
	var layout: Control = $HUD/Layout
	$HUD/Layout/Footer.hide()
	if sandbox != null:
		%Title.text = "Sandbox"
	elif map_scene == null:
		%Title.text = "CORE_MAP"
	else:
		%Title.text = map.data.display_name if not map.data.display_name.is_empty() else String(map.data.id)
	construction_ui.get_node("Status").hide()
	_spawn_regions.assign(map.find_children("*", "SpawnRegion", true, false))
	for slot: BuildingSlot in construction.slots:
		if slot.building.is_headquarters():
			_headquarters = slot
			break
	_headquarters.health.health_changed.connect(_update_integrity)
	_headquarters.health.damaged.connect(_flash_integrity)
	start_button.pressed.connect(_start_wave)
	coins_button.toggled.connect(func(_open: bool) -> void: _refresh_wallet())
	var pulse := start_button.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	pulse.tween_property(start_button, "self_modulate", Color(1, 0.91, 0.80), 1.2)
	pulse.tween_property(start_button, "self_modulate", Color.WHITE, 1.2)
	_build_result(layout)
	if sandbox != null:
		var panel := SandboxPanel.new()
		panel.configure(self, sandbox)
		layout.add_child(panel)
		$HUD/Layout/Header/Row.add_child(_button("Debug", panel.toggle))
	elif OS.is_debug_build():
		_build_debug()
	get_window().size_changed.connect(_apply_safe_area)
	$HUD/Layout/Header.resized.connect(_position_readouts)
	$HUD/Layout/Info.minimum_size_changed.connect(_position_readouts)
	$HUD/Layout/Info.resized.connect(_position_field_controls)
	_apply_safe_area()


func _apply_safe_area() -> void:
	_layout_hud(HudSafeArea.get_safe_rect(get_window()), HudSafeArea.get_minimum_touch_size(get_window()))


func _layout_hud(safe: Rect2, minimum: Vector2) -> void:
	var layout: Control = $HUD/Layout
	var viewport_rect := get_window().get_visible_rect()
	layout.offset_left = safe.position.x - viewport_rect.position.x
	layout.offset_top = safe.position.y - viewport_rect.position.y
	layout.offset_right = safe.end.x - viewport_rect.end.x
	layout.offset_bottom = safe.end.y - viewport_rect.end.y
	for button: BaseButton in layout.find_children("*", "BaseButton", true, false):
		if not button.has_meta(&"hud_base_minimum"):
			button.set_meta(&"hud_base_minimum", button.custom_minimum_size)
		var base: Vector2 = button.get_meta(&"hud_base_minimum")
		button.custom_minimum_size = base.max(minimum)
	construction_ui.minimum_touch_size = minimum
	# The panel's own bottom anchor now leaves the start action a separate row.
	construction_ui.offset_bottom = -maxf(152.0, minimum.y + 48.0)
	_position_readouts()


func _position_readouts() -> void:
	var header: Control = $HUD/Layout/Header
	var info: Control = $HUD/Layout/Info
	info.offset_top = header.size.y + 8
	info.offset_bottom = info.offset_top
	_position_field_controls()


func _position_field_controls() -> void:
	var info: Control = $HUD/Layout/Info
	var top := info.position.y + info.size.y + 8
	threats.offset_top = top
	$HUD/Layout/Slots.offset_top = maxf(432, top + 12)


func _build_result(layout: Control) -> void:
	result_panel = ColorRect.new()
	result_panel.name = "Result"
	result_panel.color = Color(0.015, 0.04, 0.03, 0.95)
	result_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result_panel.hide()
	layout.add_child(result_panel)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result_panel.add_child(center)
	var content := VBoxContainer.new()
	content.custom_minimum_size.x = 820
	content.add_theme_constant_override("separation", 32)
	center.add_child(content)
	result_title = Label.new()
	result_title.add_theme_font_size_override("font_size", 54)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(result_title)
	result_summary = Label.new()
	result_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(result_summary)
	content.add_child(_button("RESTART_BUTTON", _restart))
	content.add_child(_button("MENU_BUTTON", _open_menu))


func _build_debug() -> void:
	var content: VBoxContainer = $HUD/Layout/Pause/Center/Panel/Content
	var row := HBoxContainer.new()
	debug_wave = SpinBox.new()
	debug_wave.min_value = 1
	debug_wave.max_value = session.last_wave
	debug_wave.custom_minimum_size = Vector2(180, 104)
	row.add_child(debug_wave)
	row.add_child(_button("DEBUG_SELECT_WAVE", _debug_select_wave))
	content.add_child(row)
	var tools := HBoxContainer.new()
	tools.add_child(_button("TEST_COINS", _debug_coins))
	tools.add_child(_button("XP +10", func() -> void:
		if OS.is_debug_build() and not _session_ended():
			experience.add_experience(10)
	))
	content.add_child(tools)
	var god := CheckButton.new()
	god.text = "INVULNERABLE"
	god.custom_minimum_size.y = 104
	god.toggled.connect(_set_god_mode)
	content.add_child(god)
	var language := _button("LANGUAGE_BUTTON", func() -> void:
		TranslationServer.set_locale("en" if TranslationServer.get_locale().begins_with("ru") else "ru")
	)
	content.add_child(language)


func _debug_select_wave() -> void:
	if not OS.is_debug_build() or session.phase != SessionController.Phase.DAY:
		return
	session.wave = int(debug_wave.value)
	construction.set_wave(session.wave)
	_refresh_session_ui()


func _start_wave() -> void:
	if session.phase == SessionController.Phase.DAY and not session.start_wave() and not scheduler.last_error.is_empty():
		warning_status.text = scheduler.last_error
		warning_status.show()


func _process(delta: float) -> void:
	if _headquarters == null:
		return
	_warning_seconds = maxf(0, _warning_seconds - delta)
	if session.phase != SessionController.Phase.DAY and _warning_seconds <= 0 and (not _warning_groups.is_empty() or _boss_warning):
		_warning_groups.clear()
		_boss_warning = false
		_refresh_warning()


func _update_metrics() -> void:
	super._update_metrics()
	if _headquarters != null:
		_refresh_clock()
		if session.phase in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP]:
			_refresh_warning()


func _update_experience() -> void:
	player.state.level = experience.level
	%Experience.text = tr("HUD_XP") % [experience.level, String.num(experience.current_xp, 1).trim_suffix(".0"), experience.next_threshold()]
	%ExperienceBar.max_value = experience.next_threshold()
	%ExperienceBar.value = experience.current_xp


func _refresh_clock() -> void:
	var phase_text := tr(PHASE_KEYS[session.phase])
	if session.phase == SessionController.Phase.NIGHT:
		var remaining := maxi(0, ceili(session.sequence.waves[session.wave - 1].spawn_duration - session.elapsed))
		@warning_ignore("integer_division")
		phase_text += "  %d:%02d" % [remaining / 60, remaining % 60]
	session_status.text = tr("HUD_WAVE") % [session.wave, session.sequence.waves.size(), phase_text]


func _update_integrity(current: float, maximum: float) -> void:
	health_status.text = tr("HUD_HEADQUARTERS") % [ceili(current), ceili(maximum)]
	integrity.max_value = maximum
	integrity.value = current


func _flash_integrity(_event: DamageEvent, amount: float, _critical: bool) -> void:
	if amount <= 0:
		return
	if _hit_tween != null:
		_hit_tween.kill()
	integrity.modulate = Color(1, 0.27, 0.21)
	_hit_tween = create_tween()
	_hit_tween.tween_property(integrity, "modulate", Color.WHITE, 0.55)


func _refresh_wallet() -> void:
	coins_button.text = tr("COINS_BALANCE") % construction.wallet.balance
	forecast_status.visible = coins_button.button_pressed
	if forecast_status.visible:
		forecast_status.text = tr("ECONOMY_FORECAST") % [construction.economy.forecast(), construction.economy.forecast_reward()]


func _refresh_preview() -> void:
	var wave: WaveData = session.sequence.waves[session.wave - 1]
	var summary := WavePreview.summarize(wave)
	var entries := PackedStringArray()
	var has_boss := false
	for row: Dictionary in summary.rows:
		var count: Vector2i = row.count
		var enemy: EnemyData = row.enemy
		var number := str(count.x) if count.x == count.y else "%d–%d" % [count.x, count.y]
		var title := enemy.display_name if not enemy.display_name.is_empty() else String(enemy.id)
		entries.append("%s ×%s" % [tr(title), number])
		has_boss = has_boss or enemy is BossData
	preview_status.text = tr("HUD_ENEMIES") % " · ".join(entries)
	preview_status.visible = not entries.is_empty() and session.phase == SessionController.Phase.DAY
	if session.phase == SessionController.Phase.DAY:
		_boss_warning = has_boss
		_warning_groups.clear()
		threats.clear()
		for event: SpawnEvent in wave.events:
			if event.spawn_group not in _warning_groups:
				_warning_groups.append(event.spawn_group)
		for region: SpawnRegion in _spawn_regions:
			if region.spawn_group in _warning_groups:
				threats.warn(region.region_id, region.global_position, INF)


func _refresh_session_ui() -> void:
	if _headquarters == null:
		return
	_refresh_clock()
	_update_integrity(_headquarters.health.state.health, _headquarters.health.state.max_health)
	_refresh_wallet()
	start_button.visible = session.phase == SessionController.Phase.DAY
	_sync_start_availability()
	if start_button.visible:
		_refresh_preview()
	else:
		preview_status.hide()
	_refresh_warning()
	if result_panel.visible:
		result_title.text = tr("SESSION_VICTORY" if session.phase == SessionController.Phase.VICTORY else "HQ_DESTROYED")
		result_summary.text = tr("SESSION_REPORT") % [session.wave, session.sequence.waves.size(), kills, experience.level, construction.wallet.balance]


func _show_warning(kind: StringName, details: Dictionary) -> void:
	var group: StringName = details.get("group", &"")
	if not group.is_empty() and group not in _warning_groups:
		_warning_groups.append(group)
	if kind == &"direction":
		for region: SpawnRegion in _spawn_regions:
			if region.spawn_group == group:
				threats.warn(region.region_id, region.global_position)
	_boss_warning = _boss_warning or kind == &"boss_arrived" or details.get("boss", false)
	_warning_seconds = 5.0
	_refresh_warning()


func _mark_spawn(enemy: EnemyController, source: Dictionary) -> void:
	threats.warn(source.group, enemy.global_position)


func _refresh_warning() -> void:
	var directions := PackedStringArray()
	for group: StringName in _warning_groups:
		directions.append(_direction_name(group))
	if _boss_warning:
		warning_status.text = tr("SESSION_BOSS_WARNING")
	elif not directions.is_empty():
		warning_status.text = tr("SESSION_DIRECTION") % ", ".join(directions)
	elif session.phase in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP]:
		warning_status.text = tr("SESSION_REMAINING") % [registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY), scheduler.queue.size()]
	else:
		warning_status.text = ""
	warning_status.visible = not warning_status.text.is_empty()


func _direction_name(group: StringName) -> String:
	var key := "DIRECTION_" + String(group).to_upper()
	var translated := tr(key)
	return String(group) if translated == key else translated


func _show_result(_victory: bool) -> void:
	result_panel.show()
	$HUD/Layout/Pause.hide()
	$HUD/Layout/Header/Row/Pause.disabled = true
	_refresh_session_ui()


func _request_pause() -> void:
	if not _session_ended():
		super._request_pause()


func _sync_start_availability() -> void:
	start_button.disabled = get_tree().paused or player.life_state != PlayerController.LifeState.ALIVE


func _player_life_changed(ghost: bool) -> void:
	super._player_life_changed(ghost)
	_sync_start_availability()


func _pause_changed(paused: bool) -> void:
	super._pause_changed(paused)
	_sync_start_availability()
	if _session_ended():
		$HUD/Layout/Pause.hide()
