@tool
class_name BuildingSlot
extends Node2D
## A fixed authoring type and independent session state. Resources stay unchanged.

enum InitialState { EMPTY, BUILT, DESTROYED }

signal destroyed(slot: BuildingSlot, event: DamageEvent)
signal changed(slot: BuildingSlot)

@export var slot_id: StringName
@export var building: BuildingData
@export_range(1, 100) var unlock_wave: int = 1
@export var initial_state: InitialState = InitialState.EMPTY
@export var initial_upgrades: Array[StringName] = []
@export_range(0, 1000000000) var initial_paid_coins: int = 0

var health: HealthComponent
var module_host: BuildingModules
var physics_body: StaticBody2D
var runtime_state: InitialState = InitialState.EMPTY
var invested_coins: int = 0
var transaction_revision: int = 0
var runtime_destroyed: bool:
	get:
		return runtime_state == InitialState.DESTROYED
var highlight: Color = Color.TRANSPARENT
var interaction_radius: float = 0.0
var preview_selected: bool = false
var zone_conflict: bool = false
var _hitbox: HitboxComponent
var _bar: WorldHealthBar
var _sprite: Sprite2D


func _ready() -> void:
	queue_redraw()
	if Engine.is_editor_hint() or building == null:
		return
	runtime_state = initial_state
	invested_coins = initial_paid_coins if initial_state != InitialState.EMPTY else 0
	health = HealthComponent.new()
	health.name = "Health"
	var state := EntityState.new(building)
	state.level = 0 if initial_state == InitialState.EMPTY else 1
	state.purchased_upgrades.assign(initial_upgrades)
	var stats := StatBlock.new({&"max_health": building.max_health, &"armor": building.armor})
	health.configure(state, stats, HealthComponent.Team.ALLY, HealthComponent.Category.BUILDING)
	health.target_radius = minf(building.damage_size().x, building.damage_size().y) / 2
	health.died.connect(_on_destroyed)
	add_child(health)
	var hit_shape := RectangleShape2D.new()
	hit_shape.size = building.damage_size()
	_hitbox = HitboxComponent.create(health, hit_shape, 0)
	add_child(_hitbox)
	_bar = WorldHealthBar.new()
	_bar.health = health
	_bar.width = building.footprint.x
	_bar.position = Vector2(0, -building.footprint.y / 2 - 8)
	add_child(_bar)
	physics_body = StaticBody2D.new()
	physics_body.collision_layer = 0
	physics_body.collision_mask = 0
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = building.footprint
	collider.shape = shape
	physics_body.add_child(collider)
	add_child(physics_body)
	_sprite = Sprite2D.new()
	_sprite.scale = building.visual_scale
	_sprite.position = building.visual_offset
	add_child(_sprite)
	_sync_state(false)


func is_built() -> bool:
	return runtime_state == InitialState.BUILT


func configure_modules(registry: TargetRegistry, projectiles: Node2D, effects: EffectSystem) -> void:
	if module_host != null:
		return
	module_host = BuildingModules.new()
	add_child(module_host)
	module_host.configure(self, registry, projectiles, effects)


func restore() -> bool:
	# HQ damage is permanent; empty (sold) slots must never be resurrected.
	if building.is_headquarters() or runtime_state == InitialState.EMPTY:
		return false
	if is_built() and is_equal_approx(health.state.health, health.state.max_health):
		return false
	transaction_revision += 1
	runtime_state = InitialState.BUILT
	health.restore_full()
	_sync_state()
	changed.emit(self)
	return true


func contains_point(world_point: Vector2) -> bool:
	return building != null and Rect2(-building.footprint / 2, building.footprint).has_point(to_local(world_point))


func distance_to(world_point: Vector2) -> float:
	var half := building.footprint / 2
	var local := to_local(world_point)
	var closest := local.clamp(-half, half)
	return world_point.distance_to(to_global(closest))


func footprint_polygon() -> PackedVector2Array:
	return NightPlacement.rectangle_polygon(global_transform, building.footprint)


func footprint_distance(other: BuildingSlot) -> float:
	var first := footprint_polygon()
	var second := other.footprint_polygon()
	if Geometry2D.is_point_in_polygon(first[0], second) or Geometry2D.is_point_in_polygon(second[0], first):
		return 0.0
	var result := INF
	for i: int in first.size():
		for j: int in second.size():
			var a := first[i]
			var b := first[(i + 1) % first.size()]
			var c := second[j]
			var d := second[(j + 1) % second.size()]
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return 0.0
			result = minf(result, a.distance_to(Geometry2D.get_closest_point_to_segment(a, c, d)))
			result = minf(result, c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)))
	return result


func _construct(paid_coins: int) -> void:
	transaction_revision += 1
	invested_coins = paid_coins
	runtime_state = InitialState.BUILT
	health.state.purchased_upgrades.clear()
	health.state.level = 1
	health.restore_full()
	_sync_state()
	changed.emit(self)


func _sell() -> void:
	transaction_revision += 1
	invested_coins = 0
	runtime_state = InitialState.EMPTY
	health.state.purchased_upgrades.clear()
	health.state.level = 0
	_sync_state()
	changed.emit(self)


func _sync_state(deferred: bool = true) -> void:
	var built: bool = is_built()
	if not built:
		health.state.health = 0
	health.targetable = built and building.targetable
	health.damage_enabled = built
	var movement_layer: int = 2 if built and building.blocks_movement else 0
	var damage_layer: int = 32 if built and building.targetable else 0
	if deferred:
		physics_body.set_deferred("collision_layer", movement_layer)
		_hitbox.set_deferred("collision_layer", damage_layer)
	else:
		physics_body.collision_layer = movement_layer
		_hitbox.collision_layer = damage_layer
	_bar.visible = built
	_sprite.texture = building.destroyed_texture if runtime_destroyed else building.texture
	_sprite.visible = runtime_state != InitialState.EMPTY and _sprite.texture != null
	if module_host != null:
		module_host.sync()
	queue_redraw()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()


func validate_configuration() -> PackedStringArray:
	var errors := PackedStringArray()
	if slot_id.is_empty():
		errors.append("Slot ID is required")
	if building == null:
		errors.append("Exactly one BuildingData reference is required")
		return errors
	if unlock_wave < 1 or initial_paid_coins < 0:
		errors.append("Unlock wave must be positive and paid coins nonnegative")
	if initial_state == InitialState.EMPTY and (initial_paid_coins != 0 or not initial_upgrades.is_empty()):
		errors.append("An empty slot cannot have investments or upgrades")
	if building.is_headquarters() and initial_state != InitialState.BUILT:
		errors.append("HQ must start built")
	var known: Array[StringName] = []
	if building.upgrades != null:
		for upgrade: UpgradeNodeData in building.upgrades.nodes:
			if upgrade != null:
				known.append(upgrade.id)
	var selected: Array[StringName] = []
	var exclusive: Array[StringName] = []
	for upgrade_id: StringName in initial_upgrades:
		if upgrade_id not in known or upgrade_id in selected:
			errors.append("Unknown or duplicate initial upgrade: %s" % upgrade_id)
		selected.append(upgrade_id)
	if building.upgrades != null:
		for upgrade: UpgradeNodeData in building.upgrades.nodes:
			if upgrade == null or upgrade.id not in initial_upgrades:
				continue
			for prerequisite: StringName in upgrade.prerequisites:
				if prerequisite not in initial_upgrades:
					errors.append("Missing initial prerequisite: %s" % prerequisite)
			if not upgrade.exclusive_group.is_empty():
				if upgrade.exclusive_group in exclusive:
					errors.append("Exclusive initial upgrades: %s" % upgrade.exclusive_group)
				exclusive.append(upgrade.exclusive_group)
	return errors


func _get_configuration_warnings() -> PackedStringArray:
	return validate_configuration()


func _draw() -> void:
	if building == null:
		return
	var state: InitialState = initial_state if Engine.is_editor_hint() else runtime_state
	var rect := Rect2(-building.footprint / 2, building.footprint)
	var zone_radius: float = interaction_radius
	if Engine.is_editor_hint():
		var level := get_parent()
		while level != null and not level is LevelMap:
			level = level.get_parent()
		if level != null and level.data != null:
			zone_radius = level.data.building_interaction_distance + level.data.building_interaction_close_margin
	if zone_radius > 0:
		for polygon: PackedVector2Array in Geometry2D.offset_polygon(footprint_polygon(), zone_radius, Geometry2D.JOIN_ROUND):
			var local := global_transform.affine_inverse() * polygon
			local.append(local[0])
			draw_polyline(local, Color("ef7067") if zone_conflict else Color(0.95, 0.83, 0.54, 0.6), 1.5, true)
	if zone_conflict:
		draw_rect(rect.grow(6), Color("ef7067"), false, 4)
	if highlight.a > 0:
		draw_rect(rect.grow(8), highlight, false, 3)
	if state == InitialState.DESTROYED:
		draw_rect(rect, Color("42514a"))
		return
	if state == InitialState.EMPTY:
		if preview_selected:
			if building.texture != null:
				draw_set_transform(building.visual_offset, 0, building.visual_scale)
				draw_texture(building.texture, -building.texture.get_size() / 2, Color(1, 1, 1, 0.3))
				draw_set_transform(Vector2.ZERO)
			else:
				draw_rect(rect, Color(building.preview_color, 0.3))
		draw_rect(rect, Color(0.8, 0.83, 0.62, 0.07))
		draw_rect(rect, Color(0.8, 0.83, 0.62, 0.55), false, 2)
		draw_line(Vector2(-10, 0), Vector2(10, 0), Color("b4c598"), 2)
		draw_line(Vector2(0, -10), Vector2(0, 10), Color("b4c598"), 2)
		return
	if building.texture != null:
		return
	draw_rect(Rect2(rect.position + Vector2(8, 12), rect.size), Color(0.06, 0.14, 0.12, 0.35))
	draw_rect(rect.grow(4), Color("1d342f"))
	draw_rect(rect, building.preview_color)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.55)), building.preview_color.lightened(0.13))
	if building.is_headquarters():
		draw_rect(Rect2(-15, 5, 30, rect.size.y / 2 - 5), Color("233f37"))
		draw_line(Vector2(-28, -25), Vector2(28, -25), Color("f2d38a"), 8)
		draw_line(Vector2(0, -45), Vector2(0, -5), Color("f2d38a"), 8)
	if module_host != null:
		for weapon: DefenseWeapon in module_host.weapons:
			draw_line(Vector2.ZERO, weapon.pivot.transform * weapon.muzzle.position, Color("f2d38a"), 8, true)


func _on_destroyed(event: DamageEvent) -> void:
	transaction_revision += 1
	runtime_state = InitialState.DESTROYED
	_sync_state()
	changed.emit(self)
	destroyed.emit(self, event)
