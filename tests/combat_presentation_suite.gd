extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var settings_path := "user://combat_display_test_%d.cfg" % OS.get_process_id()
	var main_scene := preload("res://scenes/main.tscn")
	var main := main_scene.instantiate()
	var menu_toggle := main.get_node("Margin/Content/DamageNumbers") as CheckButton
	menu_toggle.set("settings_path", settings_path)
	tree.root.add_child(main)
	check.call(menu_toggle.button_pressed, "Damage numbers start enabled without a saved preference")
	check.call(TranslationServer.get_translation_object("ru").get_message(menu_toggle.text) == "Показывать цифры урона", "Damage toggle has Russian interface text")
	check.call(TranslationServer.get_translation_object("en").get_message(menu_toggle.text) == "Show damage numbers", "Damage toggle has English interface text")
	menu_toggle.button_pressed = false
	main.free()

	var level := preload("res://scenes/core_level.tscn").instantiate()
	var pause_toggle := level.get_node("HUD/Layout/Pause/Center/Panel/Content/DamageNumbers") as CheckButton
	pause_toggle.set("settings_path", settings_path)
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	check.call(not pause_toggle.button_pressed, "A new playable level loads the setting saved in the main menu")
	var numbers := level.get_node("DamageNumbers") as Node2D
	var walker_data := preload("res://data/enemies/walker.tres").duplicate() as EnemyData
	walker_data.armor = 0.5
	var normal: EnemyController = level.spawn_enemy(walker_data, level.player.position + Vector2(30, 0))
	if normal == null:
		check.call(false, "Damage presentation fixture spawns a normal enemy")
		level.free()
		DirAccess.remove_absolute(settings_path)
		return
	normal.simulation_enabled = false
	var elite_data := walker_data.duplicate() as EnemyData
	elite_data.elite = true
	var elite: EnemyController = level.spawn_enemy(elite_data, level.player.position + Vector2(60, 0))
	var boss: EnemyController = level.spawn_enemy(preload("res://data/enemies/boss.tres"), level.player.position + Vector2(90, 0))
	check.call(elite != null and boss != null, "Health bar fixtures spawn an elite and a boss")
	if elite != null and boss != null:
		check.call(not normal.shows_health_bar() and elite.shows_health_bar() and boss.shows_health_bar(), "Default enemy HP bars appear only for elites and bosses")
		level._set_debug_view(true)
		check.call(normal.shows_health_bar(), "Debug geometry can display HP for regular enemies")
		level._set_debug_view(false)
		normal.health.receive(DamageEvent.new(4, HealthComponent.Team.ALLY))
		check.call(numbers.get_child_count() == 0 and elite.shows_health_bar() and boss.shows_health_bar(), "Disabling numbers leaves elite and boss HP bars visible")
		elite.free()
		boss.free()

	var pause_button := level.get_node("HUD/Layout/Header/Row/Pause") as Button
	pause_button.pressed.emit()
	check.call(tree.paused and pause_toggle.is_visible_in_tree() and pause_toggle.can_process(), "Damage numbers can be toggled during the gameplay pause")
	pause_toggle.button_pressed = true
	level.pause_controller.resume_manual()
	normal.health.receive(DamageEvent.new(0, HealthComponent.Team.ALLY))
	check.call(numbers.get_child_count() == 0, "Zero damage does not show a number")
	var actual := normal.health.receive(DamageEvent.new(7, HealthComponent.Team.ALLY))
	var number := numbers.get_child(0) as DamageNumber if numbers.get_child_count() > 0 else null
	check.call(number != null and actual == 3.5 and number.amount == actual, "Re-enabling shows actual health lost after armor")
	pause_button.pressed.emit()
	pause_toggle.button_pressed = false
	await tree.process_frame
	check.call(numbers.get_child_count() == 0, "Turning off numbers clears labels that were already visible")
	pause_toggle.button_pressed = true
	level.pause_controller.resume_manual()
	var remaining := normal.health.state.health
	normal.health.receive(DamageEvent.new(100000, HealthComponent.Team.ALLY))
	await tree.process_frame
	number = numbers.get_child(0) as DamageNumber if numbers.get_child_count() > 0 else null
	check.call(not is_instance_valid(normal) and number != null and number.amount == remaining, "Lethal hits keep their capped damage number after the enemy is removed")
	if number != null:
		pause_button.pressed.emit()
		var paused_at := number.position
		await tree.create_timer(0.05).timeout
		check.call(number.position == paused_at, "Visible damage numbers freeze on pause")
		level.pause_controller.resume_manual()
		await tree.create_timer(DamageNumber.LIFETIME + 0.05).timeout
		check.call(numbers.get_child_count() == 0, "Visible damage numbers clean themselves up in game time")
	level.queue_free()
	await tree.process_frame
	DirAccess.remove_absolute(settings_path)
