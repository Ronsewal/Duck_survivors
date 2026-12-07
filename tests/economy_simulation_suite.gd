extends RefCounted

const Simulation = preload("res://addons/designer_toolkit/economy_simulation.gd")


static func run(tree: SceneTree, check: Callable) -> void:
	var scene := (load("res://scenes/core_level.tscn") as PackedScene).instantiate()
	tree.root.add_child(scene)
	await tree.physics_frame
	await tree.process_frame
	var map: LevelMap = scene.map
	var farm := map.get_node("Objects/Farm") as BuildingSlot
	var service: ConstructionService = scene.construction
	var actions: Array[Dictionary] = [
		{"wave": 1, "operation": Simulation.Operation.BUILD, "slot": farm.slot_id},
		{"wave": 1, "operation": Simulation.Operation.UPGRADE, "slot": farm.slot_id, "upgrade": &"farm_output"},
		{"wave": 1, "operation": Simulation.Operation.DESTROY, "slot": farm.slot_id},
		{"wave": 2, "operation": Simulation.Operation.SELL, "slot": farm.slot_id},
	]
	var report := Simulation.simulate(map, map.data.economy, actions)
	check.call(report.issues.is_empty(), "E07 accepts a valid build, upgrade, destruction and sale: %s" % "; ".join(report.issues))
	service.player.global_position = farm.global_position
	var build := service.build(farm, farm.transaction_revision)
	var upgrade := service.purchase_upgrade(farm, &"farm_output", farm.transaction_revision)
	check.call(build.is_empty() and upgrade.is_empty(), "E07 scenario transactions also succeed in runtime")
	service.phase = ConstructionService.Phase.NIGHT
	farm.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	var settled := service.complete_wave(1)
	var first_payment: Dictionary = service.economy.settlements()[0]
	check.call(settled and report.rows[0].end == service.wallet.balance and report.rows[0].lost == first_payment.lost_production, "E07 matches runtime settlement before repair")
	service.set_wave(2)
	var sale := service.sell(farm, farm.transaction_revision)
	service.phase = ConstructionService.Phase.NIGHT
	settled = service.complete_wave(2)
	check.call(sale.is_empty() and settled and report.rows[1].end == service.wallet.balance and report.rows[1].refund == 115, "E07 matches full runtime refund after restoration")
	var low_economy := map.data.economy.duplicate() as EconomyData
	low_economy.starting_coins = 1
	var low := Simulation.simulate(map, low_economy, actions)
	check.call(low.rows[0].build == 0 and low.rows[0].upgrade == 0 and "insufficient coins" in "\n".join(low.issues), "E07 rejects unaffordable operations without partial construction")
	check.call(Simulation.payback(80, 40) == 2 and Simulation.payback(35, 15) == 3 and Simulation.payback(40, 0) == -1, "E07 calculates whole-night building and marginal payback")
	var campaign_map := preload("res://scenes/maps/campaign/first_line.tscn").instantiate() as LevelMap
	var plan: Array[Dictionary] = [{"wave": 1, "operation": Simulation.Operation.BUILD, "slot": &"farm"}]
	var blocked := Simulation.simulate(campaign_map, campaign_map.data.economy, plan)
	check.call(blocked.rows.is_empty() and "build HQ first" in "\n".join(blocked.issues), "E07 blocks construction and wave income before HQ")
	plan.push_front({"wave": 1, "operation": Simulation.Operation.BUILD, "slot": &"headquarters"})
	var prepared := Simulation.simulate(campaign_map, campaign_map.data.economy, plan)
	check.call(prepared.issues.is_empty() and prepared.rows[0].build == 80 and prepared.rows[0].actual == 70, "E07 models a free HQ followed by a farm")
	campaign_map.free()
	scene.queue_free()
	await tree.process_frame
	var player := (load("res://scenes/player.tscn") as PackedScene).instantiate() as PlayerController
	player.data = (load("res://data/player/default_player.tres") as PlayerData).duplicate() as PlayerData
	player.data.movement_speed = 230
	player.data.flat_damage_bonus = 2
	player.data.damage_bonus = 0.5
	player.data.critical_chance_bonus = 0.2
	player.data.cooldown_reduction = 0.25
	player.data.sprite_frames = SpriteFrames.new()
	player.data.sprite_frames.add_animation(&"idle")
	player.data.sprite_frames.add_frame(&"idle", player.data.texture)
	tree.root.add_child(player)
	player.step_movement(Vector2.RIGHT, 1.0)
	check.call(is_equal_approx(player.velocity.x, 230) and is_equal_approx(player.stats.resolve(&"damage", 10), 18)
		and is_equal_approx(player.stats.resolve(&"cooldown", 2), 1.5) and is_equal_approx(player.stats.resolve(&"critical_chance", 0.1), 0.3),
		"E07 edited movement and combat modifiers affect the runtime player")
	check.call(player._animated_visual != null and player._animated_visual.animation == &"idle" and player._animated_visual.visible, "E07 optional authored animation plays in the runtime player")
	player.free()
