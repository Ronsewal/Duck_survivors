extends SceneTree
## One-time authoring utility; existing ability assets are never overwritten.


func _initialize() -> void:
	_create.call_deferred()


func _create() -> void:
	if FileAccess.file_exists("res://data/abilities/blade_orbit.tres") or FileAccess.file_exists("res://data/abilities/fireball.tres"):
		push_error("M2 ability assets already exist; edit them in the Inspector")
		quit(1)
		return
	var blades := AbilityData.new()
	blades.id = &"blade_orbit"
	blades.display_name = "BLADE_ORBIT"
	blades.delivery = AbilityData.Delivery.ORBIT
	blades.targeting = AbilityData.Targeting.SELF
	blades.tags = ["Melee", "Physical", "Orbit"]
	for index: int in 5:
		var values := AbilityLevelData.new()
		values.damage = [10.0, 15.0, 15.0, 20.0, 20.0][index]
		values.amount = [1, 1, 2, 2, 3][index]
		values.orbit_radius = 72 + index * 4
		values.hit_interval = [0.5, 0.5, 0.4, 0.4, 0.35][index]
		blades.levels.append(values)
	var fireball := AbilityData.new()
	fireball.id = &"fireball"
	fireball.display_name = "FIREBALL"
	fireball.projectile_color = Color(1, 0.52, 0.22, 1)
	fireball.projectile_radius = 7.0
	fireball.tags = ["Projectile", "Fire", "Explosive"]
	var explosion := EffectData.new()
	explosion.id = &"fireball_explosion"
	explosion.kind = EffectData.Kind.EXPLOSION
	explosion.amount = 0
	for index: int in 5:
		var values := AbilityLevelData.new()
		values.damage = [20.0, 25.0, 30.0, 40.0, 50.0][index]
		values.cooldown = [2.0, 2.0, 1.8, 1.8, 1.6][index]
		values.projectile_speed = 320.0
		values.lifetime = 3.0
		values.area_radius = 72 + index * 10
		var burning := EffectData.new()
		burning.id = StringName("fireball_burning_%d" % (index + 1))
		burning.kind = EffectData.Kind.BURNING
		burning.amount = [3.0, 4.0, 5.0, 6.0, 8.0][index]
		burning.duration = 3.0
		burning.interval = 1.0
		values.effects.assign([explosion, burning])
		fireball.levels.append(values)
	if ResourceSaver.save(blades, "res://data/abilities/blade_orbit.tres") != OK or ResourceSaver.save(fireball, "res://data/abilities/fireball.tres") != OK:
		quit(1)
		return
	print("Created editable Blade Orbit and Fireball resources")
	quit(0)
