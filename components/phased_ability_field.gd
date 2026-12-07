class_name PhasedAbilityField
extends AbilityField

const EPSILON := 0.000001

var ability: AbilityData
var values: AbilityLevelData
var source: AutoWeapon
var first_axis: Vector2
var scan_turn: float
var scan_duration: float
var arm_time: float
var fuse_radius: float
var pull_radius: float
var pull_duration: float
var gravity: MineGravity
var wide_duration: float
var core_duration: float
var core_range: float
var finish_damage: float
var _elapsed: float
var _pull_remaining := -1.0
var _next_tick := 0
var _breath_hits: Dictionary[int, int] = {}
var _beam_hits: int = 0
var _finished_target: bool = false


static func applies(delivery_type: AbilityData.Delivery, rank: AbilityLevelData) -> bool:
	match delivery_type:
		AbilityData.Delivery.BEAM:
			return rank.beam_flash_duration > 0.0 or rank.beam_scan_duration > 0.0
		AbilityData.Delivery.DEPLOYABLE:
			return rank.deployable_kind == AbilityLevelData.DeployableKind.MINE and rank.mine_trigger_radius > 0.0
		AbilityData.Delivery.MELEE:
			return rank.breath_ticks > 0
	return false


func configure(weapon: AutoWeapon, rank: AbilityLevelData, aim: Vector2) -> void:
	super.configure(weapon, rank, aim)
	ability = weapon.ability
	values = rank
	first_axis = aim
	process_physics_priority = 10
	var stats := weapon.owner_stats
	match delivery:
		AbilityData.Delivery.BEAM:
			scan_duration = stats.resolve(&"duration", values.beam_scan_duration) if values.beam_scan_duration > 0.0 else 0.0
			remaining = scan_duration if scan_duration > 0.0 else stats.resolve(&"duration", values.beam_flash_duration)
			if scan_duration > 0.0:
				source = weapon
				scan_turn = _choose_scan_turn(weapon)
		AbilityData.Delivery.DEPLOYABLE:
			arm_time = stats.resolve(&"duration", values.mine_arm_time)
			fuse_radius = stats.resolve(&"area", values.mine_trigger_radius)
			pull_radius = stats.resolve(&"area", values.mine_pull_radius)
			pull_duration = stats.resolve(&"duration", values.mine_pull_duration) if values.mine_pull_duration > 0.0 else 0.0
			event.target_filter = AbilityTargeting.accepts_type.bind(ability.targets_ground, false)
		AbilityData.Delivery.MELEE:
			source = weapon
			var authored_total := values.duration + values.breath_core_duration
			var duration_scale := stats.resolve(&"duration", authored_total) / authored_total
			wide_duration = values.duration * duration_scale
			core_duration = values.breath_core_duration * duration_scale
			core_range = stats.resolve(&"range", values.breath_core_range)
			finish_damage = stats.resolve(&"damage", values.breath_finish_damage)
			remaining = wide_duration + core_duration
	if source != null and not source.owner_health.died.is_connected(_source_died):
		source.owner_health.died.connect(_source_died, CONNECT_ONE_SHOT)


func _choose_scan_turn(weapon: AutoWeapon) -> float:
	var hero := weapon.owner_health.global_position
	var origin := weapon.attack_origin(first_axis)
	for aim: Dictionary in weapon.find_aims(AbilityData.Targeting.NEAREST, values, 2147483647):
		var bearing := hero.direction_to(aim.position)
		if bearing.is_zero_approx():
			continue
		var angle := absf(rad_to_deg(first_axis.angle_to(bearing)))
		if angle >= values.beam_scan_min_degrees - EPSILON and angle <= values.beam_scan_max_degrees + EPSILON:
			return first_axis.angle_to(origin.direction_to(aim.position))
	return 0.0


func start() -> void:
	queue_redraw()
	match delivery:
		AbilityData.Delivery.BEAM:
			_hit_beam(global_position, global_position, 0.0, 0.0, 1.0, 1.0)
			if scan_duration <= 0.0:
				effects_system.ability_sampled.emit(ability.id, &"targets per beam", _beam_hits)
		AbilityData.Delivery.MELEE:
			_step_breath(global_position, global_position, 0.0, 0.0, 1.0)
		AbilityData.Delivery.DEPLOYABLE:
			if arm_time <= EPSILON:
				if _fuse_contact(1.0, 1.0) <= 1.0:
					_trigger_mine(1.0)


func _physics_process(delta: float) -> void:
	if _finished or is_queued_for_deletion():
		return
	if delivery == AbilityData.Delivery.DEPLOYABLE:
		_step_mine(delta)
		queue_redraw()
		return
	if (scan_duration > 0.0 or delivery == AbilityData.Delivery.MELEE):
		if not is_instance_valid(source) or source.is_queued_for_deletion() or not source.enabled or not source.owner_health.is_alive() or not source.owner_health.damage_enabled:
			retire()
			return
		var previous := global_position
		var next := source.attack_origin(first_axis)
		var progress := minf(1.0, (remaining - _elapsed) / delta)
		if scan_duration > 0.0:
			var before := scan_turn * (_elapsed / scan_duration)
			var after := scan_turn * ((_elapsed + delta * progress) / scan_duration)
			_hit_beam(previous, previous.lerp(next, progress), before, after, 0.0, progress)
			direction = first_axis.rotated(after)
		else:
			_step_breath(previous, next, _elapsed, minf(remaining, _elapsed + delta), delta)
		global_position = next
	_elapsed += delta
	queue_redraw()
	if _elapsed >= remaining - EPSILON:
		if scan_duration > 0.0:
			effects_system.ability_sampled.emit(ability.id, &"targets per sweep", _beam_hits)
		elif core_duration > 0.0:
			effects_system.ability_sampled.emit(ability.id, &"breaths with a finishing hit", int(_finished_target))
		retire()


func _hit_beam(start: Vector2, finish: Vector2, before: float, after: float, from_time: float, to_time: float) -> void:
	var half_width := beam_width * 0.5
	# Short chords approximate the arc within a fraction of one world unit.
	var parts := maxi(1, ceili(absf(after - before) / minf(0.08, sqrt(0.4 / beam_length))))
	for target: HealthComponent in registry.swept_enemies((start + finish) * 0.5, beam_length + half_width + start.distance_to(finish) * 0.5):
		if not _can_hit(target, _struck):
			continue
		var reach := TargetRegistry.hit_radius(target) + half_width
		var previous := registry.previous_position(target)
		var current := target.global_position
		var a := start
		var b := a + first_axis.rotated(before) * beam_length
		var p := previous.lerp(current, from_time)
		for part: int in range(1, parts + 1):
			var fraction := float(part) / parts
			var next_a := start.lerp(finish, fraction)
			var axis := first_axis.rotated(lerpf(before, after, fraction))
			var next_b := next_a + axis * beam_length
			var next_p := previous.lerp(current, lerpf(from_time, to_time, fraction))
			if AbilityGeometry.swept_segment_hits(a, b, next_a, next_b, p, next_p, reach):
				_beam_hits += int(_hit(target, event.damage, axis, _struck))
				break
			a = next_a
			b = next_b
			p = next_p


func _step_breath(start: Vector2, finish: Vector2, before: float, after: float, step: float) -> void:
	var total_ticks := values.breath_ticks + (values.breath_core_ticks + 1 if core_duration > 0.0 else 0)
	while _next_tick < total_ticks:
		var wide := _next_tick < values.breath_ticks
		var finishing := _next_tick == total_ticks - 1 and core_duration > 0.0
		var time := wide_duration * _next_tick / values.breath_ticks if wide else wide_duration + core_duration * (_next_tick - values.breath_ticks) / values.breath_core_ticks
		if time > after + EPSILON:
			break
		var fraction := clampf((time - before) / step, 0.0, 1.0) if after > 0.0 else 1.0
		_breath_tick(start.lerp(finish, fraction), fraction, wide, finishing)
		_next_tick += 1


func _breath_tick(origin: Vector2, fraction: float, wide: bool, finishing: bool) -> void:
	var length := radius if wide else core_range
	var angle := swing_angle if wide else deg_to_rad(values.breath_core_degrees)
	var struck := {}
	for target: HealthComponent in registry.swept_enemies(origin, length):
		if not _can_hit(target, struck, origin):
			continue
		var previous := registry.previous_position(target)
		var point := previous.lerp(target.global_position, fraction)
		if not AbilityGeometry.sector_intersects(point - origin, TargetRegistry.hit_radius(target), first_axis, length, angle):
			continue
		var id := target.get_instance_id()
		if finishing and _breath_hits.get(id, 0) != values.breath_ticks + values.breath_core_ticks:
			continue
		if _hit(target, finish_damage if finishing else event.damage, first_axis, struck):
			if finishing:
				_finished_target = true
				_finish_flash(target.global_position)
			else:
				_breath_hits[id] = _breath_hits.get(id, 0) + 1


func _step_mine(delta: float) -> void:
	var before := _elapsed
	_elapsed += delta
	if _pull_remaining < 0.0:
		var start := maxf(0.0, (arm_time - before) / delta)
		var end := minf(1.0, (remaining - before) / delta)
		var contact := _fuse_contact(start, end) if start <= end + EPSILON else INF
		if contact <= 1.0 + EPSILON:
			_trigger_mine(clampf(contact, 0.0, 1.0))
			delta *= maxf(0.0, 1.0 - contact)
		elif _elapsed >= remaining - EPSILON:
			retire()
	if _pull_remaining < 0.0 or _finished:
		return
	var step := minf(delta, _pull_remaining)
	for target: HealthComponent in registry.nearby(global_position, pull_radius, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY):
		var actor := target.get_parent() as EnemyController
		if _can_hit(target, {}) and actor != null and not actor.data is BossData:
			gravity.pull(target, global_position, values.mine_pull_speed, step)
	_pull_remaining -= step
	if _pull_remaining <= EPSILON:
		set_physics_process(false)
		gravity.finish(_explode)


func _fuse_contact(start: float, end: float) -> float:
	var first := INF
	for target: HealthComponent in registry.swept_enemies(global_position, fuse_radius):
		if not _can_hit(target, {}):
			continue
		var previous := registry.previous_position(target)
		var from := previous.lerp(target.global_position, start) - global_position
		if from.length_squared() <= fuse_radius * fuse_radius:
			return start
		var travel := previous.lerp(target.global_position, end) - global_position - from
		if travel.is_zero_approx():
			continue
		var projection := from.dot(travel)
		var discriminant := projection * projection - travel.length_squared() * (from.length_squared() - fuse_radius * fuse_radius)
		if discriminant >= 0.0:
			var fraction := (-projection - sqrt(discriminant)) / travel.length_squared()
			if fraction >= 0.0 and fraction <= 1.0:
				first = minf(first, lerpf(start, end, fraction))
	return first


func _trigger_mine(contact: float) -> void:
	effects_system.ability_sampled.emit(ability.id, &"mine triggers", 1)
	if pull_duration <= 0.0:
		_explode(contact)
		return
	gravity = registry.get_node_or_null("MineGravity") as MineGravity
	if gravity == null:
		gravity = MineGravity.new()
		gravity.name = "MineGravity"
		registry.add_child(gravity)
	_pull_remaining = pull_duration


func _explode(contact: float = 1.0) -> void:
	if _finished:
		return
	var struck := {}
	for target: HealthComponent in registry.swept_enemies(global_position, radius):
		var point := registry.previous_position(target).lerp(target.global_position, contact)
		if _can_hit(target, struck) and global_position.distance_to(point) <= radius + TargetRegistry.hit_radius(target):
			_hit(target, event.damage, global_position.direction_to(point), struck)
	var flash := ExplosionFlash.new()
	flash.radius = radius
	flash.position = position
	flash.visible = LocaleSettings.initialize(get_tree()).enabled(LocaleSettings.EFFECTS)
	get_parent().add_child(flash)
	retire()


func _can_hit(target: HealthComponent, struck: Dictionary, origin: Vector2 = Vector2.INF) -> bool:
	return TargetRegistry.eligible(target) and not struck.has(target.get_instance_id()) and event.target_filter.call(target) and (
		not require_sight or AbilityTargeting.has_sight_from(self, global_position if origin == Vector2.INF else origin, target.global_position, exclude))


func _hit(target: HealthComponent, damage: float, axis: Vector2, struck: Dictionary) -> bool:
	var hit := event.snapshot()
	hit.damage = damage
	hit.knockback = axis * knockback
	return effects_system.impact(target.global_position, hit, effects, target, struck)


func _finish_flash(point: Vector2) -> void:
	if ability.detail_texture == null or not LocaleSettings.initialize(get_tree()).enabled(LocaleSettings.EFFECTS):
		return
	var spark := Sprite2D.new()
	spark.texture = ability.detail_texture
	spark.scale = Vector2.ONE * 0.65
	spark.position = get_parent().to_local(point)
	spark.add_to_group(LocaleSettings.OPTIONAL_EFFECTS_GROUP)
	get_parent().add_child(spark)
	var tween := spark.create_tween()
	tween.tween_property(spark, "modulate:a", 0.0, 0.2)
	tween.tween_callback(spark.queue_free)


func _draw() -> void:
	match delivery:
		AbilityData.Delivery.BEAM:
			_draw_beam()
		AbilityData.Delivery.DEPLOYABLE:
			_draw_mine()
		AbilityData.Delivery.MELEE:
			_draw_breath()


func _draw_beam() -> void:
	draw_line(Vector2.ZERO, direction * beam_length, Color(color, 0.4), beam_width, true)
	draw_circle(Vector2.ZERO, beam_width * 0.5, Color(color, 0.4))
	draw_circle(direction * beam_length, beam_width * 0.5, Color(color, 0.4))
	draw_set_transform(Vector2.ZERO, direction.angle())
	if ability.phase_texture != null:
		draw_texture_rect(ability.phase_texture, Rect2(0.0, -beam_width * 0.5, beam_length, beam_width), false, Color(1.0, 1.0, 1.0, 0.65))
	else:
		draw_line(Vector2.ZERO, Vector2.RIGHT * beam_length, color.lightened(0.7), beam_width * 0.25, true)
	if ability.emitter_texture != null:
		draw_set_transform(Vector2.ZERO, direction.angle(), Vector2.ONE * ability.emitter_scale)
		draw_texture(ability.emitter_texture, -ability.emitter_exit)


func _draw_mine() -> void:
	var state := 2 if _pull_remaining >= 0.0 else int(_elapsed >= arm_time - EPSILON)
	if state == 2:
		draw_circle(Vector2.ZERO, pull_radius, Color(color, 0.12))
		draw_arc(Vector2.ZERO, pull_radius, 0, TAU, 48, Color(color, 0.7), 2.0, true)
		draw_arc(Vector2.ZERO, radius, 0, TAU, 48, Color("ffd078"), 2.0, true)
		if ability.detail_texture != null and LocaleSettings.initialize(get_tree()).enabled(LocaleSettings.EFFECTS):
			var progress := fposmod(_elapsed * 2.5, 1.0)
			for index: int in 6:
				var bearing := Vector2.from_angle(index * TAU / 6)
				draw_set_transform(bearing * lerpf(pull_radius, 12.0, progress), bearing.angle() + PI)
				draw_texture_rect(ability.detail_texture, Rect2(-9, -9, 18, 18), false)
			draw_set_transform(Vector2.ZERO)
	elif state == 1:
		draw_arc(Vector2.ZERO, fuse_radius, 0, TAU, 36, Color(color, 0.55), 1.5, true)
	var size := Vector2.ONE * (radius * 2.0 / 3.0)
	if ability.phase_texture != null:
		var frame := Vector2(ability.phase_texture.get_width() / 3.0, ability.phase_texture.get_height())
		var pivot := ability.phase_pivot / frame * size
		draw_texture_rect_region(ability.phase_texture, Rect2(-pivot, size), Rect2(Vector2(state * frame.x, 0), frame))
	else:
		draw_circle(Vector2.ZERO, size.x * 0.38, color.darkened(0.55))
		draw_circle(Vector2.ZERO, size.x * 0.15, color if state > 0 else color.darkened(0.3))


func _draw_breath() -> void:
	var wide := core_duration <= 0.0 or _elapsed < wide_duration
	var length := radius if wide else core_range
	var angle := swing_angle if wide else deg_to_rad(values.breath_core_degrees)
	var tint := color if wide else Color("fff2ce")
	var points := PackedVector2Array([Vector2.ZERO])
	for index: int in 33:
		points.append(first_axis.rotated(lerpf(-angle * 0.5, angle * 0.5, index / 32.0)) * length)
	if angle >= TAU - EPSILON:
		draw_circle(Vector2.ZERO, length, Color(tint, 0.22))
		draw_arc(Vector2.ZERO, length, 0.0, TAU, 48, Color(tint, 0.72), 1.5, true)
	else:
		draw_colored_polygon(points, Color(tint, 0.22))
		draw_polyline(points, Color(tint, 0.72), 1.5, true)
		draw_line(points[-1], Vector2.ZERO, Color(tint, 0.72), 1.5, true)
	var texture := ability.phase_texture if wide else ability.secondary_phase_texture
	if texture != null:
		var frame := Vector2(float(texture.get_width()) / ability.phase_frames, texture.get_height())
		var index := posmod(floori((_elapsed if wide else _elapsed - wide_duration) * ability.phase_fps), ability.phase_frames)
		var scale := Vector2(length / (frame.x - ability.phase_pivot.x), length * sin(minf(PI, angle) * 0.5) * 2.0 / frame.y)
		draw_set_transform(Vector2.ZERO, first_axis.angle())
		var opacity := 0.5 if wide else 0.66
		draw_texture_rect_region(texture, Rect2(-ability.phase_pivot * scale, frame * scale), Rect2(Vector2(index * frame.x, 0.0), frame), Color(1.0, 1.0, 1.0, opacity))
