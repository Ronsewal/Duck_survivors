class_name HealthComponent
extends Node2D

signal health_changed(current: float, maximum: float)
signal damaged(event: DamageEvent, actual_damage: float, critical: bool)
signal died(event: DamageEvent)
signal knocked_back(impulse: Vector2)
signal stun_changed(stunned: bool)

enum Team { ALLY, ENEMY, NEUTRAL }
enum Category { PLAYER = 1, ENEMY = 2, BUILDING = 4, SOLDIER = 8 }
const MOBILE_ALLIES: int = Category.PLAYER | Category.SOLDIER

var state: EntityState
var stats: StatBlock
var team: Team = Team.ALLY
var category: Category = Category.PLAYER
var target_radius: float = 20.0
var targetable: bool = true
var damage_enabled: bool = true
var invulnerability_remaining: float = 0.0
var effect_resistances: Dictionary[int, float] = {}
var stunned: bool = false
var last_hit_accepted: bool = false
var _effect_sources: Dictionary[StringName, Dictionary] = {}
var _seen_events: Dictionary[int, bool] = {}
var _rng := RandomNumberGenerator.new()
var _death_emitted: bool = false


func configure(entity_state: EntityState, stat_block: StatBlock, faction: Team, target_category: Category, seed_value: int = 1) -> void:
	state = entity_state
	stats = stat_block
	team = faction
	category = target_category
	_rng.seed = seed_value
	stats.changed.connect(_refresh_maximum)
	_refresh_maximum()


func _physics_process(delta: float) -> void:
	invulnerability_remaining = maxf(0, invulnerability_remaining - delta)


func is_alive() -> bool:
	return state != null and state.health > 0


func receive(event: DamageEvent) -> float:
	last_hit_accepted = false
	if event == null or not is_alive() or event.source_team == team or (event.allowed_categories & category) == 0:
		return 0
	if not is_finite(event.damage) or event.damage < 0 or not event.knockback.is_finite():
		return 0
	var event_id: int = event.get_instance_id()
	if _seen_events.has(event_id):
		return 0
	_seen_events[event_id] = true
	if not damage_enabled or invulnerability_remaining > 0:
		return 0
	if _rng.randf() < stats.value(&"dodge_chance"):
		return 0
	last_hit_accepted = true
	var critical: bool = _rng.randf() < clampf(event.critical_chance, 0, stats.limits.maximum_critical_chance)
	var amount: float = event.damage * (maxf(1, event.critical_multiplier) if critical else 1.0)
	amount *= 1.0 - stats.value(&"armor")
	if not is_finite(amount):
		return 0
	var actual: float = minf(state.health, amount)
	state.health = maxf(0, state.health - actual)
	health_changed.emit(state.health, state.max_health)
	damaged.emit(event, actual, critical)
	if not event.knockback.is_zero_approx():
		apply_knockback(event.knockback)
	if state.health <= 0 and not _death_emitted:
		_death_emitted = true
		targetable = false
		died.emit(event)
	return actual


func resistance(kind: int) -> float:
	return clampf(effect_resistances.get(kind, 0.0), 0, 1)


func apply_knockback(impulse: Vector2) -> void:
	if not is_alive() or not targetable or not damage_enabled or invulnerability_remaining > 0:
		return
	var resisted := impulse * (1.0 - resistance(EffectData.Kind.KNOCKBACK))
	if not resisted.is_zero_approx():
		knocked_back.emit(resisted)


func set_effect_source(source: StringName, slow: float, armor_reduction: float, stun: bool) -> void:
	if slow == 0 and armor_reduction == 0 and not stun:
		_effect_sources.erase(source)
	else:
		_effect_sources[source] = {"slow": slow, "armor": armor_reduction, "stun": stun}
	var speed_multiplier := 1.0
	var armor_points := 0.0
	var any_stun := false
	for values: Dictionary in _effect_sources.values():
		speed_multiplier *= 1.0 - values.slow
		armor_points += values.armor
		any_stun = any_stun or values.stun
	var modifiers: Array[StatModifier] = []
	if speed_multiplier < 1.0:
		modifiers.append(StatModifier.new(&"movement_speed", maxf(stats.limits.minimum_slowed_speed_fraction, speed_multiplier), StatModifier.Operation.MULTIPLIER))
	if armor_points > 0:
		modifiers.append(StatModifier.new(&"armor_reduction", armor_points))
	if modifiers.is_empty():
		stats.remove_source(&"status_effects")
	else:
		stats.set_source(&"status_effects", modifiers)
	if stunned != any_stun:
		stunned = any_stun
		stun_changed.emit(stunned)


func self_destruct(event: DamageEvent) -> void:
	if not is_alive() or _death_emitted:
		return
	state.health = 0
	targetable = false
	_death_emitted = true
	health_changed.emit(0, state.max_health)
	died.emit(event)


func restore_full() -> void:
	state.health = state.max_health
	_death_emitted = false
	targetable = true
	health_changed.emit(state.health, state.max_health)


func heal(amount: float) -> float:
	if not is_alive() or not damage_enabled or not is_finite(amount) or amount <= 0:
		return 0
	var actual: float = minf(amount, state.max_health - state.health)
	state.health += actual
	health_changed.emit(state.health, state.max_health)
	return actual


func _refresh_maximum() -> void:
	state.max_health = stats.value(&"max_health", state.max_health)
	state.health = minf(state.health, state.max_health)
	health_changed.emit(state.health, state.max_health)
