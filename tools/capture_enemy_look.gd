extends SceneTree
## Render the four archetypes and a smooth moving target at portrait sizes.


func _initialize() -> void:
	_run.call_deferred()


func capture(suffix: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://.tools/c08_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save C08 screenshot")
	print("Screenshot: ", path)


func _run() -> void:
	LocaleSettings.initialize(self)
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.position = Vector2(1280, 1570)
	level.player.camera.position_smoothing_enabled = false
	level.player.camera.reset_smoothing()
	var enemies: Array[EnemyController] = []
	var kinds: Array[String] = ["walker", "runner", "tank", "shooter"]
	for index: int in 4:
		var data := load("res://data/enemies/%s.tres" % kinds[index]) as EnemyData
		var point: Vector2 = level.player.position + Vector2(-170 + index * 110, -60 if index % 2 == 0 else 80)
		var enemy: EnemyController = level.spawn_enemy(data, point)
		enemy.set_physics_process(false)
		enemy.attack_controller.set_physics_process(false)
		enemy.target = level.player.health
		enemy.debug_view = true
		enemy.queue_redraw()
		enemies.append(enemy)
		var label := Label.new()
		label.text = kinds[index].capitalize()
		label.position = Vector2(-35, 26)
		label.add_theme_font_size_override("font_size", 16)
		enemy.add_child(label)
	for frame: int in 15:
		await physics_frame
	await capture("game_scale")
	level.player.camera.zoom = Vector2.ONE * 1.7
	for frame: int in 3:
		await physics_frame
	await capture("archetypes")
	# Move only the selected target: all faces must follow continuously.
	for step: int in 24:
		level.player.position = Vector2(1280, 1570) + Vector2.from_angle(step * 0.16) * 70
		for enemy: EnemyController in enemies:
			var before: Vector2 = enemy.look_direction
			await physics_frame
			if absf(angle_difference(before.angle(), enemy.look_direction.angle())) > enemy.data.look_turn_speed / 60.0 + 0.01:
				push_error("Look turn exceeded its per-tick angular limit")
				quit(1)
				return
		if step in [6, 12, 18]:
			await capture("tracking_%02d" % step)
	await capture("tracking")
	level.queue_free()
	await process_frame
	print("C08 rendered smooth tracking passed")
	quit(0)
