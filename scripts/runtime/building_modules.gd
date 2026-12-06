class_name BuildingModules
extends Node
## Per-slot module lifecycle. B04/B05/B06 subscribe to the same source state.

signal activation_changed(kind: BuildingData.Module, active: bool)

var slot: BuildingSlot
var combat_enabled: bool = false
var weapons: Array[DefenseWeapon] = []
var _registry: TargetRegistry
var _projectiles: Node2D
var _effects: EffectSystem
var _buildings: Array[BuildingSlot] = []
var _active: Dictionary[int, bool] = {}


func _physics_process(delta: float) -> void:
	if slot == null or not slot.is_built() or not combat_enabled:
		return
	slot.health.heal(slot.health.stats.value(&"health_regeneration") * delta)
	if not is_active(BuildingData.Module.HEALING):
		return
	var config := slot.effective_building.healing
	for target: BuildingSlot in _buildings:
		if not is_instance_valid(target) or target == slot or not target.is_built():
			continue
		if target.health.state.health < target.health.state.max_health and slot.global_position.distance_squared_to(target.global_position) <= config.radius * config.radius:
			target.health.heal(config.health_per_second * delta)


func configure(source: BuildingSlot, registry: TargetRegistry, projectiles: Node2D, effects: EffectSystem, buildings: Array[BuildingSlot]) -> void:
	slot = source
	_registry = registry
	_projectiles = projectiles
	_effects = effects
	_buildings = buildings
	rebuild()


func rebuild() -> void:
	for weapon: DefenseWeapon in weapons:
		weapon.enabled = false
		weapon.pivot.queue_free()
		weapon.queue_free()
	weapons.clear()
	if BuildingData.Module.DEFENSE in slot.effective_building.modules:
		for config: DefenseData in slot.effective_building.defenses:
			var pivot := Node2D.new()
			pivot.rotation = deg_to_rad(config.facing_degrees)
			slot.add_child(pivot)
			var muzzle := Node2D.new()
			muzzle.position = config.muzzle_offset
			pivot.add_child(muzzle)
			var weapon := DefenseWeapon.new()
			weapon.config = config
			weapon.slot = slot
			weapon.pivot = pivot
			weapon.ability = config.ability
			weapon.ability_level = config.ability_level
			weapon.owner_health = slot.health
			weapon.owner_stats = StatBlock.new()
			weapon.registry = _registry
			weapon.projectile_parent = _projectiles
			weapon.effects_system = _effects
			weapon.muzzle = muzzle
			weapon.enabled = false
			add_child(weapon)
			weapons.append(weapon)
	sync()


func is_active(kind: BuildingData.Module) -> bool:
	return _active.get(kind, false)


func production_amount() -> int:
	return slot.effective_building.production_per_night if is_active(BuildingData.Module.PRODUCTION) else 0


func set_combat_enabled(value: bool) -> void:
	combat_enabled = value
	sync()


func sync() -> void:
	for kind: int in BuildingData.Module.values():
		var active: bool = slot.is_built() and slot.health.is_alive() and kind in slot.effective_building.modules
		if kind in [BuildingData.Module.DEFENSE, BuildingData.Module.HEALING]:
			active = active and combat_enabled
		var previous := is_active(kind)
		_active[kind] = active
		if kind == BuildingData.Module.DEFENSE:
			for weapon: DefenseWeapon in weapons:
				weapon.enabled = active
				if not active:
					weapon.tracked_targets.clear()
		if active != previous:
			activation_changed.emit(kind, active)
