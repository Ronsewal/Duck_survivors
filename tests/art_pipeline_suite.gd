extends RefCounted

const SHEET := preload("res://tests/fixtures/u05/registration.png")


static func tile(column: int) -> AtlasTexture:
	var region := AtlasTexture.new()
	region.atlas = SHEET
	region.region = Rect2(column * 32, 0, 32, 32)
	return region


static func run(tree: SceneTree, check: Callable) -> void:
	_check_outpost_art(tree, check)
	var level := preload("res://scenes/core_level.tscn").instantiate()
	var map := level.get_node("Map") as LevelMap
	map.data = map.data.duplicate()
	var duck := map.data.player.duplicate() as PlayerData
	map.data.player = duck
	duck.texture = tile(0)
	duck.visual_scale = Vector2(2, 2)
	duck.visual_offset = Vector2(3, -22)
	duck.weapon_art = WeaponArt.new()
	duck.weapon_art.texture = SHEET
	duck.weapon_art.sprite_scale = 0.5
	duck.weapon_art.offset = Vector2(12, 0)
	duck.muzzle_offset = Vector2(28, 3)
	duck.max_health = 137
	var frames := SpriteFrames.new()
	frames.add_animation(&"ghost")
	frames.add_frame(&"ghost", tile(0))
	frames.add_frame(&"ghost", tile(1))
	duck.sprite_frames = frames
	var path := "user://u05_player_%d.tres" % OS.get_process_id()
	var saved := ResourceSaver.save(duck, path)
	check.call(saved == OK, "U05 authored texture, mount and sheet save in a PlayerData resource")
	if saved == OK:
		duck = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PlayerData
		map.data.player = duck
		DirAccess.remove_absolute(path)
	var farm := map.get_node("Objects/Farm") as BuildingSlot
	farm.building = farm.building.duplicate()
	farm.building.texture = tile(1)
	farm.building.destroyed_texture = tile(0)
	farm.initial_state = BuildingSlot.InitialState.BUILT
	var turret := map.get_node("Objects/Turret") as BuildingSlot
	turret.building = turret.building.duplicate()
	turret.building.defenses = turret.building.defenses.duplicate()
	var defense := turret.building.defenses[0].duplicate() as DefenseData
	defense.weapon_art = duck.weapon_art
	defense.ability = defense.ability.duplicate()
	defense.ability.projectile_texture = SHEET
	turret.building.defenses[0] = defense
	turret.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(level)
	var player: PlayerController = level.player
	check.call(player.visual.texture == duck.texture and player.visual.visible and player.state.health == 137,
		"U05 PNG and changed balance load together through the playable map")
	check.call(player.global_position == map.get_node("PlayerSpawn").global_position and
		player.get_node("CollisionShape2D").shape.radius == duck.collision_radius and
		player.get_node("Hitbox").get_child(0).shape.radius == duck.hitbox_radius,
		"U05 scaled and offset character art preserves spawn, collision and hitbox")
	var mount := player.weapon_pivot
	var barrel := mount.get_node("WeaponSprite") as Sprite2D
	player.aim(Vector2.UP)
	check.call(barrel.texture == SHEET and barrel.position == duck.weapon_art.offset and
		not mount.get_node("Barrel").visible and mount.get_node("Muzzle").global_position.is_equal_approx(mount.to_global(duck.muzzle_offset)),
		"U05 authored weapon rotates around its mount with an independent muzzle")
	player.velocity = Vector2.LEFT * 80
	player._physics_process(0.01)
	check.call(player.visual.flip_h and player.visual.position.x == -duck.visual_offset.x and player.visual.position.y < duck.visual_offset.y,
		"U05 a leftward step mirrors and bobs the static PNG about the foot pivot")
	check.call(farm._sprite.texture == farm.building.texture and farm.physics_body.get_child(0).shape.size == farm.building.footprint,
		"U05 built PNG uses the configured movement footprint")
	var gun := turret.module_host.weapons[0]
	gun._fire_projectiles(Vector2.RIGHT, null, gun.current_values())
	var bullet := level.projectiles.get_child(0) as Projectile
	check.call(gun.pivot.get_node("WeaponSprite").texture == SHEET and bullet.texture == SHEET and
		bullet.global_position == gun.muzzle.global_position, "U05 turret uses a separate weapon PNG and emits the configured projectile from its muzzle")
	turret.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(not gun.pivot.visible and turret.restore() and gun.pivot.visible, "U05 turret hides and restores its weapon with its base")
	farm.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(farm.runtime_destroyed and farm._sprite.texture == farm.building.destroyed_texture and farm.restore() and farm._sprite.texture == farm.building.texture,
		"U05 ruined and restored slots select their own PNG")
	var walker := preload("res://data/enemies/walker.tres").duplicate() as EnemyData
	walker.sprite = tile(1)
	walker.sprite_offset = Vector2(4, -15)
	walker.sprite_frames = SpriteFrames.new()
	walker.sprite_frames.add_animation(&"walk")
	walker.sprite_frames.add_frame(&"walk", tile(0))
	walker.sprite_frames.add_frame(&"walk", tile(1))
	var enemy: EnemyController = level.spawn_enemy(walker, player.position + Vector2(60, 0))
	check.call(enemy != null, "U05 enemy with an imported sheet spawns normally")
	if enemy != null:
		enemy.look_direction = Vector2.LEFT
		enemy.velocity = Vector2.LEFT * 20
		enemy.visual._physics_process(0.01)
		var animated := enemy.visual.sprite.frames_visual
		check.call(animated.visible and animated.animation == &"walk" and animated.flip_h and animated.position == Vector2(-4, -15),
			"U05 enemy sheet follows its movement state and smoothed facing")
		check.call(enemy.health.state.health == walker.max_health and enemy.health.target_radius == walker.collision_radius and
			enemy.get_parent() == player.get_parent() and farm.get_parent() == enemy.get_parent() and farm.get_parent().y_sort_enabled,
			"U05 player, building and spawned enemy share the map sort root with independent health and geometry")
		enemy.health.receive(DamageEvent.new(1, HealthComponent.Team.ALLY))
		check.call(animated.self_modulate.g < 1.0, "U05 a real hit flashes the active sprite frames")
	player.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(player._animated_visual.visible and player._animated_visual.animation == &"ghost" and
		player._animated_visual.modulate.a < 0.5 and not mount.visible and not player.health.targetable,
		"U05 ghost switches to tinted authored frames and hides its gun")
	level.free()


static func _check_outpost_art(tree: SceneTree, check: Callable) -> void:
	var level := preload("res://scenes/core_level.tscn").instantiate()
	level.map_scene = preload("res://scenes/maps/level_1.tscn")
	tree.root.add_child(level)
	var ground := level.map.get_node("Ground") as TileMapLayer
	var hq := level.map.get_node("Objects/Hq") as BuildingSlot
	var lights := level.map.get_node("NightLights") as Node2D
	var day_tiles := ground.tile_set
	var layout := ground.tile_map_data
	var hero_pose := level.player.visual.texture as AtlasTexture
	check.call(hero_pose != null and hero_pose.atlas == preload("res://assets/characters/cool_duck.png") and
		not hq._night_overlay.visible and not lights.visible,
		"U05 Outpost loads the hero pose from cool_duck and uses daylight in preparation")
	var started: bool = level.session.start_wave()
	check.call(started and ground.tile_set == level.map.night_ground and ground.tile_set != day_tiles and
		ground.tile_map_data == layout and hq._night_overlay.visible and lights.visible,
		"U05 starting an Outpost wave switches tiles and lights without changing the tile layout")
	level.free()
