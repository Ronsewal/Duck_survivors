extends RefCounted
## B05 integrated settlement, diagnostic timing and session accounting.


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	validation_checks(check)
	check.call(EconomyData.new().starting_coins == 200 and EconomyData.new().wave_reward == 0 and WaveData.new().reward_override == -1, "Economy defaults give 200 starting coins and no optional reward")
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	var map := level.get_node("Map") as LevelMap
	map.data = map.data.duplicate()
	map.data.economy = map.data.economy.duplicate()
	map.data.wave_sequence = map.data.wave_sequence.duplicate()
	map.data.economy.starting_coins = 700
	map.data.economy.wave_reward = 7
	var wave_one := WaveData.new()
	wave_one.id = &"economy_one"
	wave_one.reward_override = 11
	var wave_two := WaveData.new()
	wave_two.id = &"economy_two"
	map.data.wave_sequence.waves = [wave_one, wave_two]
	var farm := level.get_node("Map/Objects/Farm") as BuildingSlot
	farm.initial_state = BuildingSlot.InitialState.BUILT
	var damaged := BuildingSlot.new()
	damaged.slot_id = &"economy_damaged"
	damaged.building = farm.building
	damaged.initial_state = BuildingSlot.InitialState.BUILT
	damaged.position = Vector2(1900, 400)
	level.get_node("Map/Objects").add_child(damaged)
	var destroyed := BuildingSlot.new()
	destroyed.slot_id = &"economy_destroyed"
	destroyed.building = farm.building
	destroyed.initial_state = BuildingSlot.InitialState.BUILT
	destroyed.position = Vector2(1900, 800)
	level.get_node("Map/Objects").add_child(destroyed)
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	level.construction.economy.set_physics_process(false)
	await settle(tree)
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	var economy: EconomyService = service.economy
	# Drive diagnostic time explicitly so assertions do not depend on machine speed.
	economy.set_physics_process(false)
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	check.call(farm.building.upgrades != null and hq.building.upgrades != null, "Authored farm and HQ resources retain their upgrade trees when loaded")
	var output: int = farm.effective_building.production_per_night
	var hq_output: int = hq.effective_building.production_per_night
	var potential: int = 3 * output + hq_output
	check.call(service.wallet.balance == 700 and economy.report().starting_balance == 700, "Level economy configuration overrides the default starting capital")
	check.call(economy.forecast() == potential, "Forecast includes every owned production building and HQ")
	check.call(economy.forecast_reward() == 11, "Day forecast shows the upcoming wave-specific reward")
	economy._physics_process(100000.0)
	check.call(service.wallet.balance == 700 and economy.settlements().is_empty(), "Unlimited preparation time produces no currency or settlement")
	check.call(not economy.settle_wave(1) and not service.complete_wave(1), "Wave completion cannot award income in day phase")
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(economy.forecast_reward() == 7, "Night forecast uses the following wave's inherited reward")
	damaged.health.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
	economy._physics_process(0.25)
	destroyed.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(economy.forecast() == potential and destroyed.module_host.production_amount() == 0, "Forecast assumes next-night restoration while destroyed production is currently inactive")
	check.call(not economy.settle_wave(2) and service.wallet.balance == 700, "Mismatched wave completion cannot credit the wallet")
	tree.paused = true
	var paused_result: bool = economy.settle_wave(1)
	economy._physics_process(500.0)
	tree.paused = false
	check.call(not paused_result and economy.settlements().is_empty(), "Paused simulation rejects settlement and diagnostic time advancement")
	service.set_phase(ConstructionService.Phase.CLEANUP)
	economy._physics_process(1000.0)
	check.call(service.wallet.balance == 700, "Long cleanup does not produce periodic income")
	check.call(service.complete_wave(1), "Wave completion settles a successful night")
	var first: Dictionary = economy.settlements()[0]
	check.call(service.wallet.balance == 700 + 2 * output + hq_output + 11, "Whole and damaged farms plus HQ pay full output; destroyed farm pays zero")
	check.call(first.wave == 1 and first.actual_production == 2 * output + hq_output and first.potential_production == potential and first.lost_production == output and first.reward == 11, "Settlement records actual, potential, lost production and the configured wave reward")
	check.call(is_equal_approx(float(first.duration), 1000.25), "Diagnostic duration includes night and cleanup and excludes day and pause")
	var destroyed_source: Dictionary = {}
	for source: Dictionary in first.sources:
		if source.slot_id == destroyed.slot_id:
			destroyed_source = source
	check.call(not destroyed_source.is_empty() and destroyed_source.actual == 0 and destroyed_source.potential == output and destroyed_source.building_id == destroyed.building.id and is_equal_approx(float(destroyed_source.uptime), 0.25), "Source snapshot preserves destroyed farm identity, uptime and lost output before restoration")
	check.call(destroyed.is_built() and destroyed.health.state.health == destroyed.health.state.max_health and damaged.health.state.health == damaged.health.state.max_health, "Successful completion restores destroyed and damaged buildings to full HP")
	var after_first: int = service.wallet.balance
	check.call(not service.complete_wave(1) and not economy.settle_wave(1) and service.wallet.balance == after_first, "Repeated Wave Complete cannot repeat payment after restoration")
	service.restore_buildings()
	check.call(service.wallet.balance == after_first, "Repeated free repair cannot recover lost production or charge coins")
	var snapshot: Array[Dictionary] = economy.settlements()
	snapshot[0].sources.clear()
	snapshot[0].reward = 999
	check.call(economy.settlements()[0].reward == 11 and not economy.settlements()[0].sources.is_empty(), "Returned settlement records are deep copies of historical source snapshots")
	service.set_wave(2)
	level.player.global_position = farm.global_position
	check.call(service.purchase_upgrade(farm, &"farm_output", farm.transaction_revision).is_empty(), "A daytime output upgrade purchases through the authoritative economy command")
	var upgrade_cost: int = farm.building.upgrades.get_node_data(&"farm_output").cost
	var increase: int = farm.effective_building.production_per_night - output
	check.call(increase > 0 and economy.forecast() == potential + increase, "Production upgrades change forecast amount without introducing production ticks")
	service.set_phase(ConstructionService.Phase.NIGHT)
	economy._physics_process(0.01)
	var before_second: int = service.wallet.balance
	check.call(service.complete_wave(2) and service.wallet.balance == before_second + potential + increase + 7, "A very short night pays full upgraded output and the default optional reward")
	check.call(economy.settlements()[1].actual_production == potential + increase and economy.settlements()[1].lost_production == 0, "Restored producers earn again next wave without carrying production progress")
	var report: Dictionary = economy.report()
	check.call(report.upgrade_expenses == upgrade_cost and report.actual_production == 2 * potential - output + increase and report.potential_production == 2 * potential + increase and report.lost_production == output and report.wave_rewards == 18, "Session report accumulates upgrade spending, rewards and production losses")
	check.call(report.ending_balance == service.wallet.balance and report.ending_balance == report.starting_balance - report.construction_expenses - report.upgrade_expenses + report.refunds + report.actual_production + report.wave_rewards + report.adjustments, "Session accounting reconciles exactly with the authoritative wallet")
	level.player.global_position = farm.global_position
	var before_sale: int = service.wallet.balance
	check.call(service.sell(farm, farm.transaction_revision).is_empty() and service.wallet.balance == before_sale + upgrade_cost, "Selling a free initial farm refunds only its paid upgrade investment")
	check.call(economy.report().refunds == upgrade_cost and economy.forecast() == potential - output, "Sale records historical refunds and removes the sold source from forecast")
	await settle(tree)
	check.call(service.build(farm, farm.transaction_revision).is_empty(), "Rebuilding a sold farm charges construction through the shared wallet")
	check.call(economy.report().construction_expenses == farm.building.construction_cost and economy.report().total_base_value == farm.invested_coins, "Report records construction spending and actual invested base value")
	service.wallet.exchange(3)
	check.call(economy.report().adjustments == 3, "Explicit wallet adjustments remain distinct from production and refunds")
	var enemy := level.spawn_enemy(load("res://data/enemies/walker.tres") as EnemyData, level.player.global_position + Vector2(200, 0)) as EnemyController
	var before_kill: int = service.wallet.balance
	if enemy != null:
		enemy.health.receive(DamageEvent.new(100000, HealthComponent.Team.ALLY))
	check.call(enemy != null and level.kills == 1 and service.wallet.balance == before_kill, "An actual enemy kill awards no coins")
	service.set_wave(3)
	service.set_phase(ConstructionService.Phase.NIGHT)
	hq.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(level.defeated and not economy.settle_wave(3) and not service.complete_wave(3) and service.wallet.balance == before_kill, "HQ defeat cannot settle an ended or failed night")
	level.queue_free()
	await settle(tree)
	await independent_session(tree, check)


static func independent_session(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	level.player.set_physics_process(false)
	await settle(tree)
	var service: ConstructionService = level.construction
	service.set_phase(ConstructionService.Phase.DAY)
	check.call(service.wallet.balance == 200 and service.economy.settlements().is_empty() and service.economy.report().adjustments == 0, "A new session has independent capital, history and accounting")
	var forecast: int = service.economy.forecast()
	service.set_phase(ConstructionService.Phase.NIGHT)
	var maximum: int = 9223372036854775807
	check.call(service.wallet.exchange(maximum - service.wallet.balance), "Wallet can reach the maximum representable coin balance exactly")
	var transactions_before: int = service.wallet.transactions().size()
	check.call(not service.complete_wave(1, 0) and service.wallet.balance == maximum and service.economy.settlements().is_empty(), "Overflow rejects the entire wave payout without consuming its settlement key")
	check.call(service.phase == ConstructionService.Phase.NIGHT and service.wallet.transactions().size() == transactions_before, "Rejected overflowing completion leaves phase and transaction history unchanged")
	service.wallet.exchange(-(maximum - 200))
	var reentry: Array[bool] = []
	var observed: Array[bool] = []
	service.wallet.changed.connect(func() -> void:
		observed.append(service.wallet.balance == 200 + forecast and service.economy.settlements().size() == 1)
		reentry.append(service.complete_wave(1, 0))
		reentry.append(service.economy.settle_wave(1, 0)), CONNECT_ONE_SHOT)
	check.call(service.complete_wave(1, 0) and service.wallet.balance == 200 + forecast, "After reducing balance the same wave retries successfully in an independent session with an explicit zero reward")
	check.call(observed == [true] and reentry == [false, false] and service.economy.settlements().size() == 1, "Wallet observers see the committed settlement and both reentrant completion routes reject duplicate payment")
	var history: Array[Dictionary] = service.wallet.transactions()
	history.back().delta = -999
	history.back().source = &"tampered"
	history.clear()
	var preserved: Array[Dictionary] = service.wallet.transactions()
	check.call(preserved.size() == transactions_before + 2 and preserved.back().delta == forecast and preserved.back().category == &"wave_income" and preserved.back().source != &"tampered", "Returned wallet transaction snapshots cannot mutate or erase the authoritative ledger")
	level.queue_free()
	await settle(tree)


static func validation_checks(check: Callable) -> void:
	var economy := EconomyData.new()
	economy.id = &"validation_economy"
	economy.starting_coins = -1
	check.call(not economy.validate().is_empty(), "Economy validation rejects negative starting capital")
	economy.starting_coins = 0
	economy.wave_reward = -1
	check.call(not economy.validate().is_empty(), "Economy validation rejects negative default wave rewards")
	economy.wave_reward = 0
	check.call(economy.validate().is_empty(), "Zero starting capital and zero default rewards remain valid")
	var wave := WaveData.new()
	wave.id = &"validation_wave"
	wave.reward_override = -2
	check.call(not wave.validate().is_empty(), "Wave validation rejects reward overrides below the inheritance sentinel")
	wave.reward_override = -1
	var inherited_valid: bool = wave.validate().is_empty()
	wave.reward_override = 0
	check.call(inherited_valid and wave.validate().is_empty(), "Wave rewards accept both inheritance and an explicit zero override")
