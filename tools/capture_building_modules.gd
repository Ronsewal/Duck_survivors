extends SceneTree
## Repeatable B02 visual smoke: building-owned fire in Ghost, ruins, repair.


func _initialize() -> void:
	_run.call_deferred()


func capture(suffix: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "res://.tools/b02_%dx%d_%s.png" % [root.size.x, root.size.y, suffix]
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save B02 screenshot")
	print("Screenshot: ", path)


func _run() -> void:
	LocaleSettings.initialize(self)
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.progression_ui_enabled = false
	var turret := level.get_node("Map/Objects/Turret") as BuildingSlot
	turret.initial_state = BuildingSlot.InitialState.BUILT
	root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.player.position = turret.position + Vector2(0, 100)
	level.player.camera.position_smoothing_enabled = false
	level.player.camera.zoom = Vector2.ONE * 1.5
	level.player.camera.reset_smoothing()
	for weapon: AutoWeapon in level.weapons.values():
		weapon.enabled = false
	level._debug_ghost()
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), turret.position + Vector2(200, 0))
	if enemy == null:
		push_error("Capture target could not spawn")
		quit(1)
		return
	enemy.set_physics_process(false)
	enemy.attack_controller.set_physics_process(false)
	for frame: int in 6:
		await physics_frame
	await capture("ghost_fire")
	turret.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	for frame: int in 3:
		await physics_frame
	await capture("destroyed")
	level.construction.set_phase(ConstructionService.Phase.DAY)
	for frame: int in 3:
		await physics_frame
	await capture("restored")
	level.queue_free()
	await process_frame
	quit()
