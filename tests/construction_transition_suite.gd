extends RefCounted
## B01a geometry, real daytime movement and safe phase transitions.


static func settle(tree: SceneTree) -> void:
	await tree.physics_frame
	await tree.process_frame


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	level.pause_controller.reset()
	var service: ConstructionService = level.construction
	var player: PlayerController = level.player
	var map: LevelMap = level.map
	map.data = map.data.duplicate() as LevelData
	var farm := map.get_node("Objects/Farm") as BuildingSlot
	var hq := map.get_node("Objects/Hq") as BuildingSlot
	var turret := map.get_node("Objects/Turret") as BuildingSlot
	check.call(map.validate_layout().is_empty(), "Existing map has no interaction-zone conflicts after spacing slots")
	var old_position := turret.position
	var half_widths := (farm.building.footprint.x + turret.building.footprint.x) / 2
	turret.position = farm.position + Vector2(half_widths + 10, 0)
	turret.unlock_wave = 99
	var issues := map.validate_layout()
	check.call(not issues.is_empty() and farm.zone_conflict and turret.zone_conflict, "Future slots participate in zone-overlap validation and both conflicts are highlighted")
	turret.position = farm.position + Vector2(half_widths + 34, 0)
	map.validate_layout()
	check.call(not farm.zone_conflict, "Separated zones clear conflict highlighting")
	turret.rotation = PI / 4
	turret.scale = Vector2(1.5, 1)
	issues = map.validate_layout()
	check.call(not issues.is_empty() and farm.zone_conflict and turret.zone_conflict, "Rotating and scaling a footprint can bring its closing zone into conflict")
	turret.rotation = 0
	turret.scale = Vector2.ONE
	turret.position = old_position
	turret.unlock_wave = 1
	map.validate_layout()
	map.data.building_interaction_close_margin = NAN
	check.call(not map.data.validate().is_empty(), "Nonfinite closing margins are rejected")
	map.data.building_interaction_close_margin = -1
	check.call(not map.data.validate().is_empty(), "Negative closing margins are rejected")
	map.data.building_interaction_close_margin = 12
	map.data.building_interaction_distance = INF
	check.call(not map.data.validate().is_empty(), "Nonfinite interaction distances are rejected")
	map.data.building_interaction_distance = 0
	service.set_phase(ConstructionService.Phase.DAY)
	player.set_physics_process(false)
	var rock := map.get_node("Objects/Rock0") as StaticBody2D
	var farm_position := farm.position
	farm.position = rock.position
	player.global_position = farm.global_position
	await settle(tree)
	check.call(service.build_error(farm) == &"BUILD_BLOCKED", "Day construction still rejects overlapping environment obstacles")
	var original_building := farm.building
	farm.building = farm.building.duplicate() as BuildingData
	farm.building.blocks_movement = false
	check.call(service.build_error(farm) == &"BUILD_BLOCKED", "Walkable buildings still cannot be constructed over obstacles")
	farm.building = original_building
	farm.position = hq.position
	player.position = farm.position
	await settle(tree)
	check.call(service.build_error(farm) == &"BUILD_BLOCKED", "Day construction still rejects overlapping another building")
	farm.position = farm_position
	player.position = farm.position
	await settle(tree)
	check.call(not farm.is_built() and farm.preview_selected and not turret.preview_selected, "Entering a zone only previews its empty building and never purchases automatically")
	check.call(farm.geometry_preview and not turret.geometry_preview and farm.physics_body.collision_layer == 0, "U02 previews only the selected footprint without enabling its physics")
	check.call(service.build(farm, 0).is_empty() and farm.is_built(), "Construction actually succeeds on top of the living player")
	await settle(tree)
	check.call(not farm.preview_selected and level.construction_ui.selected == farm, "Building removes the empty silhouette while retaining the current panel")
	check.call(farm.geometry_preview and farm.get_node("ConstructionGeometry").visible, "U02 keeps built geometry visible after the empty silhouette disappears")
	check.call(player.collision_mask == 65 and farm.physics_body.collision_layer == 2 and farm.get_node("Hitbox").collision_layer == 32, "Day passage changes only the player mask, preserving building physics and hitboxes")
	check.call(not level.navigation.walkable(farm.position), "Day passage preserves enemy navigation blocking")
	check.call(not player.test_move(Transform2D(0, farm.position + Vector2(0, 100)), Vector2(0, -100)), "Day player passes through purchased buildings")
	check.call(player.test_move(Transform2D(0, rock.position + Vector2(0, 130)), Vector2(0, -130)), "Day player still collides with environmental obstacles")
	player.position = farm.position
	var origin := player.position
	check.call(service.set_phase(ConstructionService.Phase.NIGHT), "Night can start while the player is inside a purchased building")
	check.call(not farm.geometry_preview and not farm.get_node("ConstructionGeometry").visible, "U02 removes the construction overlay immediately on combat admission")
	check.call(player.collision_mask == 67 and player.position_is_free(player.position), "Safe relocation happens before normal night collisions are enabled")
	check.call(absf(player.position.distance_to(origin) - (farm.building.footprint.y / 2 + player.data.collision_radius)) < 1, "An unobstructed center exits at the nearest footprint edge with player clearance")
	check.call(farm.distance_to(player.position) >= player.data.collision_radius, "Relocation leaves the entire player circle outside buildings")
	var free_position := player.position
	service.set_phase(ConstructionService.Phase.DAY)
	service.set_phase(ConstructionService.Phase.CLEANUP)
	check.call(player.position == free_position and player.collision_mask == 67, "Starting cleanup from a free position restores collisions without teleporting")
	service.set_phase(ConstructionService.Phase.DAY)
	# Place two buildings and a rock near the edge to constrain possible exits.
	farm.position = Vector2(72, 100)
	hq.position = Vector2(180, 100)
	rock.position = Vector2(72, 190)
	player.position = farm.position
	await settle(tree)
	check.call(service.set_phase(ConstructionService.Phase.NIGHT), "Safe night entry handles adjacent buildings, a rock and a map boundary")
	check.call(NightPlacement.admissible(player.position, player, service.slots, map), "Constrained relocation respects every building, obstacle and the full map clearance")
	service.set_phase(ConstructionService.Phase.DAY)
	player.position = farm.position
	var old_bounds := map.data.bounds
	map.data.bounds = Rect2(farm.position - Vector2(4, 4), Vector2(8, 8))
	check.call(not service.set_phase(ConstructionService.Phase.NIGHT) and service.phase == ConstructionService.Phase.DAY and player.collision_mask == 65, "If no safe exit exists, night admission leaves day and passage intact")
	map.data.bounds = old_bounds
	player.position = Vector2(500, 1000)
	player.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	service.set_phase(ConstructionService.Phase.NIGHT)
	check.call(player.collision_mask == 1 and player.collision_layer == 0, "Starting night preserves Ghost passage through enemies and buildings")
	check.call(player.try_revive() and player.collision_mask == 67, "Night revival restores normal building collisions")
	service.set_phase(ConstructionService.Phase.DAY)
	player.health.invulnerability_remaining = 0
	player.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(player.try_revive() and player.collision_mask == 65, "Day revival preserves daytime building passage")
	map.position = Vector2(3000, 600)
	map.rotation = 0.2
	player.global_position = farm.to_global(Vector2(10, 5))
	await settle(tree)
	check.call(level.construction_ui.selected == farm, "Opening follows the transformed footprint")
	check.call(service.set_phase(ConstructionService.Phase.NIGHT) and NightPlacement.admissible(player.global_position, player, service.slots, map), "Safe entry uses transformed map bounds and global footprint geometry")
	level.queue_free()
	await settle(tree)
