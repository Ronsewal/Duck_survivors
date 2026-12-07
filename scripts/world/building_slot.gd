@tool
class_name BuildingSlot
extends Node2D
## A fixed authoring type and independent session state. Resources stay unchanged.

enum InitialState { EMPTY, BUILT, DESTROYED }

const EMPTY_PLOT_Z_INDEX := -1
const FOOTPRINT_COLOR := Color("f2d38a")
const MOVEMENT_COLLISION_COLOR := Color("ff9c7d")
const DAMAGE_COLLISION_COLOR := Color("86e5cc")
const ATTACK_RANGE_COLOR := Color("90cbff")
const PERK_RANGE_COLOR := Color("e2a7ef")

signal destroyed(slot: BuildingSlot, event: DamageEvent)
signal changed(slot: BuildingSlot)
signal modifiers_changed(slot: BuildingSlot)

@export var slot_id: StringName
@export var building: BuildingData
@export_range(1, 100) var unlock_wave: int = 1
## If assigned, the headquarters must own this upgrade. Otherwise use unlock_wave.
@export var required_hq_upgrade: StringName
@export var initial_state: InitialState = InitialState.EMPTY
@export var initial_upgrades: Array[StringName] = []
@export_range(0, 1000000000) var initial_paid_coins: int = 0

var effective_building: BuildingData
var upgrade_payments: Array[Dictionary] = []

var health: HealthComponent
var module_host: BuildingModules
var physics_body: StaticBody2D
var runtime_state: InitialState = InitialState.EMPTY
var invested_coins: int = 0
var transaction_revision: int = 0
var runtime_destroyed: bool:
	get:
		return runtime_state == InitialState.DESTROYED
var preview_selected: bool = false
var geometry_preview: bool = false:
	set(value):
		if geometry_preview == value:
			return
		geometry_preview = value
		if _geometry_overlay != null:
			_geometry_overlay.visible = value
			_geometry_overlay.queue_redraw()
var zone_conflict: bool = false
var _hitbox: HitboxComponent
var _bar: WorldHealthBar
var _sprite: ActorSprite
var _night_overlay: Sprite2D
var _night: bool = false
var _geometry_overlay: Node2D
var _building_z_index: int


func _ready() -> void:
	queue_redraw()
	if Engine.is_editor_hint() or building == null:
		return
	_building_z_index = z_index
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
	health.damaged.connect(_on_hit)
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
	_sprite = ActorSprite.new()
	add_child(_sprite)
	_night_overlay = Sprite2D.new()
	_night_overlay.hide()
	add_child(_night_overlay)
	_geometry_overlay = Node2D.new()
	_geometry_overlay.name = "ConstructionGeometry"
	_geometry_overlay.visible = geometry_preview
	_geometry_overlay.draw.connect(_draw_construction_geometry)
	add_child(_geometry_overlay)
	for upgrade_id: StringName in initial_upgrades:
		upgrade_payments.append({"id": upgrade_id, "paid": 0})
	_recalculate_upgrades()
	_sync_state(false)


func is_built() -> bool:
	return runtime_state == InitialState.BUILT


func is_unlocked(wave: int, hq_upgrades: Array[StringName]) -> bool:
	if required_hq_upgrade.is_empty():
		return wave >= unlock_wave
	return required_hq_upgrade in hq_upgrades


func configure_modules(registry: TargetRegistry, projectiles: Node2D, effects: EffectSystem, buildings: Array[BuildingSlot], player: PlayerController, navigation: WorldNavigation) -> void:
	if module_host != null:
		return
	module_host = BuildingModules.new()
	add_child(module_host)
	module_host.configure(self, registry, projectiles, effects, buildings, player, navigation)
	_watch_weapon_geometry()


func restore() -> bool:
	# HQ damage is permanent; empty (sold) slots must never be resurrected.
	if building.is_headquarters() or runtime_state == InitialState.EMPTY:
		return false
	if is_built() and is_equal_approx(health.state.health, health.state.max_health):
		return false
	transaction_revision += 1
	runtime_state = InitialState.BUILT
	# Activate self-supplied HP perks before the final full repair.
	health.state.health = maxf(1, health.state.health)
	modifiers_changed.emit(self)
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
	if local == closest:
		return 0.0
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
	health.state.health = maxf(1, health.state.health)
	upgrade_payments.clear()
	health.state.purchased_upgrades.clear()
	_recalculate_upgrades()
	health.state.level = 1
	health.restore_full()
	_sync_state()
	changed.emit(self)


func _sell() -> void:
	transaction_revision += 1
	invested_coins = 0
	runtime_state = InitialState.EMPTY
	upgrade_payments.clear()
	health.state.purchased_upgrades.clear()
	_recalculate_upgrades()
	health.state.level = 0
	_sync_state()
	changed.emit(self)


func _sync_state(deferred: bool = true) -> void:
	var built: bool = is_built()
	var empty := runtime_state == InitialState.EMPTY
	z_index = EMPTY_PLOT_Z_INDEX if empty else _building_z_index
	_geometry_overlay.z_index = 0 if empty else 1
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
	var presentation: BuildingData = effective_building if effective_building != null else building
	var picture := presentation.destroyed_texture if runtime_destroyed else presentation.texture
	var offset := presentation.visual_offset + (presentation.destroyed_visual_shift if runtime_destroyed else Vector2.ZERO)
	_sprite.configure(picture, presentation.sprite_frames, offset, presentation.visual_scale)
	_night_overlay.texture = presentation.night_overlay
	_night_overlay.position = presentation.visual_offset
	_night_overlay.scale = presentation.visual_scale
	_night_overlay.visible = _night and built and presentation.night_overlay != null
	var animation := &"destroyed" if runtime_destroyed else &"built"
	_sprite.pose(animation, animation, false, 0, 0)
	if empty:
		_sprite.clear_pose()
	_bar.position.y = minf(-building.footprint.y / 2, _sprite.top_at_rest()) - 8
	_bar.z_index = 1
	if module_host != null:
		module_host.sync()
	queue_redraw()
	_geometry_overlay.queue_redraw()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()


func set_night_presentation(night: bool) -> void:
	_night = night
	_night_overlay.visible = night and is_built() and _night_overlay.texture != null


func _on_hit(_event: DamageEvent, amount: float, _critical: bool) -> void:
	if amount > 0:
		ArtFeedback.flash(self)
		_sprite.hit_flash()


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
	if building.is_headquarters():
		if initial_state == InitialState.DESTROYED:
			errors.append("HQ cannot start destroyed")
		elif initial_state == InitialState.EMPTY and unlock_wave != 1:
			errors.append("An empty HQ must be available from wave 1")
	if building.upgrades != null:
		errors.append_array(building.upgrades.validate())
		errors.append_array(building.upgrades.selection_errors(initial_upgrades))
		if building.upgrades.validate().is_empty() and building.upgrades.selection_errors(initial_upgrades).is_empty():
			errors.append_array(upgrade_configuration(initial_upgrades).validate())
	elif not initial_upgrades.is_empty():
		errors.append("Initial upgrades require an upgrade tree")
	return errors


func _get_configuration_warnings() -> PackedStringArray:
	return validate_configuration()


func _draw() -> void:
	if building == null:
		return
	var state: InitialState = initial_state if Engine.is_editor_hint() else runtime_state
	var rect := Rect2(-building.footprint / 2, building.footprint)
	if Engine.is_editor_hint():
		var level := get_parent()
		while level != null and not level is LevelMap:
			level = level.get_parent()
		if level != null and level.data != null:
			var radius: float = level.data.building_interaction_distance + level.data.building_interaction_close_margin
			if radius > 0:
				for polygon: PackedVector2Array in Geometry2D.offset_polygon(footprint_polygon(), radius, Geometry2D.JOIN_ROUND):
					var local := global_transform.affine_inverse() * polygon
					local.append(local[0])
					draw_polyline(local, Color("ef7067") if zone_conflict else Color(0.95, 0.83, 0.54, 0.6), 1.5, true)
		if zone_conflict:
			draw_rect(rect.grow(6), Color("ef7067"), false, 4)
	_draw_building(rect, state)


func _draw_building(rect: Rect2, state: InitialState) -> void:
	if building.square_foundation:
		var side := maxf(rect.size.x, rect.size.y) + 16.0
		var square := Rect2(-Vector2.ONE * side / 2.0, Vector2.ONE * side)
		draw_rect(square, Color("33352f"))
		draw_rect(square.grow(-3), Color("a6a096"))
		draw_rect(square.grow(-8), Color("77766d"))
	if Engine.is_editor_hint() and state != InitialState.EMPTY:
		var ruined := state == InitialState.DESTROYED
		var picture := ActorSprite.preview_texture(building.destroyed_texture if ruined else building.texture,
			building.sprite_frames, &"destroyed" if ruined else &"built")
		if picture != null:
			ArtFeedback.draw_shadow(self, building.shadow_offset, building.shadow_radii)
			var offset := building.visual_offset + (building.destroyed_visual_shift if ruined else Vector2.ZERO)
			draw_set_transform(offset, 0, building.visual_scale)
			draw_texture(picture, -picture.get_size() / 2)
			draw_set_transform(Vector2.ZERO)
			return
	if state == InitialState.DESTROYED:
		if not _has_art():
			draw_rect(rect, Color("42514a"))
		return
	if state == InitialState.EMPTY:
		if not building.square_foundation:
			var plot := preload("res://assets/buildings/empty_plot.png")
			var plot_size := plot.get_size() * 0.48
			draw_texture_rect(plot, Rect2(Vector2(0, -23.04) - plot_size / 2, plot_size), false)
		if preview_selected:
			var preview := ActorSprite.preview_texture(building.texture, building.sprite_frames, &"built")
			if preview != null:
				draw_set_transform(building.visual_offset, 0, building.visual_scale)
				draw_texture(preview, -preview.get_size() / 2, Color(1, 1, 1, 0.3))
				draw_set_transform(Vector2.ZERO)
			else:
				draw_rect(rect, Color(building.preview_color, 0.3))
		return
	ArtFeedback.draw_shadow(self, building.shadow_offset, building.shadow_radii)
	if _has_art():
		return
	draw_rect(rect.grow(4), Color("1d342f"))
	var paint: Color = effective_building.preview_color if effective_building != null else building.preview_color
	draw_rect(rect, paint)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.55)), paint.lightened(0.13))
	if building.is_headquarters():
		draw_rect(Rect2(-15, 5, 30, rect.size.y / 2 - 5), Color("233f37"))
		draw_line(Vector2(-28, -25), Vector2(28, -25), Color("f2d38a"), 8)
		draw_line(Vector2(0, -45), Vector2(0, -5), Color("f2d38a"), 8)


func _has_art() -> bool:
	return _sprite != null and ((_sprite.visible and _sprite.texture != null) or (_sprite.frames_visual != null and _sprite.frames_visual.visible))


func _watch_weapon_geometry() -> void:
	for weapon: DefenseWeapon in module_host.weapons:
		weapon.owner_stats.changed.connect(_geometry_overlay.queue_redraw)
	_geometry_overlay.queue_redraw()


func _draw_construction_geometry() -> void:
	if not geometry_preview or building == null or runtime_destroyed:
		return
	var footprint := Rect2(-building.footprint / 2, building.footprint)
	_geometry_overlay.draw_rect(footprint, Color(FOOTPRINT_COLOR, 0.09))
	_geometry_overlay.draw_rect(footprint, FOOTPRINT_COLOR, false, 2, true)
	if building.blocks_movement:
		var corners: PackedVector2Array = [
			footprint.position, Vector2(footprint.end.x, footprint.position.y),
			footprint.end, Vector2(footprint.position.x, footprint.end.y),
		]
		for i: int in corners.size():
			_geometry_overlay.draw_dashed_line(corners[i], corners[(i + 1) % corners.size()], MOVEMENT_COLLISION_COLOR, 4, 9, true, true)
	if building.targetable:
		var size := building.damage_size()
		_geometry_overlay.draw_rect(Rect2(-size / 2, size), Color(DAMAGE_COLLISION_COLOR, 0.12))
		var corner_length := minf(size.x, size.y) * 0.2
		for sign_x: float in [-1.0, 1.0]:
			for sign_y: float in [-1.0, 1.0]:
				var corner := size * Vector2(sign_x, sign_y) / 2
				_geometry_overlay.draw_line(corner, corner - Vector2(sign_x * corner_length, 0), DAMAGE_COLLISION_COLOR, 3, true)
				_geometry_overlay.draw_line(corner, corner - Vector2(0, sign_y * corner_length), DAMAGE_COLLISION_COLOR, 3, true)
	# Range checks use world distance and the slot's rotation, independent of its scale.
	_geometry_overlay.draw_set_transform_matrix(global_transform.affine_inverse() * Transform2D(global_rotation, global_position))
	var config: BuildingData = effective_building if is_built() else building
	if BuildingData.Module.DEFENSE in config.modules:
		for index: int in config.defenses.size():
			var defense := config.defenses[index]
			if defense == null or defense.ability == null or defense.ability_level < 1 or defense.ability_level > defense.ability.levels.size():
				continue
			var values := defense.ability.levels[defense.ability_level - 1]
			if values == null:
				continue
			var radius := values.attack_range
			if is_built() and module_host != null and index < module_host.weapons.size():
				radius = module_host.weapons[index].search_range(values)
			elif defense.maximum_range > 0:
				radius = minf(radius, defense.maximum_range)
			_draw_attack_sector(defense, radius)
	if BuildingData.Module.PERK in config.modules:
		var local_radii: Array[float] = []
		for perk: PerkData in config.perks:
			_add_local_perk_radius(local_radii, perk)
		for assignment: PerkAssignment in config.perk_assignments:
			if assignment != null:
				_add_local_perk_radius(local_radii, assignment.perk)
		for radius: float in local_radii:
			for i: int in 32:
				var sector := TAU / 32
				_geometry_overlay.draw_arc(Vector2.ZERO, radius, i * sector, (i + 0.6) * sector, 4, PERK_RANGE_COLOR, 3, true)
	_geometry_overlay.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_attack_sector(defense: DefenseData, radius: float) -> void:
	if not is_finite(radius) or radius <= 0 or radius < defense.minimum_range:
		return
	var half_span := deg_to_rad(defense.sector_degrees / 2)
	var facing := deg_to_rad(defense.facing_degrees)
	var start := facing - half_span
	var end := facing + half_span
	_geometry_overlay.draw_arc(Vector2.ZERO, radius, start, end, 72, ATTACK_RANGE_COLOR, 3, true)
	if defense.minimum_range > 0:
		_geometry_overlay.draw_arc(Vector2.ZERO, defense.minimum_range, start, end, 72, ATTACK_RANGE_COLOR, 3, true)
	if defense.sector_degrees < 360:
		for angle: float in [start, end]:
			var direction := Vector2.from_angle(angle)
			_geometry_overlay.draw_line(direction * defense.minimum_range, direction * radius, ATTACK_RANGE_COLOR, 3, true)


func _add_local_perk_radius(radii: Array[float], perk: PerkData) -> void:
	if perk == null or not is_finite(perk.local_radius) or perk.local_radius <= 0 or perk.local_radius in radii:
		return
	for upgrade: StringName in perk.required_upgrades:
		if upgrade not in health.state.purchased_upgrades:
			return
	radii.append(perk.local_radius)


func _on_destroyed(event: DamageEvent) -> void:
	transaction_revision += 1
	runtime_state = InitialState.DESTROYED
	_sync_state()
	changed.emit(self)
	destroyed.emit(self, event)


func upgrade_configuration(selected: Array[StringName]) -> BuildingData:
	var result := building.duplicate(false) as BuildingData
	result.modules = building.modules.duplicate()
	result.defenses = building.defenses.duplicate()
	result.perks = building.perks.duplicate()
	result.perk_assignments = building.perk_assignments.duplicate()
	# Runtime configuration has no graph: validation must not recurse into itself.
	result.upgrades = null
	if building.upgrades == null:
		return result
	for node_id: StringName in selected:
		var node := building.upgrades.get_node_data(node_id)
		if node == null:
			continue
		for stat: StringName in node.stat_changes:
			result.set(stat, float(result.get(stat)) + node.stat_changes[stat])
		for kind: BuildingData.Module in node.remove_modules:
			result.modules.erase(kind)
			if kind == BuildingData.Module.DEFENSE:
				result.defenses.clear()
			elif kind == BuildingData.Module.HEALING:
				result.healing = null
			elif kind == BuildingData.Module.GARRISON:
				result.garrison = null
			elif kind == BuildingData.Module.PRODUCTION:
				result.production_per_night = 0
		for kind: BuildingData.Module in node.add_modules:
			if kind not in result.modules:
				result.modules.append(kind)
		if not node.remove_defenses.is_empty():
			result.defenses = result.defenses.filter(func(defense: DefenseData) -> bool:
				return defense == null or defense.id not in node.remove_defenses)
		result.defenses.append_array(node.add_defenses)
		if node.healing != null:
			result.healing = node.healing
		for perk_id: StringName in node.remove_perks:
			for i: int in range(result.perk_assignments.size() - 1, -1, -1):
				if result.perk_assignments[i].perk.id == perk_id:
					result.perk_assignments.remove_at(i)
			for i: int in range(result.perks.size() - 1, -1, -1):
				if result.perks[i].id == perk_id:
					result.perks.remove_at(i)
		result.perks.append_array(node.perks)
		result.perk_assignments.append_array(node.perk_assignments)
		if node.texture != null:
			result.texture = node.texture
		if node.preview_color.a > 0:
			result.preview_color = node.preview_color
	return result


func _recalculate_upgrades() -> void:
	health.stats.begin_update()
	effective_building = upgrade_configuration(health.state.purchased_upgrades)
	var modifiers: Array[StatModifier] = [
		StatModifier.new(&"max_health", effective_building.max_health - building.max_health),
		StatModifier.new(&"armor", effective_building.armor - building.armor),
	]
	health.stats.set_source(&"building_upgrades", modifiers)
	if module_host != null:
		module_host.rebuild()
		_watch_weapon_geometry()
	# Observers replace perk modifiers before HP sees the final combined maximum.
	modifiers_changed.emit(self)
	health.stats.end_update()


func _purchase_upgrade(node_id: StringName, paid: int) -> void:
	transaction_revision += 1
	upgrade_payments.append({"id": node_id, "paid": paid})
	invested_coins += paid
	health.state.purchased_upgrades.append(node_id)
	_recalculate_upgrades()
	_sync_state()
	changed.emit(self)


func reset_ids(node_id: StringName) -> Array[StringName]:
	var removed: Array[StringName] = [node_id]
	var pending: bool = true
	while pending:
		pending = false
		for purchased: StringName in health.state.purchased_upgrades:
			var node := building.upgrades.get_node_data(purchased)
			if purchased in removed or node == null:
				continue
			for required: StringName in node.prerequisites:
				if required in removed:
					removed.append(purchased)
					pending = true
					break
	return removed


func reset_refund(removed: Array[StringName]) -> int:
	var total: int = 0
	for payment: Dictionary in upgrade_payments:
		if payment.id in removed:
			total += int(payment.paid)
	return total


func _reset_upgrade(removed: Array[StringName], refund: int) -> void:
	transaction_revision += 1
	for i: int in range(upgrade_payments.size() - 1, -1, -1):
		if upgrade_payments[i].id in removed:
			upgrade_payments.remove_at(i)
	for i: int in range(health.state.purchased_upgrades.size() - 1, -1, -1):
		if health.state.purchased_upgrades[i] in removed:
			health.state.purchased_upgrades.remove_at(i)
	invested_coins -= refund
	_recalculate_upgrades()
	_sync_state()
	changed.emit(self)
