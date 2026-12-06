class_name OrbitDelivery
extends Node2D

var weapon: AutoWeapon
var _angle: float = 0.0
var _clock: float = 0.0
var _last_hits: Dictionary[int, float] = {}
var _points := PackedVector2Array()
var _aura_radius: float = 0.0
var _last_pulse: float = -INF


func _physics_process(delta: float) -> void:
	_clock += delta
	visible = weapon.active() and weapon.ability.delivery in [AbilityData.Delivery.ORBIT, AbilityData.Delivery.AURA]
	if not visible:
		_last_hits.clear()
		_last_pulse = -INF
		return
	global_position = weapon.owner_health.global_position
	var values: AbilityLevelData = weapon.current_values()
	_angle = fposmod(_angle + delta * weapon.owner_stats.resolve(&"orbit_speed", values.orbit_speed), TAU)
	_points.clear()
	var amount: int = int(weapon.owner_stats.resolve(&"amount", values.amount))
	var radius: float = weapon.owner_stats.resolve(&"area", values.orbit_radius)
	var interval: float = maxf(0.01, weapon.owner_stats.resolve(&"hit_interval", values.hit_interval))
	var aura := weapon.ability.delivery == AbilityData.Delivery.AURA
	var contact_radius := values.blade_radius
	if aura:
		amount = 1
		radius = 0
		_aura_radius = weapon.owner_stats.resolve(&"area", values.area_radius)
		contact_radius = _aura_radius
	var allowed: Array[HealthComponent] = []
	if weapon is DefenseWeapon:
		allowed = (weapon as DefenseWeapon).select_targets(delta, values)
	if aura and values.aura_periodic:
		if not is_finite(_last_pulse):
			_last_pulse = _clock - interval
		while _clock - _last_pulse >= interval - 0.000001:
			_last_pulse += interval
			_contact(values, amount, radius, contact_radius, interval, _last_pulse, allowed)
	else:
		_contact(values, amount, radius, contact_radius, interval, _clock, allowed)
	queue_redraw()


func _contact(values: AbilityLevelData, amount: int, radius: float, contact_radius: float, interval: float, time: float, allowed: Array[HealthComponent]) -> void:
	var blocked := {}
	for key: int in _last_hits.keys():
		if values.repeat_hits and time - _last_hits[key] >= interval - 0.000001:
			_last_hits.erase(key)
		elif not is_instance_id_valid(key):
			_last_hits.erase(key)
		else:
			blocked[key] = true
	var previous := blocked.duplicate()
	for index: int in amount:
		var point := Vector2.from_angle(_angle + index * TAU / amount) * radius
		_points.append(point)
		var position_in_world := to_global(point)
		for target: HealthComponent in weapon.registry.nearby(position_in_world, contact_radius + weapon.registry.maximum_radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
			if target.global_position.distance_to(position_in_world) > contact_radius + target.target_radius:
				continue
			if blocked.has(target.get_instance_id()) or not weapon.accepts(target) or (weapon is DefenseWeapon and target not in allowed):
				continue
			var event := weapon.damage_snapshot(values)
			event.knockback = global_position.direction_to(target.global_position) * weapon.owner_stats.resolve(&"knockback", values.knockback)
			weapon.effects_system.impact(position_in_world, event, weapon.effect_snapshots(values), target, blocked)
	for key: int in blocked:
		if not previous.has(key):
			_last_hits[key] = time


func _draw() -> void:
	if weapon.ability.delivery == AbilityData.Delivery.AURA:
		draw_circle(Vector2.ZERO, _aura_radius, Color(weapon.ability.projectile_color, 0.14))
		draw_arc(Vector2.ZERO, _aura_radius, 0, TAU, 64, weapon.ability.projectile_color, 2)
		return
	for point: Vector2 in _points:
		var tangent := point.normalized().orthogonal()
		draw_line(point - tangent * 15, point + tangent * 15, Color("253d35"), 9, true)
		draw_line(point - tangent * 13, point + tangent * 13, Color("c8d9d1"), 5, true)
