class_name ArtFeedback
extends RefCounted


static func draw_shadow(item: Node2D, center: Vector2, radii: Vector2) -> void:
	if radii.x > 0 and radii.y > 0:
		item.draw_set_transform(center, 0, radii)
		item.draw_circle(Vector2.ZERO, 1, Color(0.07, 0.13, 0.1, 0.35))
		item.draw_set_transform(Vector2.ZERO)


static func flash(item: CanvasItem) -> void:
	if not LocaleSettings.initialize(item.get_tree()).enabled(LocaleSettings.EFFECTS):
		return
	var active := item.get_meta(&"hit_tween", null) as Tween if item.has_meta(&"hit_tween") else null
	if active != null:
		active.kill()
	item.self_modulate = Color(1.0, 0.48, 0.48)
	var tween := item.create_tween()
	item.set_meta(&"hit_tween", tween)
	tween.tween_property(item, "self_modulate", Color.WHITE, 0.12)


static func burst(parent: Node2D, picture: Texture2D, point: Vector2, angle: float, sprite_scale: float, offset: Vector2 = Vector2.ZERO) -> void:
	if not LocaleSettings.initialize(parent.get_tree()).enabled(LocaleSettings.EFFECTS):
		return
	var sprite := Sprite2D.new()
	sprite.texture = picture
	sprite.position = point
	sprite.rotation = angle
	sprite.scale = Vector2.ONE * sprite_scale
	sprite.offset = offset
	sprite.add_to_group(LocaleSettings.OPTIONAL_EFFECTS_GROUP)
	parent.add_child(sprite)
	var tween := sprite.create_tween()
	tween.tween_property(sprite, "modulate:a", 0.0, 0.12)
	tween.tween_callback(sprite.queue_free)


static func muzzle_flash(parent: Node2D, point: Vector2, angle: float, tint: Color) -> void:
	burst(parent, preload("res://assets/effects/muzzle_flash.png"), point, angle, 0.3, Vector2(40, 0))
	sparks(parent, point, angle, 24, tint)


static func sparks(parent: Node2D, origin: Vector2, angle: float, spread: float, tint: Color) -> void:
	if not LocaleSettings.initialize(parent.get_tree()).enabled(LocaleSettings.EFFECTS):
		return
	var particles := CPUParticles2D.new()
	particles.emitting = false
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.amount = 6
	particles.lifetime = 0.12
	particles.gravity = Vector2.ZERO
	particles.direction = Vector2.from_angle(angle)
	particles.spread = spread
	particles.initial_velocity_min = 65
	particles.initial_velocity_max = 125
	particles.scale_amount_min = 2
	particles.scale_amount_max = 4
	particles.color = tint
	particles.position = origin
	particles.add_to_group(LocaleSettings.OPTIONAL_EFFECTS_GROUP)
	particles.finished.connect(particles.queue_free)
	parent.add_child(particles)
	particles.emitting = true
