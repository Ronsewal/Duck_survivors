class_name EnemyAttack
extends Node
## A normal enemy has exactly one active attack state machine.

enum Phase { IDLE, WINDUP, RECOVERY, CHARGE }

var actor: EnemyController
var cooldown_remaining: float = 0.0
var recovery_remaining: float = 0.0
var windup_remaining: float = -1.0
var attack_direction := Vector2.UP
var _pending_target: HealthComponent
var _cancelled: bool = false
var _contact_remaining: Dictionary[int, float] = {}
var _pending_attack: AttackData
var charge_remaining: float = 0.0
var charge_blocked: bool = false
var _charge_position := Vector2.ZERO
var _charge_hits: Dictionary[int, bool] = {}
var _charge_event: DamageEvent


func attack_data() -> AttackData:
	# Keep the complete started attack through windup and recovery.
	if busy() and _pending_attack != null:
		return _pending_attack
	if actor.data is BossData:
		return (actor.data as BossData).attack_for_phase(actor.boss_phase)
	return actor.data.attack


func busy() -> bool:
	return windup_remaining >= 0 or recovery_remaining > 0 or charge_remaining > 0


func phase() -> Phase:
	if charge_remaining > 0:
		return Phase.CHARGE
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
	if (target.category & _target_categories()) == 0 or target.team != HealthComponent.Team.ALLY:
		return false
	var reach := config.reach_from_center(actor.data.collision_radius) + target.target_radius
	if actor.global_position.distance_to(target.global_position) > reach:
		return false
	return not config.requires_line_of_sight or actor.navigation.has_line_of_sight(actor.global_position, target)


func _physics_process(delta: float) -> void:
	if get_tree().paused or not actor.simulation_enabled or not actor.health.is_alive() or not is_finite(delta) or delta < 0:
		return
	cooldown_remaining = maxf(0, cooldown_remaining - delta)
	recovery_remaining = maxf(0, recovery_remaining - delta)
	for id: int in _contact_remaining.keys():
		_contact_remaining[id] -= delta
		if _contact_remaining[id] <= 0:
			_contact_remaining.erase(id)
	if actor.health.stunned:
		interrupt()
		return
	_apply_contact()
	if charge_remaining > 0:
		_apply_charge_damage()
		charge_remaining = maxf(0, charge_remaining - delta)
		if charge_blocked or charge_remaining <= 0:
			charge_remaining = 0
			recovery_remaining = _pending_attack.recovery
		return
	if windup_remaining >= 0:
		if _pending_attack.kind != AttackData.Kind.CHARGE:
			_track_attack_target()
		# Losing a target cancels this attack, even if it returns before impact.
		if _pending_attack.kind == AttackData.Kind.CHARGE:
			_cancelled = _cancelled or not TargetRegistry.eligible(saved_target())
		else:
			_cancelled = _cancelled or not can_reach(saved_target())
		windup_remaining -= delta
		if windup_remaining <= 0:
			windup_remaining = -1
			if not _cancelled:
				_execute(_pending_target)
			# Failed attacks still complete recovery before following the AI target.
			if charge_remaining <= 0:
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
	actor.queue_redraw()


func _execute(target: HealthComponent) -> void:
	var config := _pending_attack
	var event := DamageEvent.new(actor.stats.value(&"damage", config.damage), HealthComponent.Team.ENEMY, actor.data.id)
	event.source_instance_id = actor.health.get_instance_id()
	event.allowed_categories = _target_categories()
	_play_cue(config)
	if config.kind == AttackData.Kind.RANGED:
		ArtFeedback.muzzle_flash(actor, attack_direction * (actor.data.collision_radius + 4), attack_direction.angle(), Color("e99172"))
		for i: int in config.projectile_count:
			var angle := 0.0
			if config.projectile_count > 1:
				angle = deg_to_rad(config.spread_degrees) * (float(i) / (config.projectile_count - 1) - 0.5)
			var projectile := Projectile.new()
			projectile.direction = attack_direction.rotated(angle)
			projectile.event = event.snapshot()
			projectile.event.knockback = projectile.direction * config.knockback
			projectile.speed = config.projectile_speed
			projectile.remaining_lifetime = config.projectile_lifetime
			projectile.color = Color("e99172")
			projectile.texture = config.projectile_texture
			projectile.visual_radius = config.projectile_radius
			projectile.position = actor.projectile_parent.to_local(actor.global_position + projectile.direction * (actor.data.collision_radius + 4))
			actor.projectile_parent.add_child(projectile)
	elif config.kind == AttackData.Kind.MELEE:
		event.knockback = attack_direction * config.knockback
		target.receive(event)
	elif config.kind in [AttackData.Kind.AREA, AttackData.Kind.SUICIDE]:
		for victim: HealthComponent in actor.registry.nearby(actor.global_position, config.area_radius + actor.registry.maximum_radius, event.allowed_categories, HealthComponent.Team.ALLY):
			if actor.global_position.distance_to(victim.global_position) <= config.area_radius + victim.target_radius and (not config.requires_line_of_sight or actor.navigation.has_line_of_sight(actor.global_position, victim)):
				var hit := event.snapshot()
				hit.knockback = actor.global_position.direction_to(victim.global_position) * config.knockback
				victim.receive(hit)
		if LocaleSettings.initialize(actor.get_tree()).enabled(LocaleSettings.EFFECTS):
			var flash := ExplosionFlash.new()
			flash.position = actor.projectile_parent.to_local(actor.global_position)
			flash.radius = config.area_radius
			actor.projectile_parent.add_child(flash)
		if config.kind == AttackData.Kind.SUICIDE:
			actor.health.self_destruct(event)
	elif config.kind == AttackData.Kind.CHARGE:
		_charge_event = event
		_charge_event.knockback = attack_direction * config.knockback
		charge_remaining = config.dash_duration()
		charge_blocked = false
		_charge_position = actor.global_position
		_charge_hits.clear()


func _play_cue(config: AttackData) -> void:
	if config.attack_sound != null:
		var audio := AudioStreamPlayer2D.new()
		audio.stream = config.attack_sound
		audio.bus = LocaleSettings.SOUND_BUS
		audio.position = actor.projectile_parent.to_local(actor.global_position)
		audio.finished.connect(audio.queue_free)
		actor.projectile_parent.add_child(audio)
		audio.play()
	if config.attack_visual != null and LocaleSettings.initialize(actor.get_tree()).enabled(LocaleSettings.EFFECTS):
		var cue := config.attack_visual.instantiate()
		if cue is Node2D:
			cue.position = actor.projectile_parent.to_local(actor.global_position)
			cue.rotation = attack_direction.angle()
			cue.add_to_group(LocaleSettings.OPTIONAL_EFFECTS_GROUP)
			actor.projectile_parent.add_child(cue)
		else:
			cue.free()


func _target_categories() -> int:
	return (HealthComponent.MOBILE_ALLIES if actor.data.can_attack_player else 0) | (HealthComponent.Category.BUILDING if actor.data.can_attack_buildings else 0)


func charge_velocity(delta: float) -> Vector2:
	if charge_remaining <= 0 or delta <= 0:
		return Vector2.ZERO
	return attack_direction * _pending_attack.charge_speed * minf(delta, charge_remaining) / delta


func _apply_charge_damage() -> void:
	var finish := actor.global_position
	var midpoint := (_charge_position + finish) / 2
	var radius := _charge_position.distance_to(finish) / 2 + actor.data.collision_radius + actor.registry.maximum_radius
	for victim: HealthComponent in actor.registry.nearby(midpoint, radius, _target_categories(), HealthComponent.Team.ALLY):
		if _charge_hits.has(victim.get_instance_id()):
			continue
		var closest := finish
		if not _charge_position.is_equal_approx(finish):
			closest = Geometry2D.get_closest_point_to_segment(victim.global_position, _charge_position, finish)
		if closest.distance_to(victim.global_position) <= actor.data.collision_radius + victim.target_radius + 1:
			_charge_hits[victim.get_instance_id()] = true
			victim.receive(_charge_event.snapshot())
	_charge_position = finish


func interrupt() -> void:
	if windup_remaining < 0 and charge_remaining <= 0:
		return
	windup_remaining = -1
	charge_remaining = 0
	_cancelled = true
	recovery_remaining = _pending_attack.recovery if _pending_attack != null else 0
	actor.queue_redraw()


func _apply_contact() -> void:
	if not actor.data.contact_damage_enabled:
		return
	var radius := actor.data.collision_radius + 3
	var victims := actor.registry.nearby(actor.global_position, radius + actor.registry.maximum_radius, HealthComponent.Category.SOLDIER, HealthComponent.Team.ALLY)
	var player: HealthComponent = actor.registry.player
	if TargetRegistry.eligible(player):
		victims.append(player)
	for victim: HealthComponent in victims:
		var id := victim.get_instance_id()
		if _contact_remaining.has(id) or actor.global_position.distance_to(victim.global_position) > radius + victim.target_radius:
			continue
		var event := DamageEvent.new(actor.data.contact_damage, HealthComponent.Team.ENEMY, StringName("%s_contact" % actor.data.id))
		event.allowed_categories = HealthComponent.MOBILE_ALLIES
		victim.receive(event)
		_contact_remaining[id] = actor.data.contact_interval
