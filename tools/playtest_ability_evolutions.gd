extends SceneTree
## Five simulation seconds per form and formation on the authored approaches.

const CORE := preload("res://scenes/core_level.tscn")
const WALKER := preload("res://data/enemies/walker.tres")
const APPROACHES := [
	["first_line", "north", Vector2(1280, 1140), Vector2.UP],
	["triple_assault", "north", Vector2(1280, 860), Vector2.UP],
	["triple_assault", "west", Vector2(848, 1344), Vector2.LEFT],
	["triple_assault", "east", Vector2(1712, 1344), Vector2.RIGHT],
]
const FAMILIES := [
	[&"chain_lightning", &"storm_net", [Vector2(60, 0), Vector2(150, 0), Vector2(240, 0), Vector2(330, 0)]],
	[&"blade_orbit", &"steel_tide", [Vector2(88, 0), Vector2(142, 0), Vector2(0, 88), Vector2(-100, 42)]],
	[&"laser_beam", &"scanning_beam", [Vector2(90, 0), Vector2(220, 0), Vector2(120, 82), Vector2(145, 105)]],
	[&"landmine", &"gravity_mine", [Vector2(20, 0), Vector2(47, 0), Vector2(90, 5)]],
	[&"dragon_breath", &"ancient_dragon_breath", [Vector2(100, 0), Vector2(160, 0), Vector2(102, 59)]],
]

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var settings := LocaleSettings.initialize(self, "user://ability_playtest.json")
	settings.set_preference(LocaleSettings.EFFECTS, false)
	settings.set_preference(LocaleSettings.DAMAGE_NUMBERS, false)
	print("map,approach,form,targets,damage,metric,total,samples")
	for approach: Array in APPROACHES:
		var level := CORE.instantiate()
		level.sandbox_enabled = true
		level.progression_ui_enabled = false
		level.map_scene = load("res://scenes/maps/campaign/%s.tscn" % approach[0])
		root.add_child(level)
		level.pause_controller.pause_on_focus_loss = false
		level.weapon.enabled = false
		level.player.set_physics_process(false)
		level.player.global_position = approach[2]
		level.map.set_night_presentation(true)
		for family: Array in FAMILIES:
			for index: int in 2:
				var id: StringName = family[index]
				var ability: AbilityData = level.loadout.find(id)
				await _measure(level, approach, ability, [family[2][0]])
				await _measure(level, approach, ability, family[2])
		level.queue_free()
		await process_frame
	quit(int(_failed))


func _measure(level: Node2D, approach: Array, ability: AbilityData, offsets: Array) -> void:
	var actor_data := WALKER.duplicate() as EnemyData
	actor_data.max_health = 10000.0
	actor_data.armor = 0.0
	actor_data.hitbox_radius = 8.0
	var enemies: Array[EnemyController] = []
	for offset: Vector2 in offsets:
		var position: Vector2 = approach[2] + offset.rotated(approach[3].angle())
		var enemy: EnemyController = level.spawn_enemy(actor_data, position)
		if enemy == null:
			printerr("Blocked dummy placement for %s %s %s at %s" % [approach[0], approach[1], ability.id, position])
			_failed = true
			break
		enemy.simulation_enabled = false
		enemies.append(enemy)
	if enemies.size() == offsets.size():
		level.sandbox.report.reset_damage()
		var weapon := AutoWeapon.new()
		weapon.ability = ability
		weapon.ability_level = ability.level_cap()
		weapon.owner_health = level.player.health
		weapon.owner_stats = StatBlock.new()
		weapon.registry = level.registry
		weapon.effects_system = level.effects
		weapon.projectile_parent = level.projectiles
		weapon.muzzle = level.player.get_node("WeaponPivot/Muzzle")
		level.add_child(weapon)
		for frame: int in 301:
			await physics_frame
		weapon.free()
		var damage := 0.0
		for enemy: EnemyController in enemies:
			damage += actor_data.max_health - enemy.health.state.health
		var samples: Dictionary = level.sandbox.report.ability_samples
		var metric: String = samples.keys()[0] if not samples.is_empty() else ""
		var totals: Vector2i = samples.get(metric, Vector2i.ZERO)
		print("%s,%s,%s,%d,%.2f,%s,%d,%d" % [approach[0], approach[1], ability.id, enemies.size(), damage, metric, totals.x, totals.y])
	for enemy: EnemyController in enemies:
		enemy.free()
	for attack: Node in level.projectiles.get_children():
		attack.free()
