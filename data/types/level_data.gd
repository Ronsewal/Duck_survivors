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
@export_group("Session")
## -1 uses the starting coins from EconomyData.
@export_range(-1, 1000000, 1, "or_greater") var starting_coins: int = -1
## Empty uses the starting ability from PlayerData.
@export var starting_ability: AbilityData
@export var music: AudioStream
@export_group("Camera")
## A zero rectangle uses the world bounds.
@export var camera_bounds: Rect2
@export var camera_zoom: float = 2.0
@export var camera_smoothing: float = 7.0
@export var camera_offset: Vector2 = Vector2.ZERO


func effective_camera_bounds() -> Rect2:
	return bounds if camera_bounds == Rect2() else camera_bounds


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not bounds.position.is_finite() or not bounds.size.is_finite() or bounds.size.x <= 0 or bounds.size.y <= 0 or tile_size <= 0:
		errors.append("World bounds and tile size must be positive")
	if player == null or economy == null or wave_sequence == null:
		errors.append("Player, economy and wave sequence are required")
	if starting_coins < -1:
		errors.append("Starting coins must be nonnegative or -1 to use EconomyData")
	if camera_zoom <= 0 or camera_smoothing < 0 or not camera_offset.is_finite():
		errors.append("Invalid camera zoom, smoothing speed or offset")
	if camera_bounds != Rect2():
		if not camera_bounds.position.is_finite() or not camera_bounds.size.is_finite() or camera_bounds.size.x <= 0 or camera_bounds.size.y <= 0:
			errors.append("Camera bounds must be a finite rectangle with positive size")
		elif not bounds.encloses(camera_bounds):
			errors.append("Camera bounds must lie inside world bounds")
	if navigation_cell_size <= 0 or not is_finite(navigation_clearance) or navigation_clearance <= 0:
		errors.append("Invalid navigation cell size or clearance")
	if not is_finite(building_interaction_distance) or building_interaction_distance <= 0:
		errors.append("Building interaction distance must be positive")
	if not is_finite(building_interaction_close_margin) or building_interaction_close_margin < 0:
		errors.append("Building interaction close margin must be finite and nonnegative")
	return errors
