@tool
class_name LevelData
extends GameData

@export_group("World")
@export var bounds: Rect2 = Rect2(0, 0, 2560, 2560)
@export var tile_size: int = 64
@export_range(16, 128) var navigation_cell_size: int = 32
@export_range(1.0, 100.0) var navigation_clearance: float = 32.0
@export_range(1.0, 500.0) var building_interaction_distance: float = 100.0
@export_range(0.0, 100.0) var building_interaction_close_margin: float = 12.0
@export_group("References")
@export var player: PlayerData
@export var economy: EconomyData
@export var wave_sequence: WaveSequenceData
@export_group("Camera")
@export var camera_zoom: float = 2.0
@export var camera_smoothing: float = 7.0
@export var camera_offset: Vector2 = Vector2.ZERO


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not bounds.position.is_finite() or not bounds.size.is_finite() or bounds.size.x <= 0 or bounds.size.y <= 0 or tile_size <= 0:
		errors.append("World bounds and tile size must be positive")
	if player == null or economy == null or wave_sequence == null:
		errors.append("Player, economy and wave sequence are required")
	if camera_zoom <= 0 or camera_smoothing < 0:
		errors.append("Invalid camera zoom or smoothing speed")
	if navigation_cell_size <= 0 or navigation_clearance <= 0:
		errors.append("Invalid navigation cell size or clearance")
	if not is_finite(building_interaction_distance) or building_interaction_distance <= 0:
		errors.append("Building interaction distance must be positive")
	if not is_finite(building_interaction_close_margin) or building_interaction_close_margin < 0:
		errors.append("Building interaction close margin must be finite and nonnegative")
	return errors
