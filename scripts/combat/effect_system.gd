class_name EffectSystem
extends Node2D
## Timers advance in simulation time. Each target owns its status and source records.

signal ability_sampled(id: StringName, metric: StringName, value: int)

const STATUS_ICONS := {
	EffectData.Kind.BURNING: preload("res://assets/effects/status_burning.png"),
	EffectData.Kind.POISON: preload("res://assets/effects/status_poison.png"),
	EffectData.Kind.STUN: preload("res://assets/effects/status_stun.png"),
	EffectData.Kind.SLOW: preload("res://assets/effects/status_slow.png"),
	EffectData.Kind.ARMOR_REDUCTION: preload("res://assets/effects/status_armor_reduction.png"),
}

class Status:
	extends RefCounted
	var stacks: int = 1
	var effect: EffectSnapshot
	var source: DamageEvent
	var remaining: float
	var next_tick: float
	var poison_sources: Dictionary[String, DamageEvent] = {}

class TargetEffects:
	extends RefCounted
	var target: HealthComponent
	var statuses: Dictionary[String, Status] = {}

var registry: TargetRegistry
var rng := RandomNumberGenerator.new()
var _targets: Dictionary[int, TargetEffects] = {}
var _settings: LocaleSettings


func _ready() -> void:
	process_physics_priority = -100
	_settings = LocaleSettings.initialize(get_tree())
	_settings.changed.connect(_settings_changed)


func _settings_changed(key: StringName) -> void:
	if key == LocaleSettings.EFFECTS:
		queue_redraw()


func impact(point: Vector2, event: DamageEvent, effects: Array[EffectSnapshot], direct_target: HealthComponent = null, hit_ids: Dictionary = {}) -> bool:
	var explosion: EffectSnapshot
	for effect: EffectSnapshot in effects:
		if effect.kind == EffectData.Kind.EXPLOSION and _applies(effect):
			explosion = effect
			break
	if explosion != null:
		var direct_hit := false
		var team: int = HealthComponent.Team.ENEMY if event.source_team == HealthComponent.Team.ALLY else HealthComponent.Team.ALLY
		for target: HealthComponent in registry.nearby(point, explosion.radius + registry.maximum_radius, event.allowed_categories, team):
			if target.global_position.distance_to(point) <= explosion.radius + target.target_radius:
				var blast := event.snapshot()
				if explosion.overrides_attack_damage:
					blast.damage = explosion.amount
				blast.damage *= 1 - target.resistance(EffectData.Kind.EXPLOSION)
				if _apply_once(target, blast, effects, point, hit_ids) and target == direct_target:
					direct_hit = true
		if _settings.enabled(LocaleSettings.EFFECTS):
			var flash := ExplosionFlash.new()
			flash.position = to_local(point)
			flash.radius = explosion.radius
			add_child(flash)
		return direct_hit
	if direct_target != null:
		return _apply_once(direct_target, event, effects, point, hit_ids)
	return false


func _apply_once(target: HealthComponent, event: DamageEvent, effects: Array[EffectSnapshot], point: Vector2, hit_ids: Dictionary) -> bool:
	if hit_ids.has(target.get_instance_id()) or (event.target_filter.is_valid() and not event.target_filter.call(target)):
		return false
	hit_ids[target.get_instance_id()] = true
	return _apply(target, event, effects, point)


func _apply(target: HealthComponent, event: DamageEvent, effects: Array[EffectSnapshot], point: Vector2) -> bool:
	if not TargetRegistry.eligible(target) or target.team == event.source_team or (target.category & event.allowed_categories) == 0 or not target.damage_enabled or target.invulnerability_remaining > 0:
		return false
	target.receive(event)
	if not target.last_hit_accepted or not target.is_alive():
		return target.last_hit_accepted
	# Resource order is deterministic: a debuff affects subsequent effects in this hit.
	for effect: EffectSnapshot in effects:
		if effect.kind == EffectData.Kind.EXPLOSION or not _applies(effect):
			continue
		var factor := 1 - target.resistance(effect.kind)
		if factor <= 0:
			continue
		match effect.kind:
			EffectData.Kind.DAMAGE:
				var extra := event.snapshot()
				extra.damage = effect.amount * factor
				extra.knockback = Vector2.ZERO
				target.receive(extra)
			EffectData.Kind.KNOCKBACK:
				var direction := point.direction_to(target.global_position)
				if direction.is_zero_approx():
					direction = event.knockback.normalized() if not event.knockback.is_zero_approx() else Vector2.UP
				target.apply_knockback(direction * effect.amount)
			EffectData.Kind.BURNING, EffectData.Kind.POISON, EffectData.Kind.SLOW, EffectData.Kind.STUN, EffectData.Kind.ARMOR_REDUCTION:
				_add_status(target, event, effect, factor)
		if not target.is_alive():
			break
	return true


func _applies(effect: EffectSnapshot) -> bool:
	return effect.chance >= 1 or (effect.chance > 0 and rng.randf() < effect.chance)


func _add_status(target: HealthComponent, source: DamageEvent, effect: EffectSnapshot, factor: float) -> void:
	var snapshot := effect.copy()
	if effect.kind == EffectData.Kind.STUN:
		snapshot.duration *= factor
	else:
		snapshot.amount *= factor
	if snapshot.duration <= 0 or (effect.kind != EffectData.Kind.STUN and snapshot.amount <= 0):
		return
	var id := target.get_instance_id()
	var active: TargetEffects = _targets.get(id)
	if active == null:
		active = TargetEffects.new()
		active.target = target
		_targets[id] = active
		target.died.connect(_on_target_died.bind(id))
	var key := str(effect.kind)
	if effect.kind not in [EffectData.Kind.POISON, EffectData.Kind.STUN]:
		key += "/" + source.source_key()
	var status: Status = active.statuses.get(key)
	if status == null:
		status = Status.new()
		status.next_tick = snapshot.interval
		active.statuses[key] = status
	elif effect.kind == EffectData.Kind.POISON:
		status.stacks += 1
		snapshot.amount += status.effect.amount
		snapshot.interval = maxf(snapshot.interval, status.effect.interval)
		snapshot.duration = maxf(snapshot.duration, status.remaining)
		status.next_tick = snapshot.interval
	elif effect.kind == EffectData.Kind.SLOW and status.remaining > snapshot.duration:
		return
	elif effect.kind == EffectData.Kind.ARMOR_REDUCTION:
		snapshot.amount = maxf(snapshot.amount, status.effect.amount)
		snapshot.duration = maxf(snapshot.duration, status.remaining)
	status.effect = snapshot
	status.source = source.snapshot()
	if effect.kind == EffectData.Kind.POISON:
		var source_key := source.source_key()
		var previous: DamageEvent = status.poison_sources.get(source_key)
		status.source.damage = effect.amount * factor
		if previous != null:
			status.source.damage += previous.damage
		status.poison_sources[source_key] = status.source
	status.remaining = snapshot.duration
	if effect.kind in [EffectData.Kind.SLOW, EffectData.Kind.ARMOR_REDUCTION, EffectData.Kind.STUN]:
		_refresh_target(active)


func active_statuses_for(target: HealthComponent, kind: int = -1) -> int:
	var active: TargetEffects = _targets.get(target.get_instance_id())
	if active == null:
		return 0
	var count := 0
	for status: Status in active.statuses.values():
		if kind < 0 or status.effect.kind == kind:
			count += status.stacks
	return count


func active_burns_for(target: HealthComponent) -> int:
	return active_statuses_for(target, EffectData.Kind.BURNING)


func _on_target_died(_event: DamageEvent, id: int) -> void:
	_clear_target(id)


func _clear_target(id: int) -> void:
	var active: TargetEffects = _targets.get(id)
	if active == null:
		return
	_targets.erase(id)
	if is_instance_valid(active.target):
		active.target.died.disconnect(_on_target_died.bind(id))
		active.target.set_effect_source(StringName("effects_%d" % get_instance_id()), 0, 0, false)


func _refresh_target(active: TargetEffects) -> void:
	var speed := 1.0
	var armor_reduction := 0.0
	var stunned := false
	for status: Status in active.statuses.values():
		match status.effect.kind:
			EffectData.Kind.SLOW:
				speed *= 1 - clampf(status.effect.amount, 0, 1)
			EffectData.Kind.ARMOR_REDUCTION:
				armor_reduction += status.effect.amount
			EffectData.Kind.STUN:
				stunned = true
	active.target.set_effect_source(StringName("effects_%d" % get_instance_id()), 1 - speed, armor_reduction, stunned)


func _physics_process(delta: float) -> void:
	if get_tree().paused or not is_finite(delta) or delta <= 0:
		return
	for id: int in _targets.keys():
		var active: TargetEffects = _targets.get(id)
		if active == null:
			continue
		if not is_instance_valid(active.target):
			_targets.erase(id)
			continue
		var target := active.target
		var changed := false
		for key: String in active.statuses.keys():
			if not TargetRegistry.eligible(target):
				break
			var status: Status = active.statuses[key]
			var lived := minf(delta, status.remaining)
			status.remaining -= delta
			if status.effect.kind in [EffectData.Kind.BURNING, EffectData.Kind.POISON]:
				status.next_tick -= lived
				while status.next_tick <= 0.000001 and TargetRegistry.eligible(target):
					var tick := DamageEvent.new(status.effect.amount, status.source.source_team, status.source.source_id)
					tick.source_instance_id = status.source.source_instance_id
					tick.source_display_name = status.source.source_display_name
					if status.poison_sources.size() > 1:
						tick.source_contributions.assign(status.poison_sources.values())
					tick.allowed_categories = status.source.allowed_categories
					target.receive(tick)
					status.next_tick += status.effect.interval
			if status.remaining <= 0.000001:
				active.statuses.erase(key)
				changed = true
		if not TargetRegistry.eligible(target) or active.statuses.is_empty():
			_clear_target(id)
		elif changed:
			_refresh_target(active)
	queue_redraw()


func _exit_tree() -> void:
	for id: int in _targets.keys():
		_clear_target(id)


func _draw() -> void:
	if not _settings.enabled(LocaleSettings.EFFECTS):
		return
	for active: TargetEffects in _targets.values():
		if not TargetRegistry.eligible(active.target):
			continue
		var center := to_local(active.target.global_position)
		var radius := active.target.target_radius
		var drawn := {}
		for status: Status in active.statuses.values():
			if drawn.has(status.effect.kind) or not STATUS_ICONS.has(status.effect.kind):
				continue
			drawn[status.effect.kind] = true
		var point := center + Vector2(-11 * drawn.size(), -radius - 22)
		for kind: EffectData.Kind in drawn:
			draw_texture_rect(STATUS_ICONS[kind], Rect2(point, Vector2(22, 22)), false)
			point.x += 22
