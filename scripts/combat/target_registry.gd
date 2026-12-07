class_name TargetRegistry
extends Node
## Central broad phase. Moving targets are indexed once per physics tick.

const CELL_SIZE: float = 128.0
var _targets: Dictionary[int, HealthComponent] = {}
var _buckets: Dictionary[Vector2i, Array] = {}
var player: HealthComponent
var maximum_radius: float = 0.0
var _positions: Dictionary[int, Vector2] = {}
var _previous_positions: Dictionary[int, Vector2] = {}
var _maximum_motion: float = 0.0


func _ready() -> void:
	process_physics_priority = 5


func register(target: HealthComponent) -> void:
	var key: int = target.get_instance_id()
	if _targets.has(key):
		return
	_targets[key] = target
	_positions[key] = target.global_position
	if target.category == HealthComponent.Category.PLAYER:
		player = target
	target.tree_exiting.connect(_unregister.bind(key), CONNECT_ONE_SHOT)
	_reindex()


func _unregister(key: int) -> void:
	_targets.erase(key)
	_positions.erase(key)
	_previous_positions.erase(key)
	if not is_instance_valid(player) or player.get_instance_id() == key:
		player = null
	# Queries can run before the next physics reindex, so remove cached references now.
	for cell: Vector2i in _buckets.keys():
		var bucket: Array = _buckets[cell]
		for index: int in range(bucket.size() - 1, -1, -1):
			var candidate: Variant = bucket[index]
			if not is_instance_valid(candidate) or candidate.get_instance_id() == key:
				bucket.remove_at(index)
		if bucket.is_empty():
			_buckets.erase(cell)


func _physics_process(_delta: float) -> void:
	_previous_positions = _positions.duplicate()
	_maximum_motion = 0.0
	for key: int in _targets:
		var target := _targets[key]
		if eligible(target):
			_positions[key] = target.global_position
			_maximum_motion = maxf(_maximum_motion, previous_position(target).distance_to(target.global_position))
	_reindex()


func _reindex() -> void:
	_buckets.clear()
	maximum_radius = 0
	for target: HealthComponent in _targets.values():
		if not eligible(target):
			continue
		maximum_radius = maxf(maximum_radius, maxf(target.target_radius, hit_radius(target)))
		var cell := Vector2i((target.global_position / CELL_SIZE).floor())
		if not _buckets.has(cell):
			_buckets[cell] = []
		_buckets[cell].append(target)


static func eligible(target: Variant) -> bool:
	return is_instance_valid(target) and target is HealthComponent and target.is_inside_tree() and target.is_alive() and target.targetable


static func hit_radius(target: HealthComponent) -> float:
	var enemy := target.get_parent() as EnemyController
	return enemy.data.hitbox_radius if enemy != null else target.target_radius


func previous_position(target: HealthComponent) -> Vector2:
	return _previous_positions.get(target.get_instance_id(), target.global_position)


func swept_enemies(center: Vector2, radius: float) -> Array[HealthComponent]:
	return nearby(center, radius + maximum_radius + _maximum_motion, HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY)


func targets(categories: int, team: int) -> Array[HealthComponent]:
	var result: Array[HealthComponent] = []
	for target: HealthComponent in _targets.values():
		if eligible(target) and target.team == team and (target.category & categories) != 0:
			result.append(target)
	return result


func living_count(categories: int, team: int) -> int:
	# Wave completion includes temporarily untargetable living actors too.
	var count: int = 0
	for target: HealthComponent in _targets.values():
		if is_instance_valid(target) and target.is_inside_tree() and target.is_alive() and target.team == team and (target.category & categories) != 0:
			count += 1
	return count


func nearby(position: Vector2, radius: float, categories: int, team: int) -> Array[HealthComponent]:
	var result: Array[HealthComponent] = []
	var minimum := Vector2i(((position - Vector2.ONE * radius) / CELL_SIZE).floor())
	var maximum := Vector2i(((position + Vector2.ONE * radius) / CELL_SIZE).floor())
	for x: int in range(minimum.x, maximum.x + 1):
		for y: int in range(minimum.y, maximum.y + 1):
			for candidate: Variant in _buckets.get(Vector2i(x, y), []):
				# Freed objects cannot be assigned to a typed HealthComponent variable.
				if not eligible(candidate):
					continue
				var target: HealthComponent = candidate
				if target.team == team and (target.category & categories) != 0 and position.distance_squared_to(target.global_position) <= radius * radius:
					result.append(target)
	return result


func nearest(position: Vector2, radius: float, categories: int, team: int) -> HealthComponent:
	var best: HealthComponent
	var distance: float = radius * radius
	for target: HealthComponent in nearby(position, radius, categories, team):
		var candidate: float = position.distance_squared_to(target.global_position)
		if candidate <= distance:
			best = target
			distance = candidate
	return best
