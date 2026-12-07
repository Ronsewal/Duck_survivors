class_name KnockbackChain
extends Node2D
## Track the real displacement of enemies pushed by one swing.

const TRANSFER := 0.72
const TRACK_TIME := 0.65

var registry: TargetRegistry
var event: DamageEvent
var visited: Dictionary[int, bool] = {}
var motions: Array[Dictionary] = []


func _ready() -> void:
	process_physics_priority = 1


func track(target: HealthComponent, force: float, jumps: int) -> void:
	visited[target.get_instance_id()] = true
	if jumps > 0 and force > 0:
		motions.append({"target": target, "point": target.global_position, "force": force, "jumps": jumps, "time": TRACK_TIME})


func _physics_process(delta: float) -> void:
	var pending := motions
	motions = []
	for motion: Dictionary in pending:
		if not TargetRegistry.eligible(motion.target) or motion.time <= 0:
			continue
		var target: HealthComponent = motion.target
		var start: Vector2 = motion.point
		var finish := target.global_position
		motion.time -= delta
		motion.point = finish
		var direction := start.direction_to(finish)
		var other := _contact(target, start, finish, direction)
		if other == null:
			motions.append(motion)
			continue
		var force: float = motion.force * TRANSFER
		var outward := finish.direction_to(other.global_position)
		if outward.is_zero_approx() or outward.dot(direction) <= 0:
			outward = direction
		target.apply_knockback(-outward * motion.force)
		other.apply_knockback(outward * force)
		track(other, force * (1.0 - other.resistance(EffectData.Kind.KNOCKBACK)), motion.jumps - 1)
	if motions.is_empty():
		queue_free()


func _contact(target: HealthComponent, start: Vector2, finish: Vector2, direction: Vector2) -> HealthComponent:
	if direction.is_zero_approx():
		return null
	var reach := start.distance_to(finish) * 0.5 + target.target_radius + registry.maximum_radius
	var first: HealthComponent
	var earliest := INF
	for other: HealthComponent in registry.nearby(start.lerp(finish, 0.5), reach, event.allowed_categories, target.team):
		if visited.has(other.get_instance_id()) or (event.target_filter.is_valid() and not event.target_filter.call(other)):
			continue
		var along := (other.global_position - start).dot(direction)
		if along <= 0 or along >= earliest:
			continue
		var closest := Geometry2D.get_closest_point_to_segment(other.global_position, start, finish)
		if closest.distance_to(other.global_position) <= target.target_radius + other.target_radius:
			first = other
			earliest = along
	return first
