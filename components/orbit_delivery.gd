class_name OrbitDelivery
extends Node2D

var weapon: AutoWeapon
var _angle: float = 0.0
var _clock: float = 0.0
var _last_hits: Dictionary[int, float] = {}
var _points := PackedVector2Array()
var _aura_radius: float = 0.0
var _last_pulse: float = -INF
var _has_position: bool = false


func _ready() -> void:
	process_physics_priority = 10


func reset_contacts() -> void:
	hide()
	_last_hits.clear()
	_last_pulse = -INF
	_has_position = false
	_angle = 0.0


func _physics_process(delta: float) -> void:
	_clock += delta
	visible = weapon.active() and weapon.ability.delivery in [AbilityData.Delivery.ORBIT, AbilityData.Delivery.AURA]
	if not visible:
		reset_contacts()
		return
	var previous_center := global_position if _has_position else weapon.owner_health.global_position
	global_position = weapon.owner_health.global_position
	_has_position = true
	var values: AbilityLevelData = weapon.current_values()
	var previous_angle := _angle
	var travel := delta * weapon.owner_stats.resolve(&"orbit_speed", values.orbit_speed)
	_angle = fmod(_angle + travel, 2.0 * TAU)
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
	elif not aura and (weapon.ability.sweep_orbit or values.orbit_outer_radius > 0.0):
		var outer := weapon.owner_stats.resolve(&"area", values.orbit_outer_radius) if values.orbit_outer_radius > 0.0 else 0.0
		_swept_contact(values, amount, radius, outer, contact_radius, interval, previous_center, previous_angle, travel, delta, allowed)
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


func _swept_contact(
	values: AbilityLevelData, amount: int, inner: float, outer: float, contact: float, interval: float,
	center: Vector2, phase: float, travel: float, delta: float, allowed: Array[HealthComponent],
) -> void:
	for key: int in _last_hits.keys():
		if not is_instance_id_valid(key) or (values.repeat_hits and _clock - delta - _last_hits[key] >= interval):
			_last_hits.erase(key)
	var radius := AbilityGeometry.orbit_radius(inner, outer, _angle)
	var parts := maxi(1, ceili(absf(travel) / minf(0.08, sqrt(0.4 / maxf(inner, outer)))))
	for index: int in amount:
		var offset := index * TAU / amount
		_points.append(Vector2.from_angle(_angle + offset) * radius)
		var start := center + Vector2.from_angle(phase + offset) * AbilityGeometry.orbit_radius(inner, outer, phase)
		for part: int in range(1, parts + 1):
			var fraction := float(part) / parts
			var angle := phase + travel * fraction
			var finish := center.lerp(global_position, fraction) + Vector2.from_angle(angle + offset) * AbilityGeometry.orbit_radius(inner, outer, angle)
			for target: HealthComponent in weapon.registry.swept_enemies((start + finish) * 0.5, contact + start.distance_to(finish) * 0.5):
				var id := target.get_instance_id()
				var last := _last_hits.get(id, -INF) as float
				var time := _clock - delta * (1.0 - fraction)
				if (not values.repeat_hits and _last_hits.has(id)) or time - last < interval - 0.000001:
					continue
				if not weapon.accepts(target) or (weapon is DefenseWeapon and target not in allowed):
					continue
				var lower := maxf(float(part - 1) / parts, (last + interval - (_clock - delta)) / delta)
				var previous := weapon.registry.previous_position(target)
				var a := previous.lerp(target.global_position, lower)
				var b := previous.lerp(target.global_position, fraction)
				var clipped_start := start.lerp(finish, clampf(lower * parts - (part - 1), 0.0, 1.0))
				if AbilityGeometry.segment_distance(Vector2.ZERO, clipped_start - a, finish - b) <= contact + TargetRegistry.hit_radius(target):
					var event := weapon.damage_snapshot(values)
					event.knockback = global_position.direction_to(target.global_position) * weapon.owner_stats.resolve(&"knockback", values.knockback)
					weapon.effects_system.impact(finish, event, weapon.effect_snapshots(values), target)
					_last_hits[id] = time
			start = finish


func _draw() -> void:
	if weapon.ability.delivery == AbilityData.Delivery.AURA:
		draw_circle(Vector2.ZERO, _aura_radius, Color(weapon.ability.projectile_color, 0.14))
		draw_arc(Vector2.ZERO, _aura_radius, 0, TAU, 64, weapon.ability.projectile_color, 2)
		return
	var values := weapon.current_values()
	var spin := signf(weapon.owner_stats.resolve(&"orbit_speed", values.orbit_speed))
	for point: Vector2 in _points:
		var tangent := point.normalized().orthogonal() * spin
		var trail := weapon.ability.detail_texture
		if trail != null and LocaleSettings.initialize(get_tree()).enabled(LocaleSettings.EFFECTS):
			var inner := weapon.owner_stats.resolve(&"area", values.orbit_radius)
			var outer := weapon.owner_stats.resolve(&"area", values.orbit_outer_radius)
			var behind := point.normalized().rotated(-spin * 0.08) * AbilityGeometry.orbit_radius(inner, outer, _angle - spin * 0.08)
			draw_set_transform(point, (point - behind).angle())
			draw_texture_rect(trail, Rect2(-38, -6, 38, 12), false)
		var art := weapon.ability.weapon_art
		if art != null and art.texture != null:
			var angle := tangent.angle()
			draw_set_transform(point + art.offset.rotated(angle), angle, Vector2.ONE * art.sprite_scale)
			draw_texture(art.texture, -art.texture.get_size() / 2)
			continue
		draw_set_transform(Vector2.ZERO)
		draw_line(point - tangent * 15, point + tangent * 15, Color("253d35"), 9, true)
		draw_line(point - tangent * 13, point + tangent * 13, Color("c8d9d1"), 5, true)
