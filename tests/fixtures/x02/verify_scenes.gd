extends SceneTree
## godot --headless --fixed-fps 60 --script res://tests/fixtures/x02/verify_scenes.gd

const Arena := preload("res://tests/fixtures/x02/ability_fixture.gd")
const EXPECTED_TARGETS := {
	"delivery_projectile": [0, 1],
	"delivery_area": [0, 1],
	"delivery_aura": [0, 1, 2],
	"delivery_orbit": [0, 1, 2],
	"delivery_chain": [0, 1, 2],
	"delivery_beam": [0, 1],
	"delivery_deployable": [0, 1],
	"targeting_nearest": [0],
	"targeting_farthest": [3],
	"targeting_random": [],
	"targeting_highest_health": [1],
	"targeting_lowest_health": [2],
	"targeting_movement_direction": [0],
	"targeting_random_direction": [],
	"targeting_self": [0],
	"targeting_random_position": [],
	"targeting_enemy_cluster": [1, 2, 3],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var failures := 0
	for scenario: String in EXPECTED_TARGETS:
		var failure: String = await _verify_scene(scenario)
		if failure.is_empty():
			print("PASS %s" % scenario)
		else:
			failures += 1
			printerr("FAIL %s: %s" % [scenario, failure])
	print("%d/%d fixtures passed" % [EXPECTED_TARGETS.size() - failures, EXPECTED_TARGETS.size()])
	quit(1 if failures > 0 else 0)


func _verify_scene(scenario: String) -> String:
	seed(202)
	var packed := load("res://tests/fixtures/x02/%s.tscn" % scenario) as PackedScene
	if packed == null:
		return "Missing scene"
	var instance := packed.instantiate()
	var arena := instance as Arena
	if arena == null:
		instance.free()
		return "Scene does not use the common ability arena"
	root.add_child(arena)
	var targets: Array[HealthComponent] = []
	for child: Node in arena.get_children():
		if child is EnemyController:
			targets.append(child.health)
	var failure := _validate_ability(arena.weapon.ability, scenario)
	if failure.is_empty():
		if EXPECTED_TARGETS[scenario].is_empty():
			failure = await _verify_random_attacks(arena, targets)
		else:
			failure = await _verify_hits(arena, targets, EXPECTED_TARGETS[scenario])
	arena.queue_free()
	await process_frame
	return failure


func _validate_ability(ability: AbilityData, scenario: String) -> String:
	if scenario.begins_with("delivery_"):
		var delivery_name := scenario.trim_prefix("delivery_").to_upper()
		if ability.delivery != AbilityData.Delivery.get(delivery_name, -1):
			return "Expected delivery %s" % delivery_name
	else:
		var targeting_name := scenario.trim_prefix("targeting_").to_upper()
		if ability.targeting != AbilityData.Targeting.get(targeting_name, -1):
			return "Expected targeting %s" % targeting_name
	return ", ".join(ability.validate())


func _verify_hits(arena: Arena, targets: Array[HealthComponent], expected: Array) -> String:
	# Set the movement direction through the same step the player uses during input.
	if arena.targeting == AbilityData.Targeting.MOVEMENT_DIRECTION:
		arena.player.step_movement(Vector2.UP, 1.0 / 60.0)
	await _advance(85)
	var damaged: Array[int] = []
	for index: int in targets.size():
		var state := targets[index].state
		if state.health < state.max_health:
			damaged.append(index)
	if damaged != expected:
		return "Expected target indices %s, got %s" % [expected, damaged]
	if arena.delivery_fixture and arena.delivery == AbilityData.Delivery.PROJECTILE:
		return await _verify_burning(arena, targets)
	if arena.delivery_fixture and arena.delivery in [AbilityData.Delivery.AREA, AbilityData.Delivery.BEAM]:
		return await _verify_day(arena)
	return ""


func _verify_burning(arena: Arena, targets: Array[HealthComponent]) -> String:
	var previous_health: Array[float] = []
	for index: int in [0, 1]:
		if arena.effects.active_burns_for(targets[index]) != 1:
			return "The projectile impact did not apply Burning to target %d" % index
		previous_health.append(targets[index].state.health)
	var shots := arena.weapon.shot_count
	_toggle_day(arena)
	await _advance(65)
	if arena.weapon.shot_count != shots:
		return "A new projectile spawned during Day"
	for index: int in [0, 1]:
		if targets[index].state.health >= previous_health[index]:
			return "Burning did not tick on target %d" % index
	return ""


func _verify_day(arena: Arena) -> String:
	var attack := await _next_attack(arena) as AbilityField
	if attack == null:
		return "Expected a live temporary attack before entering Day"
	var shots := arena.weapon.shot_count
	_toggle_day(arena)
	if not attack.is_queued_for_deletion() or attack.visible:
		return "The temporary attack stayed active on entering Day"
	await _advance(110)
	if arena.weapon.shot_count != shots or arena.attack_nodes.get_child_count() != 0:
		return "Attacks spawned during Day"
	_toggle_day(arena)
	if await _next_attack(arena) == null:
		return "Attacks did not resume after entering Night"
	return ""


func _verify_random_attacks(arena: Arena, targets: Array[HealthComponent]) -> String:
	var samples: Array[Vector2] = []
	var values := arena.weapon.current_values()
	var sample_count := 8 if arena.targeting == AbilityData.Targeting.RANDOM else 3
	for index: int in sample_count:
		var attack: Node = await _next_attack(arena)
		match arena.targeting:
			AbilityData.Targeting.RANDOM:
				var shot := attack as Projectile
				if shot == null or not _aimed_at_reachable_target(shot, targets, arena.player.global_position, values.attack_range):
					return "Projectile did not aim at any target within the search radius"
				if not is_equal_approx(shot.speed, values.projectile_speed):
					return "The projectile speed did not match the ability level"
				samples.append(shot.direction)
			AbilityData.Targeting.RANDOM_DIRECTION:
				var beam := attack as AbilityField
				if beam == null or beam.delivery != AbilityData.Delivery.BEAM or not beam.direction.is_normalized():
					return "Expected a beam shot in a valid direction"
				if not is_equal_approx(beam.beam_length, values.beam_length) or not is_equal_approx(beam.beam_width, values.beam_width):
					return "The beam dimensions did not match the ability level"
				samples.append(beam.direction)
			AbilityData.Targeting.RANDOM_POSITION:
				var field := attack as AbilityField
				if field == null or field.delivery != AbilityData.Delivery.AREA:
					return "Expected an area at the selected position"
				var center := field.global_position
				if not center.is_finite() or center.distance_to(arena.player.global_position) > values.attack_range:
					return "Area center fell outside the search radius"
				if not is_equal_approx(field.radius, values.area_radius) or field.remaining <= 0.0:
					return "The area did not use its configured radius and duration"
				samples.append(center)
	for sample: Vector2 in samples:
		if not samples[0].is_equal_approx(sample):
			return ""
	return "All %d seeded attacks picked the same aim" % sample_count


func _aimed_at_reachable_target(shot: Projectile, targets: Array[HealthComponent], origin: Vector2, attack_range: float) -> bool:
	for target: HealthComponent in targets:
		if origin.distance_to(target.global_position) > attack_range:
			continue
		var direction := shot.global_position.direction_to(target.global_position)
		if shot.direction.dot(direction) > 0.999:
			return true
	return false


func _next_attack(arena: Arena) -> Node:
	var previous_count := arena.weapon.shot_count
	for tick: int in 110:
		await physics_frame
		if arena.weapon.shot_count > previous_count:
			return arena.attack_nodes.get_child(-1) if arena.attack_nodes.get_child_count() > 0 else null
	return null


func _advance(ticks: int) -> void:
	for tick: int in ticks:
		await physics_frame


func _toggle_day(arena: Arena) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_T
	event.pressed = true
	arena._unhandled_key_input(event)
