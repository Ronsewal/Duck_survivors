extends "res://scripts/test_level.gd"
## Playable session presentation; simulation remains in the shared controllers.

const SandboxRuntime = preload("res://scripts/runtime/sandbox_runtime.gd")
const SandboxPanel = preload("res://ui/sandbox_panel.gd")

@export var sandbox_enabled: bool = false
@export var sandbox_options: Dictionary = {}

var session_status: Label
var health_status: Label
var warning_status: Label
var forecast_status: Label
var start_button: Button
var result_panel: ColorRect
var result_title: Label
var result_summary: Label
var debug_wave: SpinBox
var _warning_until: float = 0.0
var sandbox: SandboxRuntime
var _music: AudioStreamPlayer


func _enter_tree() -> void:
	if OS.is_debug_build() and sandbox_enabled and not SandboxRuntime.next_settings.is_empty():
		sandbox_options = SandboxRuntime.next_settings.duplicate()
		SandboxRuntime.next_settings.clear()
		map_scene = sandbox_options.get("map") as PackedScene
		sandbox_options.erase("map")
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
	if sandbox != null:
		sandbox.report.write_session("exit")
		SandboxRuntime.next_settings = sandbox_options.duplicate()
		SandboxRuntime.next_settings["map"] = map_scene
	super._restart()


func _notification(what: int) -> void:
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
		if phase == SessionController.Phase.DAY:
			_set_music(map.data.music)
		_refresh_session_ui())
	session.wave_started.connect(func(_wave: int, config: WaveData) -> void:
		_set_music(config.music if config.music != null else map.data.music))
	session.ended.connect(_show_result)
	scheduler.warning.connect(_show_warning)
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
	$HUD/Layout/Header/Row/Restart.hide()
	if sandbox != null:
		$HUD/Layout/Header/Row/Title.text = "Sandbox"
	elif map_scene == null:
		$HUD/Layout/Header/Row/Title.text = "CORE_MAP"
	else:
		$HUD/Layout/Header/Row/Title.text = map.data.display_name if not map.data.display_name.is_empty() else String(map.data.id)
	$HUD/Layout/Slots.offset_top = 550
	construction_ui.get_node("Status").hide()
	# Leave a separate row for the start action beneath the proximity panel.
	construction_ui.panel.offset_bottom = -150
	construction_ui.panel.offset_top = -700
	var info := PanelContainer.new()
	info.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	info.offset_top = 258
	info.offset_bottom = 460
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	info.add_child(rows)
	session_status = Label.new()
	health_status = Label.new()
	warning_status = Label.new()
	forecast_status = Label.new()
	for label: Label in [session_status, health_status, warning_status, forecast_status]:
		label.add_theme_font_size_override("font_size", 28)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(label)
	forecast_status.add_theme_font_size_override("font_size", 24)
	layout.add_child(info)
	start_button = _button("START_WAVE", _start_wave)
	start_button.name = "StartWave"
	start_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	start_button.offset_left = -440
	start_button.offset_right = -24
	start_button.offset_top = -132
	start_button.offset_bottom = -24
	start_button.add_theme_color_override("font_color", Color(1, 0.83, 0.35))
	start_button.add_theme_font_size_override("font_size", 44)
	layout.add_child(start_button)
	# Modals must receive input before the world and the start action.
	layout.move_child($HUD/Layout/LevelUp, -1)
	layout.move_child($HUD/Layout/Pause, -1)
	_build_result(layout)
	if sandbox != null:
		var panel := SandboxPanel.new()
		panel.configure(self, sandbox)
		layout.add_child(panel)
		$HUD/Layout/Header/Row.add_child(_button("Debug", panel.toggle))
	elif OS.is_debug_build():
		_build_debug()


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
	if session.start_wave():
		_refresh_session_ui()
	elif not scheduler.last_error.is_empty():
		warning_status.text = scheduler.last_error


func _process(_delta: float) -> void:
	if session_status != null:
		_refresh_session_ui()


func _refresh_session_ui() -> void:
	if session_status == null:
		return
	var phase_keys := ["SESSION_DAY", "SESSION_NIGHT", "SESSION_CLEANUP", "SESSION_COMPLETE", "SESSION_VICTORY", "HQ_DESTROYED"]
	var seconds := maxi(0, ceili(session.sequence.waves[session.wave - 1].spawn_duration - session.elapsed))
	session_status.text = tr("SESSION_STATUS") % [session.wave, session.sequence.waves.size(), tr(phase_keys[session.phase]), seconds]
	var headquarters: BuildingSlot
	for slot: BuildingSlot in construction.slots:
		if slot.building.is_headquarters():
			headquarters = slot
	health_status.text = tr("SESSION_HEALTH") % [ceili(player.state.health), ceili(player.state.max_health), ceili(headquarters.health.state.health), ceili(headquarters.health.state.max_health), construction.wallet.balance]
	start_button.visible = session.phase == SessionController.Phase.DAY
	start_button.disabled = get_tree().paused or player.life_state != PlayerController.LifeState.ALIVE
	forecast_status.visible = session.phase == SessionController.Phase.DAY
	forecast_status.text = tr("ECONOMY_FORECAST") % [construction.economy.forecast(), construction.economy.forecast_reward()]
	if session.phase == SessionController.Phase.DAY:
		var directions: Array[String] = []
		var boss_incoming := false
		for event: SpawnEvent in session.sequence.waves[session.wave - 1].events:
			var direction := _direction_name(event.spawn_group)
			if direction not in directions:
				directions.append(direction)
			boss_incoming = boss_incoming or event.templates().any(func(template: EnemyData) -> bool: return template is BossData)
		warning_status.text = tr("SESSION_PREPARE") + "\n" + tr("SESSION_DIRECTION") % ", ".join(directions)
		if boss_incoming:
			warning_status.text += " · " + tr("SESSION_BOSS_WARNING")
	elif Time.get_ticks_msec() / 1000.0 > _warning_until:
		warning_status.text = tr("SESSION_REMAINING") % [registry.living_count(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY), scheduler.queue.size()]
	if result_panel.visible:
		result_title.text = tr("SESSION_VICTORY" if session.phase == SessionController.Phase.VICTORY else "HQ_DESTROYED")
		result_summary.text = tr("SESSION_REPORT") % [session.wave, session.sequence.waves.size(), kills, experience.level, construction.wallet.balance]


func _show_warning(kind: StringName, details: Dictionary) -> void:
	_warning_until = Time.get_ticks_msec() / 1000.0 + 5
	warning_status.text = tr("SESSION_BOSS_WARNING") if kind == &"boss_arrived" or details.get("boss", false) else tr("SESSION_DIRECTION") % _direction_name(details.get("group", &""))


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


func _pause_changed(paused: bool) -> void:
	super._pause_changed(paused)
	if _session_ended():
		$HUD/Layout/Pause.hide()
