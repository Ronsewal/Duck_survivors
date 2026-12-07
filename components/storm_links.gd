class_name StormLinks
extends Node2D

var ability: AbilityData
var registry: TargetRegistry
var effects_system: EffectSystem
var event: DamageEvent
var axis: Vector2
var width: float
var flash_duration: float
var link_duration: float
var flash_points: PackedVector2Array
var endpoints: Array[HealthComponent]
var struck: Dictionary
var _elapsed: float = 0.0
var _last_endpoints := PackedVector2Array()


func _ready() -> void:
	process_physics_priority = 10
	for target: HealthComponent in endpoints:
		_last_endpoints.append(target.global_position)
	_test_links(0.0)


func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if _elapsed < link_duration:
		_test_links(minf(1.0, (link_duration - _elapsed) / delta))
	_elapsed += delta
	if _elapsed >= maxf(flash_duration, link_duration):
		queue_free()
	queue_redraw()


func _test_links(step: float) -> void:
	if link_duration <= 0.0:
		return
	var half_width := width * 0.5
	for index: int in range(1, endpoints.size()):
		var a := endpoints[index - 1]
		var b := endpoints[index]
		if not TargetRegistry.eligible(a) or not TargetRegistry.eligible(b):
			continue
		var from_a := _last_endpoints[index - 1]
		var from_b := _last_endpoints[index]
		var to_a := from_a.lerp(a.global_position, step)
		var to_b := from_b.lerp(b.global_position, step)
		var center := (from_a + from_b) * 0.5
		var reach := maxf(center.distance_to(from_a), maxf(center.distance_to(to_a), center.distance_to(to_b)))
		for target: HealthComponent in registry.swept_enemies(center, reach + half_width):
			if struck.has(target.get_instance_id()) or not event.target_filter.call(target):
				continue
			var previous := registry.previous_position(target) if step > 0.0 else target.global_position
			var current := previous.lerp(target.global_position, step)
			if AbilityGeometry.swept_segment_hits(from_a, from_b, to_a, to_b, previous, current, half_width + TargetRegistry.hit_radius(target)):
				effects_system.impact(target.global_position, event.snapshot(), [], target, struck)
	for index: int in endpoints.size():
		if TargetRegistry.eligible(endpoints[index]):
			_last_endpoints[index] = endpoints[index].global_position


func _draw() -> void:
	var tint := ability.projectile_color
	if _elapsed < link_duration:
		for index: int in range(1, endpoints.size()):
			var a := endpoints[index - 1]
			var b := endpoints[index]
			if not TargetRegistry.eligible(a) or not TargetRegistry.eligible(b):
				continue
			var start := to_local(a.global_position)
			var finish := to_local(b.global_position)
			draw_line(start, finish, Color(tint, 0.55), width, true)
			draw_line(start, finish, tint.lightened(0.65), 2.0, true)
			_draw_node(start)
			_draw_node(finish)
	if _elapsed < flash_duration:
		for index: int in range(1, flash_points.size()):
			var start := to_local(flash_points[index - 1])
			var finish := to_local(flash_points[index])
			var bend := (finish - start).normalized().orthogonal() * minf(4.0, width * 0.25)
			var zigzag := PackedVector2Array([start, start.lerp(finish, 0.33) + bend, start.lerp(finish, 0.66) - bend, finish])
			draw_polyline(zigzag, Color(tint, 0.7), 5.0, true)
			draw_polyline(zigzag, tint.lightened(0.7), 2.0, true)
		if ability.emitter_texture != null:
			draw_set_transform(to_local(flash_points[0]), axis.angle(), Vector2.ONE * ability.emitter_scale)
			draw_texture(ability.emitter_texture, -ability.emitter_exit)


func _draw_node(point: Vector2) -> void:
	if ability.phase_texture == null:
		draw_circle(point, width * 0.5, ability.projectile_color.lightened(0.5))
	else:
		var size := Vector2.ONE * width * 1.6
		draw_texture_rect(ability.phase_texture, Rect2(point - size * 0.5, size), false)
