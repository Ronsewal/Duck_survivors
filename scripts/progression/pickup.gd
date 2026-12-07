class_name Pickup
extends Node2D

enum Kind { EXPERIENCE, HEALTH, MAGNET }

const TEXTURES := [
	preload("res://assets/pickups/experience.png"),
	preload("res://assets/pickups/health.png"),
	preload("res://assets/pickups/magnet.png"),
]

var kind: Kind = Kind.EXPERIENCE
var amount: float = 1.0
var manager: LootManager
var attracted: bool = false
var collected: bool = false


func _physics_process(delta: float) -> void:
	var player: PlayerController = manager.player
	if collected or not player.can_pickup() or not manager.enabled:
		return
	var distance: float = global_position.distance_to(player.global_position)
	var radius: float = player.stats.value(&"pickup_radius", player.data.pickup_radius)
	if distance <= radius:
		attracted = true
	if attracted:
		global_position = global_position.move_toward(player.global_position, player.data.pickup_speed * delta)
		if global_position.distance_to(player.global_position) <= player.data.collision_radius:
			collect()


func collect() -> void:
	if collected or not manager.enabled or not manager.player.can_pickup():
		return
	collected = true
	match kind:
		Kind.EXPERIENCE:
			var gained: float = amount * manager.player.stats.value(&"experience_multiplier", manager.player.data.experience_multiplier)
			manager.experience.add_experience(gained)
			manager.collected_xp += gained
		Kind.HEALTH:
			manager.player.health.heal(amount)
		Kind.MAGNET:
			manager.attract_all_experience()
	queue_free()


func _draw() -> void:
	var picture: Texture2D = TEXTURES[kind]
	var size := picture.get_size() * 0.4
	draw_texture_rect(picture, Rect2(-size / 2, size), false)
