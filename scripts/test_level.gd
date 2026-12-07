extends Node2D
## Combat sandbox with an opt-in full session and spawn scheduler.

signal enemy_created(enemy: EnemyController)

@export var combat_enabled: bool = true
@export var progression_ui_enabled: bool = true
@export var session_enabled: bool = false
@export var sandbox_enemies: Array[EnemyData] = []
@export var sandbox_abilities: Array[AbilityData] = []
@export var research_abilities: Array[AbilityData] = []
@export var map_scene: PackedScene
@export var starting_weapon_override: AbilityData

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
const SessionReport = preload("res://scripts/runtime/session_report.gd")
var player: PlayerController
var registry: TargetRegistry
var navigation: WorldNavigation
var projectiles: Node2D
var spawn_count: int = 0
var defeated: bool = false
var weapon: AutoWeapon
var experience: ExperienceProgress
var loot: LootManager
var effects: EffectSystem
var weapons: Dictionary[StringName, AutoWeapon] = {}
var loadout: AbilityLoadout
var choices: LevelUpChoices
var pause_controller: PauseController
var construction: ConstructionService
var perks: PerkSystem
var research: ResearchSystem
var session: SessionController
var session_report: SessionReport
var scheduler: SpawnScheduler
var spawn_placement: SpawnPlacement
var _debug_disabled: Dictionary[StringName, bool] = {}
var debug_view: bool = false
var god_mode: bool = false
var kills: int = 0
var _metrics_timer: float = 0.0
var _damage_numbers: Node2D
var _starter_art: WeaponArt
var debug_free_combat: bool = false
var session_seed: int = 20261206
var session_first_wave: int = 1
var session_last_wave: int = 0
var spawn_seed_override: Variant = null
@onready var map: LevelMap = get_node_or_null("Map") as LevelMap
@onready var joystick: FloatingJoystick = $HUD/Layout/Joystick
@onready var construction_ui: ConstructionPanel = $HUD/Layout/Construction
@onready var pause_panel := $HUD/Layout/Pause
var settings: LocaleSettings


func _enter_tree() -> void:
	settings = LocaleSettings.initialize(get_tree())
	if map_scene == null:
		return
	var replacement := map_scene.instantiate()
	$Map.free()
	if not replacement is LevelMap:
		if replacement != null:
			replacement.free()
		push_error("A playable map scene must have a LevelMap root")
		return
	replacement.name = "Map"
	add_child(replacement)


func _ready() -> void:
	if map == null:
		return
	var errors := map.validate_layout()
	if not map.get_node_or_null("Objects") is Node2D:
		errors.append("A playable map requires a Node2D named Objects")
	var sandbox_roots: Array[GameData] = []
	for enemy: EnemyData in sandbox_enemies:
		sandbox_roots.append(enemy)
	for ability: AbilityData in sandbox_abilities:
		sandbox_roots.append(ability)
	for ability: AbilityData in research_abilities:
		sandbox_roots.append(ability)
	errors.append_array(DataCatalog.validate(sandbox_roots))
	if not errors.is_empty():
		push_error("Invalid level: %s" % "; ".join(errors))
		return
	_configure_world_boundary()
	player = PLAYER_SCENE.instantiate() as PlayerController
	player.data = map.data.player
	var starter := starting_weapon_override if starting_weapon_override != null else map.data.starting_ability
	if starter != null:
		player.data = player.data.duplicate()
		player.data.starting_ability = starter
	var starting_ability := player.data.starting_ability
	if starting_ability.weapon_art == null and not starting_ability.armory_affix.is_empty() and starting_ability.icon != null and starting_ability.id != &"starter_pistol":
		_starter_art = WeaponArt.new()
		_starter_art.texture = starting_ability.icon
		_starter_art.sprite_scale = 0.42
	player.world_bounds = map.global_transform * map.data.effective_player_bounds()
	player.has_perimeter = map.data.player_bounds.has_area()
	player.position = $Map/Objects.to_local(map.get_node("PlayerSpawn").global_position)
	$Map/Objects.add_child(player)
	player.joystick = joystick
	joystick.radius = player.data.joystick_radius
	joystick.dead_zone = player.data.joystick_dead_zone
	registry = TargetRegistry.new()
	add_child(registry)
	registry.register(player.health)
	var buildings: Array[BuildingSlot] = []
	buildings.assign(map.find_children("*", "BuildingSlot", true, false))
	for slot: BuildingSlot in buildings:
		if slot.health != null:
			registry.register(slot.health)
		if slot.building != null and slot.building.is_headquarters():
			slot.destroyed.connect(_on_hq_destroyed)
	navigation = WorldNavigation.new()
	add_child(navigation)
	navigation.configure(map)
	projectiles = Node2D.new()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	_damage_numbers = Node2D.new()
	_damage_numbers.name = "DamageNumbers"
	add_child(_damage_numbers)
	settings.changed.connect(_on_setting_changed)
	effects = EffectSystem.new()
	effects.name = "Effects"
	effects.registry = registry
	effects.rng.seed = session_seed
	add_child(effects)
	for slot: BuildingSlot in buildings:
		slot.configure_modules(registry, projectiles, effects, buildings, player, navigation)
	weapon = AutoWeapon.new()
	weapon.ability = player.data.starting_ability
	weapon.owner_health = player.health
	weapon.owner_stats = player.stats
	weapon.registry = registry
	weapon.projectile_parent = projectiles
	weapon.effects_system = effects
	weapon.muzzle = player.get_node("WeaponPivot/Muzzle") as Node2D
	weapon.enabled = combat_enabled
	player.life_state_changed.connect(_player_life_changed)
	add_child(weapon)
	weapons[weapon.ability.id] = weapon
	for ability: AbilityData in sandbox_abilities:
		if weapons.has(ability.id):
			continue
		var extra := AutoWeapon.new()
		extra.ability = ability
		extra.owner_health = player.health
		extra.owner_stats = player.stats
		extra.registry = registry
		extra.projectile_parent = projectiles
		extra.effects_system = effects
		extra.muzzle = player.get_node("WeaponPivot/Muzzle") as Node2D
		extra.enabled = false
		add_child(extra)
		weapons[ability.id] = extra
	experience = ExperienceProgress.new(player.data.experience)
	experience.changed.connect(_update_experience)
	loot = LootManager.new()
	loot.name = "Pickups"
	loot.player = player
	loot.experience = experience
	if map.data.player_bounds.has_area():
		loot.drop_bounds = player.world_bounds.grow(-player.data.collision_radius)
	loot.rng.seed = session_seed
	add_child(loot)
	_update_experience()
	var library: Array[AbilityData] = [player.data.starting_ability]
	library.append_array(sandbox_abilities)
	library.append_array(research_abilities)
	loadout = AbilityLoadout.new(player.data, library)
	choices = LevelUpChoices.new(loadout, experience, session_seed)
	pause_controller = PauseController.new()
	add_child(pause_controller)
	pause_controller.changed.connect(_pause_changed)
	pause_controller.back_requested.connect(_back_requested)
	loadout.changed.connect(_sync_loadout)
	player.stats.changed.connect(_refresh_slots)
	choices.updated.connect(_update_level_up)
	experience.levels_earned.connect(_open_level_up)
	for index: int in 3:
		$HUD/Layout/LevelUp/Center/Panel/Content.get_node("Card%d" % index).pressed.connect(_choose_card.bind(index))
	$HUD/Layout/LevelUp/Center/Panel/Content/Actions/Reroll.pressed.connect(_reroll)
	$HUD/Layout/LevelUp/Center/Panel/Content/Actions/Skip.pressed.connect(_skip)
	pause_panel.resume_requested.connect(pause_controller.resume_manual)
	pause_panel.exit_confirmed.connect(_open_menu)
	$HUD/Layout/Header/Row/Pause.pressed.connect(_request_pause)
	_sync_loadout()
	configure_camera()
	$HUD/Layout/Header/Row/Menu.pressed.connect(_confirm_exit)
	$HUD/Layout/Header/Row/Restart.pressed.connect(_restart)
	var debug_panel: Control = $HUD/Layout/Footer/Content/Debug
	debug_panel.visible = OS.is_debug_build()
	if OS.is_debug_build():
		for index: int in mini(sandbox_enemies.size(), 4):
			debug_panel.get_node("Enemies/Spawn%d" % index).pressed.connect(_debug_spawn.bind(index))
		var more := debug_panel.get_node_or_null("Enemies/More") as MenuButton
		if more != null:
			more.visible = sandbox_enemies.size() > 4
			for index: int in range(4, sandbox_enemies.size()):
				more.get_popup().add_item(sandbox_enemies[index].display_name, index)
			more.get_popup().id_pressed.connect(_debug_spawn)
		debug_panel.get_node("Tools/Ghost").pressed.connect(_debug_ghost)
		debug_panel.get_node("Tools/GodMode").toggled.connect(_set_god_mode)
		debug_panel.get_node("Tools/Geometry").toggled.connect(_set_debug_view)
		debug_panel.get_node("Tools/XP").pressed.connect(_debug_experience)
		debug_panel.get_node("Tools/Coins").pressed.connect(_debug_coins)
		debug_panel.get_node("Abilities/Pistol").toggled.connect(_toggle_starting_ability)
		for ability: AbilityData in sandbox_abilities:
			var toggle := debug_panel.get_node_or_null("Abilities/%s" % ability.id) as CheckButton
			if toggle != null:
				toggle.toggled.connect(_toggle_ability.bind(ability.id))
	construction = ConstructionService.new()
	add_child(construction)
	construction.configure(map, player)
	research = ResearchSystem.new()
	add_child(research)
	loadout.research = research
	research.configure(construction.slots)
	research.changed.connect(choices.roll)
	perks = PerkSystem.new()
	add_child(perks)
	perks.configure(player, construction.slots, weapons, loadout.starting_id)
	if loadout.uses_armory:
		for slot: BuildingSlot in construction.slots:
			slot.changed.connect(_refresh_armory_rank)
		_refresh_armory_rank()
	perks.changed.connect(_perks_changed)
	perks.changed.connect(construction_ui.invalidate_values)
	var details := preload("res://ui/pause_details.gd").new()
	details.name = "Details"
	details.configure(player, loadout, perks)
	pause_panel.content.add_child(details)
	pause_panel.content.move_child(details, 1)
	_perks_changed()
	# Preserve the M1/M2 combat sandbox; the debug switch opens preparation.
	construction.set_phase(ConstructionService.Phase.NIGHT)
	construction.changed.connect(_construction_phase_changed)
	construction_ui.setup(construction, joystick, can_prepare_base)
	_construction_phase_changed()
	if session_enabled:
		enable_session()


func enable_session() -> void:
	if session != null:
		return
	session = SessionController.new()
	add_child(session)
	session.phase_changed.connect(_session_phase_changed)
	session.ended.connect(_stop_simulation)
	session.configure(construction, registry, session_first_wave, session_last_wave)
	session_report = SessionReport.new()
	session_report.name = "SessionReport"
	add_child(session_report)
	session_report.configure(self)
	spawn_placement = SpawnPlacement.new()
	spawn_placement.map = map
	spawn_placement.navigation = navigation
	scheduler = SpawnScheduler.new()
	scheduler.seed_override = spawn_seed_override
	add_child(scheduler)
	scheduler.configure(session, spawn_enemy, spawn_placement.choose)
	scheduler.choose_formation = spawn_placement.choose_formation
	construction_ui.get_node("Status/Content/Row/PhaseToggle").hide()


func _session_phase_changed(_phase: SessionController.Phase) -> void:
	construction_ui.close()
	player.reset_input()
	_construction_phase_changed()


func _session_ended() -> bool:
	return session != null and session.phase in [SessionController.Phase.VICTORY, SessionController.Phase.DEFEAT]


func configure_camera() -> void:
	var config: LevelData = map.data
	var camera_bounds := config.effective_camera_bounds()
	player.camera.zoom = Vector2.ONE * config.camera_zoom
	player.camera.offset = config.camera_offset
	player.camera.position_smoothing_enabled = config.camera_smoothing > 0.0
	player.camera.position_smoothing_speed = config.camera_smoothing
	player.camera.limit_left = ceili(camera_bounds.position.x)
	player.camera.limit_top = ceili(camera_bounds.position.y)
	player.camera.limit_right = floori(camera_bounds.end.x)
	player.camera.limit_bottom = floori(camera_bounds.end.y)
	player.camera.reset_smoothing()


func _configure_world_boundary() -> void:
	# Replace the four walls baked into the original map templates.
	for index: int in 4:
		var old_wall := map.get_node_or_null("Boundary%d" % index) as StaticBody2D
		if old_wall != null:
			old_wall.free()
	_add_boundary(&"WorldBoundary", map.data.bounds, 1)
	if map.data.player_bounds != Rect2():
		_add_boundary(&"PlayerPerimeter", map.data.player_bounds, PlayerController.PERIMETER_LAYER)


func _add_boundary(boundary_name: StringName, bounds: Rect2, layer: int) -> void:
	var boundary := StaticBody2D.new()
	boundary.name = boundary_name
	boundary.collision_layer = layer
	boundary.collision_mask = 0
	var center := bounds.get_center()
	var thickness := 128.0
	var horizontal_size := Vector2(bounds.size.x + 2.0 * thickness, thickness)
	var vertical_size := Vector2(thickness, bounds.size.y)
	var walls: Array[Rect2] = [
		Rect2(Vector2(center.x, bounds.position.y - thickness / 2.0), horizontal_size),
		Rect2(Vector2(center.x, bounds.end.y + thickness / 2.0), horizontal_size),
		Rect2(Vector2(bounds.position.x - thickness / 2.0, center.y), vertical_size),
		Rect2(Vector2(bounds.end.x + thickness / 2.0, center.y), vertical_size),
	]
	for wall: Rect2 in walls:
		var shape := RectangleShape2D.new()
		shape.size = wall.size
		var collision := CollisionShape2D.new()
		collision.position = wall.position
		collision.shape = shape
		boundary.add_child(collision)
	map.add_child(boundary)


func _open_menu() -> void:
	pause_controller.reset()
	player.reset_input()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _confirm_exit() -> void:
	if defeated or _session_ended():
		_open_menu()
	else:
		_request_pause()
		pause_panel.confirm_exit()


func _restart() -> void:
	pause_controller.reset()
	player.reset_input()
	if starting_weapon_override != null:
		var next = load(scene_file_path).instantiate()
		next.starting_weapon_override = starting_weapon_override
		next.map_scene = map_scene
		get_tree().change_scene_to_node(next)
		return
	get_tree().reload_current_scene()


func spawn_enemy(enemy_data: EnemyData, point: Vector2) -> EnemyController:
	if defeated or enemy_data == null or not navigation.walkable(point):
		return null
	var enemy := EnemyController.new()
	enemy.data = enemy_data
	enemy.registry = registry
	enemy.navigation = navigation
	enemy.projectile_parent = projectiles
	enemy.position = $Map/Objects.to_local(point)
	spawn_count += 1
	enemy.random_seed = spawn_count if spawn_seed_override == null else session_seed ^ spawn_count
	enemy.debug_view = debug_view
	enemy.defeated.connect(_enemy_defeated)
	$Map/Objects.add_child(enemy)
	enemy_created.emit(enemy)
	if enemy_data.show_damage_numbers:
		enemy.health.damaged.connect(_show_damage_number.bind(enemy.health))
	return enemy


func _show_damage_number(_event: DamageEvent, actual: float, critical: bool, target: HealthComponent) -> void:
	if not settings.enabled(LocaleSettings.DAMAGE_NUMBERS) or actual <= 0:
		return
	var number := DamageNumber.new()
	number.amount = actual
	number.critical = critical
	number.position = _damage_numbers.to_local(target.global_position) - Vector2(0, target.target_radius + 16)
	_damage_numbers.add_child(number)


func _on_setting_changed(key: StringName) -> void:
	if key == LocaleSettings.DAMAGE_NUMBERS and not settings.enabled(key):
		for number: Node in _damage_numbers.get_children():
			number.queue_free()


func _on_hq_destroyed(_slot: BuildingSlot, _event: DamageEvent) -> void:
	if session != null:
		session.defeat()
		return
	_stop_simulation(false)


func _stop_simulation(victory: bool) -> void:
	defeated = not victory
	if construction != null:
		construction.set_phase(ConstructionService.Phase.ENDED)
	if pause_controller != null:
		pause_controller.session_finished = true
		pause_controller.reset()
	$HUD/Layout/LevelUp.visible = false
	$HUD/Layout/Pause.visible = false
	player.reset_input()
	player.input_enabled = false
	player.set_physics_process(false)
	if player.visual.frames_visual != null:
		player.visual.frames_visual.pause()
	joystick.enabled = false
	for active_weapon: AutoWeapon in weapons.values():
		active_weapon.enabled = false
		active_weapon.cancel_attached_attacks()
	for attack: Node in projectiles.get_children():
		if attack is CanvasItem:
			attack.hide()
		attack.queue_free()
	projectiles.process_mode = Node.PROCESS_MODE_DISABLED
	effects.process_mode = Node.PROCESS_MODE_DISABLED
	loot.enabled = false
	for actor: EnemyController in $Map/Objects.find_children("*", "EnemyController", true, false):
		actor.simulation_enabled = false
	for soldier: SoldierController in $Map/Objects.find_children("*", "SoldierController", true, false):
		soldier.set_physics_process(false)
	%Title.text = "SESSION_VICTORY" if victory else "HQ_DESTROYED"


func _physics_process(delta: float) -> void:
	_metrics_timer -= delta
	if _metrics_timer <= 0 and registry != null:
		_metrics_timer = 0.15
		_update_metrics()


func _update_metrics() -> void:
	$HUD/Layout/Footer/Content/Metrics.text = tr("SANDBOX_METRICS") % [registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY).size(), projectiles.get_child_count(), kills]
	if scheduler != null and not scheduler.last_error.is_empty():
		$HUD/Layout/Footer/Content/Metrics.text += "\n" + scheduler.last_error


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_update_metrics()
		_update_experience()
		_update_level_up()
		_refresh_slots()
		if perks != null:
			_perks_changed()


func _enemy_defeated(enemy: EnemyController, event: DamageEvent) -> void:
	if event.source_team == HealthComponent.Team.ALLY:
		kills += 1
	loot.drop(enemy.data.loot, enemy.global_position)


func _update_experience() -> void:
	player.state.level = experience.level
	$HUD/Layout/Progress/Row/Label.text = tr("EXPERIENCE_STATUS") % [experience.level, experience.current_xp, experience.next_threshold(), experience.pending_levelups]
	$HUD/Layout/Progress/Row/Bar.max_value = experience.next_threshold()
	$HUD/Layout/Progress/Row/Bar.value = experience.current_xp


func _debug_experience() -> void:
	if OS.is_debug_build() and not defeated:
		loot.spawn(Pickup.Kind.EXPERIENCE, 10, player.global_position)


func _debug_coins() -> void:
	if OS.is_debug_build() and not defeated and construction != null:
		construction.wallet.exchange(100)


func _toggle_starting_ability(value: bool) -> void:
	_toggle_ability(value, loadout.starting_id)


func _toggle_ability(value: bool, ability_id: StringName) -> void:
	if OS.is_debug_build() and not defeated and weapons.has(ability_id):
		if value:
			_debug_disabled.erase(ability_id)
			if not loadout.levels.has(ability_id):
				loadout.grant(ability_id)
		else:
			_debug_disabled[ability_id] = true
		weapons[ability_id].enabled = value and _combat_active()


func _refresh_armory_rank(_changed_slot: BuildingSlot = null) -> void:
	var rank := 1
	for slot: BuildingSlot in construction.slots:
		if not slot.is_built() or not slot.health.is_alive() or slot.building.upgrades == null:
			continue
		for upgrade_id: StringName in slot.health.state.purchased_upgrades:
			var upgrade := slot.building.upgrades.get_node_data(upgrade_id)
			if upgrade != null:
				rank = maxi(rank, upgrade.starting_weapon_rank)
	loadout.set_armory_rank(rank)


func _sync_loadout() -> void:
	player.state.ability_levels = loadout.levels.duplicate()
	for ability_id: StringName in weapons.keys():
		if ability_id in loadout.retired_ids:
			var previous: AutoWeapon = weapons[ability_id]
			previous.enabled = false
			previous.cancel_attached_attacks()
			if previous.orbit != null:
				previous.orbit.queue_free()
			previous.queue_free()
			weapons.erase(ability_id)
	for ability_id: StringName in loadout.levels:
		if not weapons.has(ability_id):
			var extra := AutoWeapon.new()
			extra.ability = loadout.find(ability_id)
			extra.owner_health = player.health
			extra.owner_stats = player.stats
			extra.registry = registry
			extra.projectile_parent = projectiles
			extra.effects_system = effects
			extra.muzzle = player.get_node("WeaponPivot/Muzzle") as Node2D
			add_child(extra)
			weapons[ability_id] = extra
		weapons[ability_id].ability_level = loadout.levels[ability_id]
		weapons[ability_id].enabled = _combat_active() and not _debug_disabled.has(ability_id)
		var control_name: String = "Pistol" if ability_id == loadout.starting_id else String(ability_id)
		var toggle := get_node_or_null("HUD/Layout/Footer/Content/Debug/Abilities/%s" % control_name) as BaseButton
		if toggle != null:
			toggle.set_pressed_no_signal(weapons[ability_id].enabled)
	weapon = weapons[loadout.starting_id]
	if not weapon.aim_changed.is_connected(player.aim):
		weapon.aim_changed.connect(player.aim)
		weapon.swung.connect(player.swing_weapon)
	var weapon_art: WeaponArt
	if weapon.ability.delivery in [AbilityData.Delivery.PROJECTILE, AbilityData.Delivery.MELEE]:
		weapon_art = weapon.current_values().weapon_art
		if weapon_art == null:
			weapon_art = weapon.ability.weapon_art
	if weapon_art == null:
		weapon_art = _starter_art if _starter_art != null else player.data.weapon_art
	player.set_weapon_art(weapon_art)
	if perks != null:
		perks.starting_id = loadout.starting_id
		perks.additional_damage_bonus = loadout.fallback_bonus if loadout.uses_armory else 0.0
		perks.refresh()
	if loadout.fallback_bonus > 0 and not loadout.uses_armory:
		var modifiers: Array[StatModifier] = [StatModifier.new(&"damage", loadout.fallback_bonus)]
		player.stats.set_source(&"level_up_fallback", modifiers)
	else:
		player.stats.remove_source(&"level_up_fallback")
	_refresh_slots()


func _refresh_slots() -> void:
	$HUD/Layout/Slots.refresh(loadout, player.stats, perks)


func _perks_changed() -> void:
	_refresh_slots()


func _open_level_up(_count: int) -> void:
	construction_ui.close()
	choices.roll()


func _update_level_up() -> void:
	var showing: bool = progression_ui_enabled and experience.pending_levelups > 0 and not defeated and not _session_ended()
	pause_controller.set_reason(&"level_up", showing)
	if not showing:
		return
	$HUD/Layout/LevelUp.render(choices, player.stats, perks)


func _choose_card(index: int) -> void:
	if not $HUD/Layout/LevelUp.is_visible_in_tree():
		return
	if choices.fallback_available and index == 0:
		choices.choose_fallback()
	elif index < choices.offers.size():
		choices.choose(choices.offers[index].id)


func _reroll() -> void:
	if $HUD/Layout/LevelUp.is_visible_in_tree():
		choices.reroll()


func _skip() -> void:
	if $HUD/Layout/LevelUp.is_visible_in_tree():
		choices.skip()


func _request_pause() -> void:
	pause_controller.set_reason(&"pause", true)


func _back_requested() -> void:
	if pause_panel.visible:
		pause_panel.back()
	elif not defeated and not _session_ended():
		_request_pause()


func _pause_changed(paused: bool) -> void:
	player.reset_input()
	if paused:
		construction_ui.close()
	_update_player_input()
	pause_panel.visible = pause_controller.reasons.has(&"pause") or pause_controller.reasons.has(&"background")
	var cards: Control = $HUD/Layout/LevelUp
	cards.visible = pause_controller.reasons.has(&"level_up") and not pause_panel.visible
	var modal: Control = pause_panel if pause_panel.visible else cards if cards.visible else null
	$HUD/Layout.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if modal else Control.FOCUS_BEHAVIOR_INHERITED
	for panel: Control in [cards, pause_panel]:
		panel.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED if panel == modal else Control.FOCUS_BEHAVIOR_INHERITED
	if modal != null:
		modal.move_to_front()


func _debug_spawn(index: int) -> void:
	if not OS.is_debug_build() or defeated or session != null:
		return
	if not construction.set_phase(ConstructionService.Phase.NIGHT):
		return
	player.reset_input()
	for attempt: int in 8:
		var angle: float = PI / 4 + (index + attempt) * PI / 2
		var distance: float = 290.0 + floorf(attempt / 4.0) * 80.0
		var point := player.position + Vector2.from_angle(angle) * distance
		if spawn_enemy(sandbox_enemies[index], point) != null:
			return


func _debug_ghost() -> void:
	if not OS.is_debug_build() or defeated or player.life_state == PlayerController.LifeState.GHOST:
		return
	player.health.damage_enabled = true
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(player.state.max_health * 100, HealthComponent.Team.ENEMY, &"debug"))


func _set_god_mode(value: bool) -> void:
	if not OS.is_debug_build() or defeated:
		return
	god_mode = value
	# Invulnerability prevents damage, while Alive weapons remain functional.
	player.health.invulnerability_remaining = 1.0e9 if value else 0.0
	for slot: BuildingSlot in map.find_children("*", "BuildingSlot", true, false):
		if slot.health != null:
			slot.health.invulnerability_remaining = 1.0e9 if value else 0.0


func _player_life_changed(ghost: bool) -> void:
	if ghost:
		construction_ui.close()
		for active_weapon: AutoWeapon in weapons.values():
			active_weapon.cancel_attached_attacks()
	if not ghost and god_mode:
		player.health.invulnerability_remaining = 1.0e9


func _set_debug_view(value: bool) -> void:
	if not OS.is_debug_build():
		return
	debug_view = value
	player.debug_view = value
	player.queue_redraw()
	for actor: EnemyController in $Map/Objects.find_children("*", "EnemyController", true, false):
		actor.debug_view = value
		actor.queue_redraw()


func _update_player_input() -> void:
	var enabled: bool = not get_tree().paused and not defeated and not _session_ended()
	player.input_enabled = enabled
	joystick.enabled = enabled
	player.reset_input()


func _combat_active() -> bool:
	if OS.is_debug_build() and debug_free_combat and session != null and session.phase == SessionController.Phase.DAY:
		return combat_enabled and not defeated
	if session != null and session.phase not in [SessionController.Phase.NIGHT, SessionController.Phase.CLEANUP]:
		return false
	return combat_enabled and not defeated and (construction == null or construction.phase in [ConstructionService.Phase.NIGHT, ConstructionService.Phase.CLEANUP])


func can_prepare_base() -> bool:
	if defeated or not registry.targets(HealthComponent.Category.ENEMY, HealthComponent.Team.ENEMY).is_empty():
		return false
	for attack: Node in projectiles.get_children():
		if attack is Projectile and attack.event.source_team == HealthComponent.Team.ENEMY:
			return false
	return true


func _construction_phase_changed() -> void:
	var night := construction.phase in [ConstructionService.Phase.NIGHT, ConstructionService.Phase.CLEANUP]
	map.set_night_presentation(night)
	if construction.phase == ConstructionService.Phase.DAY:
		for attack: Node in projectiles.get_children():
			if attack is AbilityField:
				attack.retire()
			elif attack is StormLinks or attack is ExplosionFlash or attack.is_in_group(LocaleSettings.OPTIONAL_EFFECTS_GROUP):
				attack.hide()
				attack.queue_free()
			elif attack is KnockbackChain:
				attack.set_physics_process(false)
				attack.queue_free()
			elif attack is Projectile:
				attack.impact_area = Vector4.ZERO
	_sync_loadout()
	for slot: BuildingSlot in construction.slots:
		slot.set_night_presentation(night)
		if slot.module_host != null:
			slot.module_host.set_combat_enabled(_combat_active())
