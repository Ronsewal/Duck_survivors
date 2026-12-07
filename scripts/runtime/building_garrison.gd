class_name BuildingGarrison
extends Node

var host: BuildingModules
var player: PlayerController
var registry: TargetRegistry
var navigation: WorldNavigation
var soldiers: Dictionary[int, SoldierController] = {}
var _fill_at_start := false
var _replacement_remaining := 0.0


func start_night() -> void:
	_fill_at_start = true
	_replacement_remaining = 0


func _physics_process(delta: float) -> void:
	if not host.is_active(BuildingData.Module.GARRISON) or player.life_state == PlayerController.LifeState.GHOST:
		return
	var config := host.slot.effective_building.garrison
	if config == null:
		return
	if _fill_at_start:
		while soldiers.size() < config.soldier_limit:
			if not _spawn(config):
				break
		_fill_at_start = false
		_replacement_remaining = config.replacement_interval
	elif soldiers.size() < config.soldier_limit:
		_replacement_remaining -= delta
		if _replacement_remaining <= 0:
			_spawn(config)
			_replacement_remaining = config.replacement_interval


func _spawn(config: GarrisonData) -> bool:
	var index := 0
	while soldiers.has(index):
		index += 1
	var home := host.slot
	var angle := home.global_rotation + TAU * float(index) / config.soldier_limit
	var exit_distance := home.effective_building.footprint.length() / 2 + navigation.clearance + config.soldier.body_radius
	var point := navigation.closest_walkable(home.global_position + Vector2.from_angle(angle) * exit_distance)
	if not point.is_finite():
		return false
	var soldier := SoldierController.new()
	soldier.data = config.soldier
	soldier.garrison = self
	soldier.formation_angle = angle + deg_to_rad(float(posmod(str(home.slot_id).hash(), 90)))
	soldier.retreat_point = point
	var actors := player.get_parent() as Node2D
	soldier.position = actors.to_local(point)
	soldiers[index] = soldier
	soldier.fallen.connect(_soldier_fell.bind(index))
	actors.add_child(soldier)
	return true


func _soldier_fell(index: int) -> void:
	var config := host.slot.effective_building.garrison
	if config != null and soldiers.size() >= config.soldier_limit:
		_replacement_remaining = config.replacement_interval
	soldiers.erase(index)
