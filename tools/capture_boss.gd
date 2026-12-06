extends SceneTree
## Render the minimal boss phases using the real attack state machine.


func _initialize() -> void:
	_run.call_deferred()


func capture(suffix: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://.tools/w03_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save boss screenshot")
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
	level.player.position = Vector2(1280, 1510)
	level.player.camera.position_smoothing_enabled = false
	level.player.camera.reset_smoothing()
	level.player.health.damage_enabled = false
	var boss: EnemyController = level.spawn_enemy(load("res://data/enemies/boss.tres"), level.player.position + Vector2(0, -130))
	boss.set_physics_process(false)
	boss.attack_controller.set_physics_process(false)
	boss.target = level.player.health
	var caption := Label.new()
	caption.text = "Boss: melee / phase 1"
	caption.position = Vector2(-100, -75)
	caption.add_theme_font_size_override("font_size", 18)
	boss.add_child(caption)
	for frame: int in 3:
		await physics_frame
	await capture("melee")
	boss.health.receive(DamageEvent.new(1250, HealthComponent.Team.ALLY))
	caption.text = "Boss: ranged / phase 2"
	boss.attack_controller._physics_process(0)
	boss.attack_controller._physics_process(0.41)
	if boss.boss_phase != 2 or level.projectiles.get_child_count() != 1:
		push_error("Boss phase/attack capture failed")
		quit(1)
		return
	for frame: int in 6:
		await physics_frame
	await capture("ranged")
	level.queue_free()
	await process_frame
	print("W03 boss render passed")
	quit(0)
