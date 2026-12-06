class_name Projectile
extends Node2D
## Swept ray delivery prevents tunnelling. Independent from its original owner.

var direction: Vector2 = Vector2.RIGHT
var speed: float = 500.0
var remaining_lifetime: float = 2.0
var remaining_pierce: int = 0
var remaining_bounces: int = 0
var bounce_range: float = 0.0
var homing_strength: float = 0.0
var homing_target: HealthComponent
var target_filter: Callable
var registry: TargetRegistry
var _hit_targets: Dictionary[int, bool] = {}
var event: DamageEvent
var effects: Array[EffectSnapshot] = []
var effects_system: EffectSystem
var color: Color = Color("f6da82")
var visual_radius: float = 3.0


func _ready() -> void:
	add_to_group("projectiles")
	if target_filter.is_valid():
		event.target_filter = target_filter
	queue_redraw()


func _physics_process(delta: float) -> void:
	var travel_time: float = maxf(0, minf(delta, remaining_lifetime))
	remaining_lifetime -= delta
	_steer(travel_time)
	var finish := global_position + direction * speed * travel_time
	var from: Vector2 = global_position
	var excluded: Array[RID] = []
	var mask: int = 1 | 16 if event.source_team == HealthComponent.Team.ALLY else 1 | 8 | 32
	while from != finish:
		var query := PhysicsRayQueryParameters2D.create(from, finish, mask, excluded)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		query.hit_from_inside = true
		var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			break
		var collider: Object = hit.collider
		if collider is HitboxComponent:
			excluded.append(collider.get_rid())
			var target: Variant = collider.receiver
			from = hit.position
			if not _can_hit(target):
				continue
			var id: int = target.get_instance_id()
			if effects_system != null:
				effects_system.impact(from, event, effects, target, _hit_targets)
			else:
				target.receive(event)
			_hit_targets[id] = true
			if remaining_pierce > 0:
				remaining_pierce -= 1
				continue
			if remaining_bounces > 0:
				var next_target := _nearest_target(from)
				if next_target != null:
					remaining_bounces -= 1
					homing_target = next_target
					var next_direction := from.direction_to(next_target.global_position)
					if not next_direction.is_zero_approx():
						direction = next_direction
						finish = from + direction * from.distance_to(finish)
						queue_redraw()
					continue
		elif effects_system != null:
			effects_system.impact(hit.position, event, effects, null, _hit_targets)
		global_position = hit.position
		queue_free()
		return
	global_position = finish
	if remaining_lifetime <= 0:
		queue_free()


func _steer(travel_time: float) -> void:
	if homing_strength <= 0 or travel_time <= 0:
		return
	if not _can_hit(homing_target):
		homing_target = _nearest_target(global_position)
	if homing_target == null:
		return
	var offset := homing_target.global_position - global_position
	if not offset.is_zero_approx():
		direction = Vector2.from_angle(rotate_toward(direction.angle(), offset.angle(), homing_strength * travel_time))
		queue_redraw()


func _can_hit(target: Variant) -> bool:
	return (
		TargetRegistry.eligible(target) and not target.is_queued_for_deletion()
		and target.team == _opposing_team() and (target.category & event.allowed_categories) != 0
		and not _hit_targets.has(target.get_instance_id())
		and (not event.target_filter.is_valid() or event.target_filter.call(target))
	)


func _opposing_team() -> int:
	return HealthComponent.Team.ENEMY if event.source_team == HealthComponent.Team.ALLY else HealthComponent.Team.ALLY


func _nearest_target(point: Vector2) -> HealthComponent:
	if not is_instance_valid(registry) or bounce_range <= 0:
		return null
	var result: HealthComponent
	var distance: float = bounce_range * bounce_range
	for target: HealthComponent in registry.nearby(point, bounce_range, event.allowed_categories, _opposing_team()):
		var candidate: float = point.distance_squared_to(target.global_position)
		if candidate <= distance and _can_hit(target):
			result = target
			distance = candidate
	return result


func _draw() -> void:
	if visual_radius > 4:
		draw_circle(Vector2.ZERO, visual_radius + 3, Color(color, 0.25))
		draw_circle(Vector2.ZERO, visual_radius, color)
		draw_circle(-direction * 2, visual_radius * 0.5, color.lightened(0.4))
		return
	draw_line(-direction * 8, direction * 5, color.darkened(0.5), 7, true)
	draw_line(-direction * 8, direction * 5, color, 3, true)
