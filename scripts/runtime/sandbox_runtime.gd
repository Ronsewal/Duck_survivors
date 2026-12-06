extends Node
## Applies sandbox overrides to this instance and exposes debug commands.

const SandboxReport = preload("res://scripts/runtime/sandbox_report.gd")
const SANDBOX_SCENE := "res://scenes/sandbox/sandbox.tscn"
static var next_settings: Dictionary = {}

var level: Node2D
var options: Dictionary
var report: SandboxReport
var enemies: Array[EnemyData] = []
var library: Array[AbilityData] = []
var perk_library: Array[PerkData] = []
var selected_perks: Array[PerkData] = []
var configured_enemy: EnemyData
var runtime_enemy: EnemyData


static func build_library(settings: Dictionary) -> Array[AbilityData]:
	var offered: Array[AbilityData] = []
	if settings.get("ability") is AbilityData:
		offered.append(settings.ability)
	for ability: Variant in settings.get("build", {}):
		if ability is AbilityData and not offered.has(ability):
			offered.append(ability)
	return offered


static func prepare_map(map: LevelMap, settings: Dictionary) -> void:
	if map == null or map.data == null:
		return
	map.data = map.data.duplicate() as LevelData
	if settings.get("sequence") is WaveSequenceData:
		map.data.wave_sequence = settings.sequence
	if settings.get("player") is PlayerData:
		map.data.player = settings.player
		map.data.starting_ability = null
	if settings.get("economy") is EconomyData:
		map.data.economy = settings.economy
		map.data.starting_coins = -1
	if settings.has("starting_coins"):
		map.data.starting_coins = int(settings.starting_coins)
	var slots: Array[BuildingSlot] = []
	slots.assign(map.find_children("*", "BuildingSlot", true, false))
	var building: BuildingData = settings.get("building") as BuildingData
	if building != null:
		var target: BuildingSlot
		for slot: BuildingSlot in slots:
			if slot.building == null:
				continue
			if slot.building.id == building.id or (building.is_headquarters() and slot.building.is_headquarters()):
				target = slot
				break
			if not building.is_headquarters() and not slot.building.is_headquarters() and (target == null or slot.slot_id == &"slot_turret"):
				target = slot
		if target != null:
			target.building = building
			target.initial_state = BuildingSlot.InitialState.BUILT
			target.initial_upgrades.clear()
			target.initial_paid_coins = building.construction_cost
	var base: Dictionary = settings.get("base", {})
	for slot: BuildingSlot in slots:
		if slot.building != null and base.has(slot.slot_id):
			slot.initial_state = BuildingSlot.InitialState.BUILT
			slot.initial_paid_coins = slot.building.construction_cost
			slot.initial_upgrades.assign(base[slot.slot_id])
			if slot.building.upgrades != null:
				for id: StringName in slot.initial_upgrades:
					var upgrade := slot.building.upgrades.get_node_data(id)
					if upgrade != null:
						slot.initial_paid_coins += upgrade.cost


func configure(session_level: Node2D, settings: Dictionary) -> void:
	level = session_level
	options = settings
	report = SandboxReport.new()
	report.name = "SandboxReport"
	add_child(report)
	for enemy: EnemyData in level.sandbox_enemies:
		enemies.append(enemy)
	for ability: AbilityData in level.loadout.library:
		library.append(ability)
	configured_enemy = settings.get("enemy") as EnemyData
	_load_library("res://data/enemies")
	_load_library("res://data/abilities")
	_load_library("res://data/perks")
	if configured_enemy != null:
		enemies.push_front(configured_enemy)
	if settings.get("perk") is PerkData:
		set_perk(settings.perk, true)
	if settings.has("player_level"):
		set_player_level(int(settings.player_level))
	if settings.get("ability") is AbilityData and int(settings.get("ability_rank", 1)) > 0 and not settings.get("offer_only", false):
		set_ability_rank(settings.ability, int(settings.get("ability_rank", 1)))
	for ability: AbilityData in build_library(settings):
		if settings.get("build", {}).has(ability):
			set_ability_rank(ability, int(settings.build[ability]))
	set_time_scale(float(settings.get("time_scale", 1.0)))
	report.configure(level, options)


func _load_library(path: String) -> void:
	for entry: String in ResourceLoader.list_directory(path):
		if entry.ends_with("/"):
			_load_library(path.path_join(entry))
		elif entry.ends_with(".tres"):
			var value := load(path.path_join(entry))
			if value is EnemyData and not enemies.has(value):
				enemies.append(value)
			elif value is AbilityData and not library.has(value):
				library.append(value)
			elif value is PerkData and not perk_library.has(value):
				perk_library.append(value)


func spawn_initial() -> void:
	var starting_enemy := options.get("enemy") as EnemyData
	if starting_enemy != null:
		spawn_enemies(starting_enemy, int(options.get("enemy_count", 1)), options.get("enemy_position", Vector2.INF), bool(options.get("target_only", false)))
	if options.get("auto_start", false):
		level.session.start_wave()


func spawn_enemies(template: EnemyData, amount: int, point: Vector2 = Vector2.INF, target_only: bool = false) -> int:
	if template == null or level._session_ended() or not DataCatalog.validate([template]).is_empty():
		return 0
	var spawned := 0
	var origin: Vector2 = point if point.is_finite() else level.player.global_position + Vector2(240, -140)
	var count := clampi(amount, 1, 500)
	for index: int in count:
		var angle := index * 2.39996323
		var distance := sqrt(float(index)) * (template.collision_radius * 2.0 + 8.0)
		var safe_point := origin + Vector2.from_angle(angle) * distance
		var navigation: WorldNavigation = level.navigation
		if not navigation.walkable(safe_point):
			var cell := navigation._nearest_free(navigation.cell_at(safe_point))
			if not navigation.grid.is_in_boundsv(cell):
				continue
			safe_point = navigation.grid.get_point_position(cell)
		var enemy: EnemyController = level.spawn_enemy(template, safe_point)
		if enemy != null:
			spawned += 1
			if target_only:
				enemy.simulation_enabled = false
				var health := enemy.health
				health.stats.set_source(&"sandbox_target", [StatModifier.new(&"max_health", 100000000.0)])
				health.restore_full()
				health.damaged.connect(func(_event: DamageEvent, _amount: float, _critical: bool) -> void: health.restore_full())
	return spawned


func set_ability_rank(ability: AbilityData, rank: int) -> bool:
	if ability == null or not DataCatalog.validate([ability]).is_empty():
		return false
	var loadout: AbilityLoadout = level.loadout
	if loadout.find(ability.id) == null:
		loadout.library.append(ability)
	if rank <= 0:
		loadout.levels.erase(ability.id)
		if level.weapons.has(ability.id):
			level.weapons[ability.id].enabled = false
	else:
		loadout.retired_ids.erase(ability.id)
		loadout.levels[ability.id] = clampi(rank, 1, ability.level_cap())
	loadout.changed.emit()
	return true


func set_perk(perk: PerkData, enabled: bool) -> void:
	if perk == null or not perk.validate().is_empty():
		return
	selected_perks.erase(perk)
	if enabled:
		selected_perks.append(perk)
	level.perks.debug_perks.assign(selected_perks)
	level.perks.refresh()


func set_player_level(value: int) -> void:
	var xp: ExperienceProgress = level.experience
	xp.level = clampi(value, 1, 1000000)
	xp.current_xp = 0.0
	xp.pending_levelups = 0
	xp.changed.emit()
	level.choices.roll()


func set_health(health: HealthComponent, value: float) -> void:
	if health != null and health.is_alive() and is_finite(value):
		health.state.health = clampf(value, 1.0, health.state.max_health)
		health.health_changed.emit(health.state.health, health.state.max_health)


func set_invulnerable(health: HealthComponent, value: bool) -> void:
	if health != null:
		health.invulnerability_remaining = 1.0e9 if value else 0.0


func set_time_scale(value: float) -> void:
	if value in [0.5, 1.0, 2.0, 4.0]:
		Engine.time_scale = value


func set_building_upgrades(slot: BuildingSlot, upgrades: Array[StringName]) -> bool:
	if slot == null or not slot.is_built() or slot.building.upgrades == null:
		return false
	if not slot.building.upgrades.selection_errors(upgrades).is_empty() or not slot.upgrade_configuration(upgrades).validate().is_empty():
		return false
	slot.health.state.purchased_upgrades.assign(upgrades)
	slot.upgrade_payments.clear()
	for id: StringName in upgrades:
		slot.upgrade_payments.append({"id": id, "paid": 0})
	slot._recalculate_upgrades()
	slot.transaction_revision += 1
	slot.changed.emit(slot)
	return true


func clear_enemies() -> void:
	for enemy: EnemyController in level.map.find_children("*", "EnemyController", true, false):
		if enemy.health.is_alive():
			enemy.health.self_destruct(DamageEvent.new(enemy.health.state.health, HealthComponent.Team.ALLY, &"sandbox"))


func finish_wave() -> void:
	if level.session.phase not in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP]:
		return
	level.scheduler.skip_remaining_spawns()
	clear_enemies()
	level.session.elapsed = level.scheduler.wave_data.spawn_duration


func select_range(first: int, last: int, value: int) -> bool:
	var session: SessionController = level.session
	if session.phase != SessionController.Phase.DAY or first < 1 or last < first or last > session.sequence.waves.size():
		return false
	for payment: Dictionary in level.construction.economy.settlements():
		if payment.wave >= first:
			return false
	level.debug_free_combat = false
	level.session_seed = value
	level.spawn_seed_override = value
	level.scheduler.seed_override = value
	level.loot.rng.seed = value
	level.effects.rng.seed = value
	seed(value)
	session.wave = first
	session.last_wave = last
	level.construction.set_wave(first)
	level._construction_phase_changed()
	report.capture_configuration(options)
	return true


func open_map(packed: PackedScene) -> void:
	if packed == null:
		return
	report.write_session("exit")
	next_settings = {"map": packed}
	level.pause_controller.reset()
	get_tree().change_scene_to_file(SANDBOX_SCENE)


func edit_enemy_health(template: EnemyData, max_health: float) -> bool:
	if template == null:
		return false
	var copy := template.duplicate() as EnemyData
	copy.max_health = max_health
	if not copy.validate().is_empty():
		return false
	configured_enemy = template
	runtime_enemy = copy
	report.record_override(copy)
	return true


func stage_enemy_health() -> Error:
	if configured_enemy == null or runtime_enemy == null:
		return ERR_UNCONFIGURED
	var patch: Script = load("res://scripts/runtime/designer_patch.gd")
	return ERR_UNCONFIGURED if patch == null else patch.write_value(configured_enemy, "max_health", runtime_enemy.max_health)
