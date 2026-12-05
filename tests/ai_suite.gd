extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	level.progression_ui_enabled = false
	tree.root.add_child(level)
	await tree.physics_frame
	await tree.process_frame
	var registry: TargetRegistry = level.registry
	var navigation: WorldNavigation = level.navigation
	var player: PlayerController = level.player
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	var enemy := EnemyController.new()
	enemy.data = (load("res://data/enemies/walker.tres") as EnemyData).duplicate(true) as EnemyData
	enemy.registry = registry
	enemy.navigation = navigation
	enemy.simulation_enabled = false
	enemy.position = hq.position + Vector2(0, 200)
	level.get_node("Map/Objects").add_child(enemy)
	player.position = hq.position + Vector2(0, 1000)
	enemy.refresh_target()
	check.call(enemy.anchor == hq.health and enemy.target == hq.health, "Enemy anchors to the nearest valid building")
	player.position = hq.position + Vector2(0, 230)
	enemy.refresh_target()
	check.call(enemy.target == player.health and enemy.anchor == hq.health, "Player distraction requires both radii and preserves building anchor")
	player.position = hq.position + Vector2(0, enemy.data.leash_radius + 1)
	enemy.refresh_target(false)
	check.call(enemy.target == hq.health, "Enemy immediately drops player outside the building leash")
	player.position = hq.position + Vector2(0, 230)
	player.health.targetable = false
	enemy.refresh_target(false)
	check.call(enemy.target == hq.health, "Untargetable player is excluded from enemy AI")
	player.health.targetable = true
	enemy.data.can_distract = false
	enemy.refresh_target()
	check.call(enemy.target == hq.health, "Distraction can be disabled per enemy")
	var alternative := HealthComponent.new()
	alternative.configure(EntityState.new(hq.building), StatBlock.new({&"max_health": 1500.0}), HealthComponent.Team.ALLY, HealthComponent.Category.BUILDING)
	alternative.position = hq.position + Vector2(0, 40)
	level.get_node("Map/Objects").add_child(alternative)
	registry.register(alternative)
	enemy.refresh_target()
	check.call(enemy.anchor == hq.health, "Small distance advantage does not cause target thrashing")
	alternative.position = hq.position + Vector2(0, 100)
	enemy.refresh_target()
	check.call(enemy.anchor == alternative, "Building switches only after the configured distance margin")
	enemy.data.can_distract = true
	enemy.refresh_target()
	check.call(enemy.target == player.health, "Player remains eligible near a new building anchor")
	var chase_anchor: HealthComponent = enemy.anchor
	alternative.position = hq.position + Vector2(0, 500)
	enemy.refresh_target()
	check.call(enemy.anchor == chase_anchor, "Chasing does not arbitrarily move the building anchor")
	alternative.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	enemy.refresh_target(false)
	check.call(enemy.anchor == hq.health, "Destroyed anchor is reassigned immediately")
	player.health.targetable = false
	registry._reindex()
	check.call(registry.nearest(enemy.position, 500, HealthComponent.Category.PLAYER, HealthComponent.Team.ALLY) == null, "Broad phase excludes unavailable targets")
	check.call(registry.nearest(enemy.position, 500, HealthComponent.Category.BUILDING, HealthComponent.Team.ALLY) == hq.health, "Broad phase filters by team and category")
	var rock := level.get_node("Map/Objects/Rock0") as MapObstacle
	var start := rock.position - Vector2(180, 0)
	var finish := rock.position + Vector2(180, 0)
	var path: PackedVector2Array = navigation.path(start, finish)
	check.call(path.size() > 2, "Ground navigation finds a path around a rock")
	var avoids_obstacle: bool = true
	var obstacle_rect := Rect2(rock.position - rock.size / 2, rock.size).grow(navigation.clearance)
	for point: Vector2 in path:
		avoids_obstacle = avoids_obstacle and not obstacle_rect.has_point(point)
	check.call(avoids_obstacle, "Ground path includes collision clearance")
	var hits: int = navigation.cache_hits
	navigation.path(start, finish)
	check.call(navigation.cache_hits == hits + 1, "Repeated navigation requests share a cached path")
	var revision: int = navigation.revision
	check.call(not navigation.walkable(hq.position), "Built HQ occupies the navigation grid")
	hq.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(navigation.revision == revision + 1 and navigation.walkable(hq.position), "Building destruction invalidates paths and updates grid occupancy")
	# A disconnected map must produce an empty path, not an engine error or a loop.
	for y: int in navigation.grid.region.size.y:
		navigation.grid.set_point_solid(Vector2i(40, y), true)
	check.call(navigation.path(Vector2(400, 400), Vector2(2200, 400)).is_empty(), "Disconnected route fails safely")
	navigation.rebuild()
	check.call((enemy.collision_mask & 64) == 0 and (player.collision_mask & 64) != 0, "Enemies use soft separation while the player collides with enemies")
	enemy.queue_free()
	alternative.queue_free()
	level.queue_free()
	await tree.process_frame
