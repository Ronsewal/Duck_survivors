extends RefCounted

const Weapons = preload("res://tests/weapon_suite.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var profiles := StartingWeaponPicker.OPTIONS
	for ability: AbilityData in profiles:
		check.call(ability.validate().is_empty() and ability.level_cap() == 4 and not ability.armory_affix.is_empty(), "%s has a base rank and three authored upgrades" % ability.id)
		if ability.delivery == AbilityData.Delivery.PROJECTILE:
			check.call(ability.projectile_texture != null, "%s has a textured projectile" % ability.id)
	await _armory(tree, check, profiles)
	await _attacks(tree, check, profiles)
	await _chain_hits(tree, check, profiles)


static func _armory(tree: SceneTree, check: Callable, profiles: Array[AbilityData]) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.starting_weapon_override = profiles[1]
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	var inventory: AbilityLoadout = level.loadout
	var sprite := level.player.get_node("WeaponPivot/WeaponSprite") as Sprite2D
	check.call(sprite.texture == profiles[1].weapon_art.texture, "The equipped Uzi uses its authored world sprite")
	inventory.library.append_array(profiles.slice(2))
	check.call(inventory.available(100).all(func(ability: AbilityData) -> bool: return ability.armory_affix.is_empty()), "Level Up excludes the entire starting weapon roster")
	check.call(not inventory.grant(profiles[1].id) and inventory.grant(&"fireball"), "XP upgrades cannot advance the starter and can grant a secondary ability")
	var service: ConstructionService = level.construction
	var armory := level.get_node("Map/Objects/Armory") as BuildingSlot
	service.set_phase(ConstructionService.Phase.DAY)
	service.wallet.exchange(500)
	level.player.global_position = armory.global_position
	check.call(service.build(armory, armory.transaction_revision).is_empty() and level.weapon.ability_level == 1, "The erected Armory starts with the base weapon rank")
	check.call(not service.purchase_upgrade(armory, &"armory_light", armory.transaction_revision).is_empty(), "The final enhancement cannot bypass the two standard upgrades")
	var stages: Array[StringName] = [&"armory_training_1", &"armory_heavy", &"armory_light"]
	for index: int in stages.size():
		check.call(service.purchase_upgrade(armory, stages[index], armory.transaction_revision).is_empty() and level.weapon.ability_level == index + 2, "An Armory purchase equips rank %d immediately" % (index + 2))
	check.call(armory.health.state.max_health > armory.building.max_health and armory.health.stats.value(&"armor") > 0.0, "The same upgrades increase Armory health and armor")
	check.call(level.weapon.current_values().amount == 2, "The final Uzi configuration has two streams")
	sprite = level.player.get_node("WeaponPivot/WeaponSprite") as Sprite2D
	check.call(sprite.texture == profiles[1].levels[3].weapon_art.texture, "The enhanced Uzi shows both barrels")
	var primary_damage: float = level.weapon.owner_stats.resolve(&"damage", 0.0)
	var extra: AutoWeapon = level.weapons[&"fireball"]
	var secondary_damage := extra.owner_stats.resolve(&"damage", 0.0)
	inventory.fallback_bonus = 7
	inventory.changed.emit()
	check.call(level.weapon.owner_stats.resolve(&"damage", 0.0) == primary_damage and extra.owner_stats.resolve(&"damage", 0.0) == secondary_damage + 7, "Level Up fallback applies only to secondary attacks")
	service.set_phase(ConstructionService.Phase.NIGHT)
	armory.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(level.weapon.ability_level == 1 and level.weapon.current_values().amount == 1 and armory.health.state.purchased_upgrades == stages, "Destruction immediately turns off all weapon upgrades and preserves purchases")
	sprite = level.player.get_node("WeaponPivot/WeaponSprite") as Sprite2D
	check.call(sprite.texture == profiles[1].weapon_art.texture, "Losing the Armory restores the original Uzi sprite")
	service.set_phase(ConstructionService.Phase.DAY)
	check.call(armory.is_built() and level.weapon.ability_level == 4 and level.weapon.current_values().amount == 2, "Daytime rebuilding restores paid ranks and enhancement")
	level.queue_free()
	await tree.process_frame


static func _chain_hits(tree: SceneTree, check: Callable, profiles: Array[AbilityData]) -> void:
	var world := Node2D.new()
	tree.root.add_child(world)
	var registry := TargetRegistry.new()
	world.add_child(registry)
	var effects := EffectSystem.new()
	effects.registry = registry
	world.add_child(effects)
	var shape := CircleShape2D.new()
	shape.radius = 8
	var player := HealthComponent.new()
	var state := EntityState.new()
	state.max_health = 40
	state.health = 40
	player.configure(state, StatBlock.new(), HealthComponent.Team.ALLY, HealthComponent.Category.PLAYER)
	world.add_child(player)
	var weapon := AutoWeapon.new()
	weapon.ability = profiles[2]
	weapon.ability_level = 4
	weapon.owner_health = player
	weapon.owner_stats = player.stats
	weapon.registry = registry
	weapon.projectile_parent = world
	weapon.effects_system = effects
	weapon.muzzle = player
	weapon.enabled = false
	world.add_child(weapon)
	var first := Weapons._projectile_target(world, registry, Vector2(75, 0), shape)
	var second := Weapons._projectile_target(world, registry, Vector2(135, 0), shape)
	var third := Weapons._projectile_target(world, registry, Vector2(190, 0), shape)
	var behind := Weapons._projectile_target(world, registry, Vector2(-75, 0), shape)
	var transfers: Array[Vector2] = []
	second.knocked_back.connect(func(impulse: Vector2) -> void: transfers.append(impulse))
	third.knocked_back.connect(func(impulse: Vector2) -> void: transfers.append(impulse))
	weapon.fire_at(first, weapon.current_values())
	check.call(first.state.health < 40 and behind.state.health == 40 and second.state.health == 40, "The bat strikes in a forward arc without hitting the entire circle")
	var chain := world.get_child(-1) as KnockbackChain
	check.call(chain != null, "The enhanced bat starts a collision chain on its affected targets")
	if chain != null:
		chain.set_physics_process(false)
		first.position.x = 125
		registry._reindex()
		chain._physics_process(0.1)
		second.position.x = 180
		registry._reindex()
		chain._physics_process(0.1)
		var forward := transfers.filter(func(impulse: Vector2) -> bool: return impulse.x > 0.0)
		check.call(forward.size() == 2 and forward[0].x > forward[1].x and transfers.any(func(impulse: Vector2) -> bool: return impulse.x < 0.0), "Swept enemy contact reflects the carrier and transfers diminishing knockback through two additional enemies")
	world.queue_free()
	await tree.process_frame

	world = Node2D.new()
	tree.root.add_child(world)
	registry = TargetRegistry.new()
	world.add_child(registry)
	first = Weapons._projectile_target(world, registry, Vector2(40, 0), shape)
	second = Weapons._projectile_target(world, registry, Vector2(80, 0), shape)
	third = Weapons._projectile_target(world, registry, Vector2(120, 0), shape)
	var distant := Weapons._projectile_target(world, registry, Vector2(1300, 0), shape)
	var last := Weapons._projectile_target(world, registry, Vector2(1500, 200), shape)
	await tree.physics_frame
	var sniper := profiles[5].levels[3]
	var shot := Projectile.new()
	shot.event = DamageEvent.new(7, HealthComponent.Team.ALLY)
	shot.registry = registry
	shot.bounce_range = sniper.attack_range
	shot.global_ricochet = sniper.global_ricochet
	shot.remaining_pierce = sniper.pierce
	shot.remaining_bounces = sniper.bounce
	shot.remaining_lifetime = 0.25
	shot.speed = sniper.projectile_speed
	world.add_child(shot)
	shot.set_physics_process(false)
	shot._physics_process(0.25)
	check.call(first.state.health == 33 and second.state.health == 33 and third.state.health == 33 and shot.homing_target == distant, "Sniper spends pierce first then picks an unhit target beyond its attack range")
	shot._physics_process(1.1)
	shot._physics_process(0.5)
	check.call(distant.state.health == 33 and last.state.health == 33, "The sniper reaches distant ricochets beyond its original flight time")
	world.queue_free()
	await tree.process_frame


static func _attacks(tree: SceneTree, check: Callable, profiles: Array[AbilityData]) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.starting_weapon_override = profiles[0]
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	level.player.set_physics_process(false)
	level.player.global_position = Vector2(600, 600)
	var sprite := level.player.get_node("WeaponPivot/WeaponSprite") as Sprite2D
	check.call(sprite.texture == level.player.data.weapon_art.texture, "The starting pistol uses the player's pistol sprite")
	level.loadout.set_armory_rank(4)
	sprite = level.player.get_node("WeaponPivot/WeaponSprite") as Sprite2D
	check.call(sprite.texture == profiles[0].levels[3].weapon_art.texture, "The enhanced pistol equips the Twin Pistol sprite")
	var weapon: AutoWeapon = level.weapon
	weapon.set_physics_process(false)
	var enemy_path := "res://data/enemies/tank.tres"
	var nearest := Weapons.stationary_enemy(level, enemy_path, Vector2(720, 600))
	var shots: Array[Projectile] = []
	weapon.fired.connect(func(shot: Projectile) -> void: shots.append(shot))
	for index: int in [0, 1, 4]:
		weapon.ability = profiles[index]
		weapon.fire_at(nearest.health, weapon.current_values())
		check.call(shots.all(func(shot: Projectile) -> bool: return shot.texture == profiles[index].projectile_texture), "%s emits its configured projectile art" % weapon.ability.id)
		if index < 2:
			check.call(shots.size() == 2 and shots[0].global_position != shots[1].global_position, "%s actually fires two simultaneous separated shots" % weapon.ability.id)
		else:
			check.call(shots.size() == 6 and shots.all(func(shot: Projectile) -> bool: return shot.remaining_bounces == 1 and shot.bounce_range == 125), "Every shotgun pellet has one short ricochet")
		for shot: Projectile in shots:
			shot.queue_free()
		shots.clear()

	weapon.ability = profiles[3]
	weapon.fire_at(nearest.health, weapon.current_values())
	await tree.physics_frame
	shots[0].set_physics_process(false)
	shots[0]._physics_process(0.6)
	var fire: AbilityField
	for attack: Node in level.projectiles.get_children():
		if attack is AbilityField:
			fire = attack
	check.call(fire != null and fire.remaining > 0 and nearest.health.state.health < 260, "A real bazooka impact explodes and creates a lasting fire field")
	if fire != null:
		check.call(fire.area_texture == profiles[3].impact_area_texture and fire.area_texture != null, "The damaging fire field preserves its authored ground texture")
		fire.set_physics_process(false)
		var newcomer := Weapons.stationary_enemy(level, enemy_path, Vector2(680, 635))
		level.registry._reindex()
		fire._physics_process(0.65)
		check.call(newcomer.health.state.health < newcomer.health.state.max_health, "An enemy entering after the blast takes fire damage")
	level.queue_free()
	await tree.process_frame

	level = (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.starting_weapon_override = profiles[2]
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	weapon = level.weapon
	var bat := level.player.get_node("WeaponPivot/WeaponSprite") as Sprite2D
	weapon.activate(level.player.global_position + Vector2.RIGHT * 60.0, null, weapon.current_values())
	check.call(bat.texture == profiles[2].weapon_art.texture and is_equal_approx(bat.rotation, -deg_to_rad(55.0)), "A bat strike starts the held sprite at the edge of its attack arc")
	level.queue_free()
	await tree.process_frame
