class_name EnemyVisual
extends Node2D
## Presentation only. Physics, hitboxes and debug overlays stay on the actor.

var actor: EnemyController


func _physics_process(delta: float) -> void:
	if not actor.simulation_enabled or not actor.health.is_alive():
		return
	var desired: Vector2 = actor.desired_look_direction()
	var angle: float = rotate_toward(actor.look_direction.angle(), desired.angle(), actor.data.look_turn_speed * delta)
	actor.look_direction = Vector2.from_angle(angle)
	queue_redraw()


func _draw() -> void:
	var radius: float = actor.data.collision_radius
	draw_circle(Vector2(3, 6), radius, Color(0.07, 0.13, 0.1, 0.35))
	if actor.data.sprite != null:
		var texture_size := actor.data.sprite.get_size() * actor.data.sprite_scale
		draw_texture_rect(actor.data.sprite, Rect2(actor.data.sprite_offset - texture_size * 0.5, texture_size), false)
		return
	draw_circle(Vector2.ZERO, radius, Color("263e33"))
	draw_circle(Vector2(0, -3), maxf(0, radius - 3), actor.data.preview_color)
	var forward: Vector2 = actor.look_direction
	var side := Vector2(-forward.y, forward.x)
	var center: Vector2 = forward * actor.data.face_offset
	for sign_value: float in [-1.0, 1.0]:
		var eye: Vector2 = center + side * 5.0 * sign_value
		draw_circle(eye, 3.5, Color("e5e5c7"))
		draw_circle(eye + forward * 1.3, 2.2, Color("263e33"))
