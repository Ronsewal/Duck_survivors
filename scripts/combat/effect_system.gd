class_name EffectSystem
extends Node2D

class BurningStatus:
	extends RefCounted
	var target: HealthComponent
	var effect: EffectSnapshot
	var source: DamageEvent
	var remaining: float
	var next_tick: float

var registry: TargetRegistry
var rng := RandomNumberGenerator.new()
var _burns: Dictionary[String, BurningStatus] = {}


func impact(point: Vector2, event: DamageEvent, effects: Array[EffectSnapshot], direct_target: HealthComponent = null) -> void:
	var explosion: EffectSnapshot
	for effect: EffectSnapshot in effects:
		if effect.kind == EffectData.Kind.EXPLOSION and rng.randf() < effect.chance:
			explosion = effect
			break
	if explosion != null:
		var team: int = HealthComponent.Team.ENEMY if event.source_team == HealthComponent.Team.ALLY else HealthComponent.Team.ALLY
		for target: HealthComponent in registry.nearby(point, explosion.radius + registry.maximum_radius, event.allowed_categories, team):
			if target.global_position.distance_to(point) <= explosion.radius + target.target_radius:
				var blast := event.snapshot()
				if explosion.amount > 0:
					blast.damage = explosion.amount
				_apply(target, blast, effects)
		var flash := ExplosionFlash.new()
		flash.position = to_local(point)
		flash.radius = explosion.radius
		add_child(flash)
	elif direct_target != null:
		_apply(direct_target, event, effects)


func _apply(target: HealthComponent, event: DamageEvent, effects: Array[EffectSnapshot]) -> void:
	if not TargetRegistry.eligible(target) or target.team == event.source_team or not target.damage_enabled or target.invulnerability_remaining > 0:
		return
	var actual: float = target.receive(event)
	if (event.damage > 0 and actual <= 0) or not target.is_alive():
		return
	for effect: EffectSnapshot in effects:
		if effect.kind == EffectData.Kind.EXPLOSION or rng.randf() >= effect.chance:
			continue
		match effect.kind:
			EffectData.Kind.DAMAGE:
				var extra := event.snapshot()
				extra.damage = effect.amount
				target.receive(extra)
			EffectData.Kind.BURNING:
				var key := "%d/%d/%s/burning" % [target.get_instance_id(), event.source_instance_id, event.source_id]
				if _burns.has(key):
					_burns[key].remaining = effect.duration
					_burns[key].effect = effect
				else:
					var status := BurningStatus.new()
					status.target = target
					status.effect = effect
					status.source = event.snapshot()
					status.remaining = effect.duration
					status.next_tick = effect.interval
					_burns[key] = status


func active_burns_for(target: HealthComponent) -> int:
	var count: int = 0
	for status: BurningStatus in _burns.values():
		if status.target == target:
			count += 1
	return count


func _physics_process(delta: float) -> void:
	for key: String in _burns.keys():
		var status: BurningStatus = _burns[key]
		if not TargetRegistry.eligible(status.target):
			_burns.erase(key)
			continue
		status.next_tick -= minf(delta, status.remaining)
		status.remaining -= delta
		while status.next_tick <= 0.00001:
			var tick := DamageEvent.new(status.effect.amount, status.source.source_team, status.source.source_id)
			tick.source_instance_id = status.source.source_instance_id
			tick.allowed_categories = status.source.allowed_categories
			status.target.receive(tick)
			status.next_tick += status.effect.interval
		if status.remaining <= 0:
			_burns.erase(key)
	queue_redraw()


func _draw() -> void:
	for status: BurningStatus in _burns.values():
		if TargetRegistry.eligible(status.target):
			var point := to_local(status.target.global_position) + Vector2(0, -status.target.target_radius - 7)
			draw_circle(point, 5, Color("e8a35a"))
			draw_circle(point + Vector2(0, -4), 3, Color("f6d38c"))
