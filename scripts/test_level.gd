extends Node2D
## C02 exploration scene. Combat and session phases are added in later tasks.

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
var player: PlayerController
@onready var map: LevelMap = $Map
@onready var joystick: FloatingJoystick = $HUD/Layout/Joystick


func _ready() -> void:
	var errors := map.validate_layout()
	if not errors.is_empty():
		push_error("Invalid level: %s" % "; ".join(errors))
		return
	player = PLAYER_SCENE.instantiate() as PlayerController
	player.data = map.data.player
	$Map/Objects.add_child(player)
	player.position = map.get_node("PlayerSpawn").position
	player.joystick = joystick
	joystick.radius = player.data.joystick_radius
	joystick.dead_zone = player.data.joystick_dead_zone
	configure_camera()
	$HUD/Layout/Header/Row/Menu.pressed.connect(_open_menu)
	$HUD/Layout/Header/Row/Restart.pressed.connect(_restart)


func configure_camera() -> void:
	var config: LevelData = map.data
	player.camera.zoom = Vector2.ONE * config.camera_zoom
	player.camera.offset = config.camera_offset
	player.camera.position_smoothing_enabled = true
	player.camera.position_smoothing_speed = config.camera_smoothing
	player.camera.limit_left = int(config.bounds.position.x)
	player.camera.limit_top = int(config.bounds.position.y)
	player.camera.limit_right = int(config.bounds.end.x)
	player.camera.limit_bottom = int(config.bounds.end.y)
	player.camera.reset_smoothing()


func _open_menu() -> void:
	player.reset_input()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _restart() -> void:
	player.reset_input()
	get_tree().reload_current_scene()
