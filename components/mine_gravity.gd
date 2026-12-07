class_name MineGravity
extends Node
## Resolve all contributions together after attack fields and before their blasts.

var _targets: Dictionary[HealthComponent, Vector2] = {}
var _caps: Dictionary[HealthComponent, float] = {}
var _offsets: Dictionary[HealthComponent, Array] = {}
var _finishing: Array[Callable] = []


func _ready() -> void:
	process_physics_priority = 20


func pull(target: HealthComponent, center: Vector2, speed: float, delta: float) -> void:
	var offset := center - target.global_position
	var resistance := 1.0 - target.resistance(EffectData.Kind.KNOCKBACK)
	var motion := offset.limit_length(speed * resistance * delta)
	_targets[target] = _targets.get(target, Vector2.ZERO) + motion
	_caps[target] = maxf(_caps.get(target, 0.0), speed * delta)
	if not _offsets.has(target):
		_offsets[target] = []
	_offsets[target].append(offset)


func finish(explode: Callable) -> void:
	_finishing.append(explode)


func _physics_process(_delta: float) -> void:
	for target: HealthComponent in _targets:
		if TargetRegistry.eligible(target):
			var actor := target.get_parent() as EnemyController
			var displacement := _targets[target].limit_length(_caps[target])
			for offset: Vector2 in _offsets[target]:
				var projection := displacement.dot(offset)
				if projection > offset.length_squared():
					displacement *= offset.length_squared() / projection
			if not displacement.is_zero_approx():
				actor.move_and_collide(displacement)
	if not _targets.is_empty():
		(get_parent() as TargetRegistry)._reindex()
	_targets.clear()
	_caps.clear()
	_offsets.clear()
	for explode: Callable in _finishing:
		if explode.is_valid():
			explode.call()
	_finishing.clear()
