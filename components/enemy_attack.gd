class_name EnemyAttack
extends Node
## A normal enemy has exactly one active attack state machine.

enum Phase { IDLE, WINDUP, RECOVERY }

var actor: EnemyController
var cooldown_remaining: float = 0.0
var recovery_remaining: float = 0.0
var windup_remaining: float = -1.0
var attack_direction := Vector2.UP
var _pending_target: HealthComponent
var _cancelled: bool = false
var _contact_remaining: float = 0.0
var _pending_attack: AttackData


func attack_data() -> AttackData:
	# Keep the complete started attack through windup and recovery.
	if busy() and _pending_attack != null:
		return _pending_attack
	if actor.data is BossData and actor.boss_phase == 2:
		return (actor.data as BossData).second_attack
	return actor.data.attack


func busy() -> bool:
	return windup_remaining >= 0 or recovery_remaining > 0


func phase() -> Phase:
	if windup_remaining >= 0:
		return Phase.WINDUP
	return Phase.RECOVERY if recovery_remaining > 0 else Phase.IDLE


func saved_target() -> HealthComponent:
	return _pending_target if is_instance_valid(_pending_target) else null


func _track_attack_target() -> void:
	if TargetRegistry.eligible(_pending_target):
		var offset := _pending_target.global_position - actor.global_position
		if not offset.is_zero_approx():
			attack_direction = offset.normalized()


func can_reach(target: HealthComponent) -> bool:
	if not TargetRegistry.eligible(target):
		return false
	var config := attack_data()
	var reach: float = config.attack_range + actor.data.collision_radius + target.target_radius
	if actor.global_position.distance_to(target.global_position) > reach:
		return false
	return not config.requires_line_of_sight or actor.navigation.has_line_of_sight(actor.global_position, target)


func _physics_process(delta: float) -> void:
	if get_tree().paused or not actor.simulation_enabled or not actor.health.is_alive():
		return
	cooldown_remaining = maxf(0, cooldown_remaining - delta)
	recovery_remaining = maxf(0, recovery_remaining - delta)
	_contact_remaining = maxf(0, _contact_remaining - delta)
	_apply_contact()
	if windup_remaining >= 0:
		_track_attack_target()
		# Losing a target cancels this attack, even if it returns before impact.
		_cancelled = _cancelled or not can_reach(saved_target())
		windup_remaining -= delta
		if windup_remaining <= 0:
			windup_remaining = -1
			if not _cancelled:
				_execute(_pending_target)
			# Failed attacks still complete recovery before following the AI target.
			recovery_remaining = _pending_attack.recovery
		return
	if cooldown_remaining <= 0 and recovery_remaining <= 0 and can_reach(actor.target if is_instance_valid(actor.target) else null):
		_pending_target = actor.target
		_pending_attack = attack_data()
		_cancelled = false
		attack_direction = actor.look_direction
		_track_attack_target()
		windup_remaining = _pending_attack.windup
		# Cooldown is measured between attack starts; recovery can extend it.
		cooldown_remaining = actor.stats.value(&"cooldown", _pending_attack.cooldown)


func _execute(target: HealthComponent) -> void:
	var config := _pending_attack
	var event := DamageEvent.new(actor.stats.value(&"damage", config.damage), HealthComponent.Team.ENEMY, actor.data.id)
	if config.kind == AttackData.Kind.RANGED:
		var projectile := Projectile.new()
		projectile.event = event
		projectile.direction = attack_direction
		projectile.speed = config.projectile_speed
		projectile.remaining_lifetime = config.projectile_lifetime
		projectile.color = Color("e99172")
		projectile.position = actor.global_position + projectile.direction * (actor.data.collision_radius + 4)
		actor.projectile_parent.add_child(projectile)
	elif config.kind == AttackData.Kind.MELEE:
		target.receive(event)


func _apply_contact() -> void:
	if not actor.data.contact_damage_enabled or _contact_remaining > 0:
		return
	var player: HealthComponent = actor.registry.player
	if not TargetRegistry.eligible(player):
		return
	if actor.global_position.distance_to(player.global_position) > actor.data.collision_radius + player.target_radius + 3:
		return
	var event := DamageEvent.new(actor.data.contact_damage, HealthComponent.Team.ENEMY, StringName("%s_contact" % actor.data.id))
	event.allowed_categories = HealthComponent.Category.PLAYER
	player.receive(event)
	_contact_remaining = actor.data.contact_interval
