class_name BuildingModules
extends Node
## Per-slot module lifecycle. B04/B05/B06 subscribe to the same source state.

signal activation_changed(kind: BuildingData.Module, active: bool)

var slot: BuildingSlot
var combat_enabled: bool = false
var weapons: Array[DefenseWeapon] = []
var _active: Dictionary[int, bool] = {}


func configure(source: BuildingSlot, registry: TargetRegistry, projectiles: Node2D, effects: EffectSystem) -> void:
	slot = source
	if BuildingData.Module.DEFENSE in slot.building.modules:
		for config: DefenseData in slot.building.defenses:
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
			weapon.registry = registry
			weapon.projectile_parent = projectiles
			weapon.effects_system = effects
			weapon.muzzle = muzzle
			weapon.enabled = false
			add_child(weapon)
			weapons.append(weapon)
	sync()


func is_active(kind: BuildingData.Module) -> bool:
	return _active.get(kind, false)


func production_amount() -> int:
	return slot.building.production_per_night if is_active(BuildingData.Module.PRODUCTION) else 0


func set_combat_enabled(value: bool) -> void:
	combat_enabled = value
	sync()


func sync() -> void:
	for kind: int in BuildingData.Module.values():
		var active: bool = slot.is_built() and slot.health.is_alive() and kind in slot.building.modules
		if kind == BuildingData.Module.DEFENSE:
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
