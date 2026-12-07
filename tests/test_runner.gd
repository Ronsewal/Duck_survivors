extends SceneTree
## Dependency-free runner. Always return a nonzero code on a failed check.

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures += 1
		print("FAIL: ", description)


func _run() -> void:
	var settings_path := "user://test_runner_settings_%d.json" % OS.get_process_id()
	LocaleSettings.initialize(self, settings_path)
	check(ProjectSettings.get_setting("rendering/renderer/rendering_method") == "gl_compatibility", "Compatibility renderer")
	check(ProjectSettings.get_setting("display/window/size/viewport_width") == 1080, "Portrait width")
	check(ProjectSettings.get_setting("display/window/size/viewport_height") == 1920, "Portrait height")
	check(ProjectSettings.get_setting("display/window/handheld/orientation") == 1, "Portrait orientation")
	var expected_keys: Dictionary = {
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN],
	}
	for action: String in expected_keys:
		var actual_keys: Array[int] = []
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				actual_keys.append(event.physical_keycode)
		for key: int in expected_keys[action]:
			check(actual_keys.has(key), "%s physical key %s" % [action, key])
	var packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	check(packed != null, "Main scene loads")
	if packed != null:
		var main: Control = packed.instantiate() as Control
		root.add_child(main)
		await process_frame
		check(main.theme != null, "Shared theme loads")
		check(TranslationServer.get_locale().begins_with("ru"), "Russian is the default locale")
		check(main.tr("BOOTSTRAP_STATUS") == "Проект инициализирован", "Russian translation loads")
		main.get_node("%MenuButton").pressed.emit()
		main.get_node("Margin/Content/SettingsButton").pressed.emit()
		var settings_panel: Control = main.get_node("Settings")
		settings_panel.get_node("%English").pressed.emit()
		check(main.tr("BOOTSTRAP_STATUS") == "Project initialized", "Language button switches to English")
		var output: Array = []
		var exit_code := OS.execute(OS.get_executable_path(), [
			"--headless", "--path", ProjectSettings.globalize_path("res://"), "--script",
			"res://tests/fixtures/settings_restart.gd", "--", settings_path,
		], output, true)
		check(exit_code == 0 and "SETTINGS RESTORED" in str(output), "A fresh game process opens the menu with the saved language")
		settings_panel.get_node("%Russian").pressed.emit()
		check(main.tr("QUIT_BUTTON") == "Выйти", "Language button switches back to Russian")
		root.go_back_requested.emit()
		check(not settings_panel.visible and main.get_node("Margin").visible, "System Back returns from settings to the main menu")
		main.queue_free()
		await process_frame
	var presets := ConfigFile.new()
	check(presets.load("res://export_presets.cfg") == OK, "Export presets load")
	for section: String in ["preset.0.options", "preset.1.options"]:
		check(presets.get_value(section, "architectures/arm64-v8a", false), "%s supports arm64" % section)
		check(not presets.get_value(section, "permissions/internet", true), "%s has no Internet permission" % section)
	await preload("res://tests/core_suite.gd").run(self, check)
	await preload("res://tests/combat_suite.gd").run(self, check)
	await preload("res://tests/ai_suite.gd").run(self, check)
	await preload("res://tests/distraction_suite.gd").run(self, check)
	await preload("res://tests/enemy_attack_suite.gd").run(self, check)
	await preload("res://tests/special_enemy_attack_suite.gd").run(self, check)
	await preload("res://tests/enemy_visual_suite.gd").run(self, check)
	await preload("res://tests/ghost_suite.gd").run(self, check)
	await preload("res://tests/weapon_suite.gd").run(self, check)
	await preload("res://tests/starting_weapon_suite.gd").run(self, check)
	await preload("res://tests/progression_suite.gd").run(self, check)
	await preload("res://tests/ability_suite.gd").run(self, check)
	await preload("res://tests/targeting_suite.gd").run(self, check)
	await preload("res://tests/delivery_suite.gd").run(self, check)
	await preload("res://tests/status_effect_suite.gd").run(self, check)
	await preload("res://tests/level_up_suite.gd").run(self, check)
	await preload("res://tests/pause_navigation_suite.gd").run(self, check)
	preload("res://tests/campaign_profile_suite.gd").run(self, check)
	await preload("res://tests/campaign_navigation_suite.gd").run(self, check)
	await preload("res://tests/tutorial_hints_suite.gd").run(self, check)
	await preload("res://tests/ui_feedback_suite.gd").run(self, check)
	preload("res://tests/settings_suite.gd").run(self, check)
	await preload("res://tests/ability_stats_suite.gd").run(self, check)
	await preload("res://tests/construction_suite.gd").run(self, check)
	await preload("res://tests/construction_transition_suite.gd").run(self, check)
	await preload("res://tests/building_modules_suite.gd").run(self, check)
	await preload("res://tests/barracks_suite.gd").run(self, check)
	await preload("res://tests/defense_suite.gd").run(self, check)
	await preload("res://tests/upgrade_suite.gd").run(self, check)
	await preload("res://tests/perk_suite.gd").run(self, check)
	await preload("res://tests/economy_suite.gd").run(self, check)
	await preload("res://tests/evolution_suite.gd").run(self, check)
	await preload("res://tests/evolution_runtime_suite.gd").run(self, check)
	await preload("res://tests/ability_evolutions_suite.gd").run(self, check)
	await preload("res://tests/session_suite.gd").run(self, check)
	await preload("res://tests/session_report_suite.gd").run(self, check)
	await preload("res://tests/spawn_suite.gd").run(self, check)
	await preload("res://tests/boss_suite.gd").run(self, check)
	await preload("res://tests/spawn_variation_suite.gd").run(self, check)
	await preload("res://tests/conditional_spawn_suite.gd").run(self, check)
	await preload("res://tests/combat_presentation_suite.gd").run(self, check)
	await preload("res://tests/floating_joystick_suite.gd").run(self, check)
	preload("res://tests/hud_safe_area_suite.gd").new().run(self, check)
	await preload("res://tests/core_session_suite.gd").run(self, check)
	await preload("res://tests/resource_library_suite.gd").run(self, check)
	await preload("res://tests/map_copy_suite.gd").run(self, check)
	await preload("res://tests/level_validation_suite.gd").run(self, check)
	await preload("res://tests/balance_csv_suite.gd").run(self, check)
	await preload("res://tests/designer_patch_suite.gd").run(self, check)
	await preload("res://tests/combat_editors_suite.gd").run(self, check)
	await preload("res://tests/sandbox_suite.gd").run(self, check)
	await preload("res://tests/wave_analysis_suite.gd").run(self, check)
	await preload("res://tests/economy_simulation_suite.gd").run(self, check)
	preload("res://tests/art_pipeline_suite.gd").run(self, check)
	if "--force-failure" in OS.get_cmdline_user_args():
		check(false, "Intentional failure verifies the runner exit code")
	print("RESULT: %d checks, %d failures" % [checks, failures])
	if FileAccess.file_exists(settings_path):
		DirAccess.remove_absolute(settings_path)
	quit(1 if failures > 0 else 0)
