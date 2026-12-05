extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var stats := StatBlock.new({&"damage": 100.0, &"amount": 1.0})
	stats.set_source(&"flat", [StatModifier.new(&"damage", 20)])
	stats.set_source(&"percent_a", [StatModifier.new(&"damage", 0.1, StatModifier.Operation.PERCENT)])
	stats.set_source(&"percent_b", [StatModifier.new(&"damage", 0.2, StatModifier.Operation.PERCENT)])
	stats.set_source(&"multiply", [StatModifier.new(&"damage", 2, StatModifier.Operation.MULTIPLIER)])
	check.call(is_equal_approx(stats.value(&"damage"), 312), "Stats apply flat, summed percentages and multipliers in order")
	stats.set_source(&"flat", [StatModifier.new(&"damage", 20)])
	check.call(is_equal_approx(stats.value(&"damage"), 312), "Reapplying a source replaces it without duplication")
	stats.remove_source(&"flat")
	check.call(is_equal_approx(stats.value(&"damage"), 260), "Removing a source reverses its full contribution")
	check.call(not stats.set_source(&"multiply", [StatModifier.new(&"damage", NAN)]) and is_equal_approx(stats.value(&"damage"), 260), "Invalid source update is atomic and leaves prior stats intact")
	var external := StatModifier.new(&"damage", 5)
	stats.set_source(&"isolated", [external])
	external.amount = 500
	check.call(is_equal_approx(stats.value(&"damage"), 273), "Runtime modifier input is copied defensively")
	stats = StatBlock.new({&"armor": 3.0, &"dodge_chance": 3.0, &"critical_chance": 3.0, &"cooldown": -1.0, &"amount": 3.9, &"pierce": 2.9, &"max_health": -1.0})
	check.call(is_equal_approx(stats.value(&"armor"), 0.9) and is_equal_approx(stats.value(&"dodge_chance"), 0.75), "Approved armor and dodge limits apply")
	check.call(stats.value(&"critical_chance") == 1 and is_equal_approx(stats.value(&"cooldown"), 0.05), "Critical probability and minimum cooldown are bounded")
	check.call(stats.value(&"amount") == 3 and stats.value(&"pierce") == 2 and stats.value(&"max_health") == 1, "Discrete stats round down and health stays positive")
	var player_data := load("res://data/player/default_player.tres") as PlayerData
	var health := HealthComponent.new()
	var state := EntityState.new(player_data)
	stats = StatBlock.new({&"max_health": 100.0, &"armor": 0.2})
	health.configure(state, stats, HealthComponent.Team.ALLY, HealthComponent.Category.PLAYER, 42)
	tree.root.add_child(health)
	var damage_events: Array[DamageEvent] = []
	health.damaged.connect(func(event: DamageEvent, _amount: float, _critical: bool) -> void: damage_events.append(event))
	var allied := DamageEvent.new(20, HealthComponent.Team.ALLY)
	check.call(health.receive(allied) == 0 and state.health == 100, "Allied attacks cannot damage player or buildings")
	var event := DamageEvent.new(20, HealthComponent.Team.ENEMY, &"walker")
	check.call(is_equal_approx(health.receive(event), 16) and is_equal_approx(state.health, 84), "Armor reduces incoming damage as a fraction")
	check.call(health.receive(event) == 0 and damage_events.size() == 1, "The same hit event is delivered only once")
	var critical := DamageEvent.new(10, HealthComponent.Team.ENEMY)
	critical.critical_chance = 1
	critical.critical_multiplier = 2
	check.call(is_equal_approx(health.receive(critical), 16), "Guaranteed critical damage uses the attack snapshot")
	var ignored := DamageEvent.new(100, HealthComponent.Team.ENEMY)
	ignored.allowed_categories = HealthComponent.Category.BUILDING
	check.call(health.receive(ignored) == 0, "Damage respects target category masks")
	health.invulnerability_remaining = 1
	check.call(health.receive(DamageEvent.new(100, HealthComponent.Team.ENEMY)) == 0, "Temporary invulnerability prevents damage")
	health.invulnerability_remaining = 0
	var previous: float = state.health
	stats.set_source(&"max_hp_up", [StatModifier.new(&"max_health", 100)])
	check.call(state.max_health == 200 and state.health == previous, "Increasing max HP does not heal")
	stats.set_source(&"max_hp_down", [StatModifier.new(&"max_health", -180)])
	check.call(state.max_health == 20 and state.health == 20, "Reducing max HP clamps current HP")
	var impulses: Array[Vector2] = []
	health.knocked_back.connect(func(impulse: Vector2) -> void: impulses.append(impulse))
	var knock := DamageEvent.new(1, HealthComponent.Team.ENEMY)
	knock.knockback = Vector2(50, -20)
	health.receive(knock)
	check.call(impulses.size() == 1 and impulses[0] == knock.knockback, "Knockback is emitted separately from health damage")
	var deaths: Array[DamageEvent] = []
	health.died.connect(func(hit: DamageEvent) -> void: deaths.append(hit))
	var lethal := DamageEvent.new(10000, HealthComponent.Team.ENEMY)
	health.receive(lethal)
	health.receive(lethal)
	health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(state.health == 0 and deaths.size() == 1 and not health.targetable, "Death is emitted once; health never goes negative and dead targets are excluded")
	health.restore_full()
	check.call(state.health == state.max_health and health.targetable, "Explicit restoration resets health and targetability")
	var invalid := DamageEvent.new(NAN, HealthComponent.Team.ENEMY)
	check.call(health.receive(invalid) == 0 and is_finite(state.health), "Invalid damage cannot contaminate runtime HP")
	# The same seed must reproduce dodge rolls without making every enemy share a global RNG.
	var twin := HealthComponent.new()
	var twin_stats := StatBlock.new({&"max_health": 100.0, &"dodge_chance": 0.5})
	twin.configure(EntityState.new(player_data), twin_stats, HealthComponent.Team.ALLY, HealthComponent.Category.PLAYER, 70)
	health.free()
	health = HealthComponent.new()
	health.configure(EntityState.new(player_data), twin_stats, HealthComponent.Team.ALLY, HealthComponent.Category.PLAYER, 70)
	var same_rolls: bool = true
	var dodged: int = 0
	for index: int in 30:
		var amount_a: float = health.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
		var amount_b: float = twin.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
		same_rolls = same_rolls and amount_a == amount_b
		if amount_a == 0:
			dodged += 1
	check.call(same_rolls and dodged > 0 and dodged < 30, "Seeded dodge is reproducible and applies its probability")
	twin.free()
	health.free()
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var player := level.get_node("Map/Objects/Player") as PlayerController
	var hitbox := player.get_node("Hitbox") as HitboxComponent
	check.call(hitbox.receiver == player.health and hitbox.collision_layer != player.collision_layer, "Player hitbox and movement body have separate geometry and layers")
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	check.call(hq.health != null and hq.health.state.health == 1500, "HQ uses the shared health component")
	var hq_deaths: Array[DamageEvent] = []
	hq.destroyed.connect(func(_slot: BuildingSlot, hit: DamageEvent) -> void: hq_deaths.append(hit))
	hq.health.receive(DamageEvent.new(5000, HealthComponent.Team.ENEMY))
	await tree.physics_frame
	check.call(hq_deaths.size() == 1 and hq.runtime_destroyed and hq.physics_body.collision_layer == 0, "HQ destruction emits a session event and removes its movement collision")
	level.queue_free()
	await tree.process_frame
