class_name OrbitDelivery
extends Node2D

var weapon: AutoWeapon
var _angle: float = 0.0
var _clock: float = 0.0
var _last_hits: Dictionary[int, float] = {}
var _points := PackedVector2Array()


func _physics_process(delta: float) -> void:
	_clock += delta
	visible = weapon.enabled and weapon.ability.delivery == AbilityData.Delivery.ORBIT and weapon.owner_health.is_alive() and weapon.owner_health.damage_enabled and not weapon.owner_health.stunned
	if not visible:
		return
	global_position = weapon.owner_health.global_position
	var values: AbilityLevelData = weapon.current_values()
	_angle = fposmod(_angle + delta * weapon.owner_stats.resolve(&"orbit_speed", values.orbit_speed), TAU)
	_points.clear()
	var amount: int = int(weapon.owner_stats.resolve(&"amount", values.amount))
	var radius: float = weapon.owner_stats.resolve(&"area", values.orbit_radius)
	var interval: float = maxf(0.01, weapon.owner_stats.resolve(&"hit_interval", values.hit_interval))
	for index: int in amount:
		var point := Vector2.from_angle(_angle + index * TAU / amount) * radius
		_points.append(point)
		var position_in_world := to_global(point)
		for target: HealthComponent in weapon.registry.nearby(position_in_world, values.blade_radius + weapon.registry.maximum_radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
			if target.global_position.distance_to(position_in_world) > values.blade_radius + target.target_radius:
				continue
			var key: int = target.get_instance_id()
			if _clock - _last_hits.get(key, -INF) < interval:
				continue
			_last_hits[key] = _clock
			var event := weapon.damage_snapshot(values)
			event.knockback = global_position.direction_to(target.global_position) * weapon.owner_stats.resolve(&"knockback", values.knockback)
			weapon.effects_system.impact(position_in_world, event, weapon.effect_snapshots(values), target)
	queue_redraw()


func _draw() -> void:
	for point: Vector2 in _points:
		var tangent := point.normalized().orthogonal()
		draw_line(point - tangent * 15, point + tangent * 15, Color("253d35"), 9, true)
		draw_line(point - tangent * 13, point + tangent * 13, Color("c8d9d1"), 5, true)
