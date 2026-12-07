class_name EnemyVisual
extends Node2D
## Presentation only. Physics, hitboxes and debug overlays stay on the actor.

var actor: EnemyController
var sprite: ActorSprite
var art_top := 0.0


func _ready() -> void:
	var data := actor.data
	if data.sprite != null or data.sprite_frames != null:
		sprite = ActorSprite.new()
		add_child(sprite)
		sprite.configure(data.sprite, data.sprite_frames, data.sprite_offset, Vector2.ONE * data.sprite_scale)
		art_top = sprite.top_at_rest()
		sprite.pose(&"idle", &"idle", false, 0, data.bob_height)
	actor.health.damaged.connect(_on_hit)


func _on_hit(_event: DamageEvent, amount: float, _critical: bool) -> void:
	if amount > 0:
		if sprite == null or (sprite.visible and sprite.texture == null):
			ArtFeedback.flash(self)
		else:
			sprite.hit_flash()


func _physics_process(delta: float) -> void:
	if sprite != null and sprite.frames_visual != null:
		sprite.frames_visual.speed_scale = 1.0 if actor.simulation_enabled else 0.0
	if not actor.simulation_enabled or not actor.health.is_alive():
		return
	var desired: Vector2 = actor.desired_look_direction()
	var angle: float = rotate_toward(actor.look_direction.angle(), desired.angle(), actor.data.look_turn_speed * delta)
	actor.look_direction = Vector2.from_angle(angle)
	if sprite != null:
		if actor.data.mirror_facing and absf(actor.look_direction.x) > 0.01:
			sprite.flip_h = actor.look_direction.x < 0
		var moving := actor.velocity.length_squared() > 1.0
		var state := &"walk" if moving else &"idle"
		match actor.attack_controller.phase():
			EnemyAttack.Phase.WINDUP: state = &"windup"
			EnemyAttack.Phase.RECOVERY: state = &"recovery"
			EnemyAttack.Phase.CHARGE: state = &"charge"
		sprite.pose(state, &"idle", moving, delta, actor.data.bob_height)
	queue_redraw()


func _draw() -> void:
	var radius: float = actor.data.collision_radius
	ArtFeedback.draw_shadow(self, actor.data.shadow_offset, actor.data.shadow_radii)
	if actor.data.elite:
		draw_set_transform(Vector2(0, 5), 0, Vector2(1, 0.48))
		draw_arc(Vector2.ZERO, radius + 9, 0, TAU, 32, Color("492b25"), 9, true)
		draw_arc(Vector2.ZERO, radius + 9, 0, TAU, 32, Color("ffd778"), 5, true)
		draw_set_transform(Vector2.ZERO)
	if sprite != null and (sprite.texture != null or not sprite.visible):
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
