@tool
extends Control

var player: PlayerData
var animation := &"idle"
var _time := 0.0


func display(value: PlayerData) -> void:
	player = value
	custom_minimum_size.y = 145
	queue_redraw()


func _process(delta: float) -> void:
	if player != null and is_visible_in_tree() and player.sprite_frames != null:
		_time += delta
		queue_redraw()


func _draw() -> void:
	if player == null:
		return
	var center := size / 2
	var scale_value := minf(1.0, minf(size.x, size.y) / (maxf(player.pickup_radius, 1.0) * 2.35))
	var texture := player.texture
	var frames := player.sprite_frames
	if frames != null:
		var preview := animation if frames.has_animation(animation) and frames.get_frame_count(animation) > 0 else &"idle"
		var count := frames.get_frame_count(preview) if frames.has_animation(preview) else 0
		if count > 0:
			var frame := floori(_time * frames.get_animation_speed(preview)) % count
			texture = frames.get_frame_texture(preview, frame)
	if texture != null:
		var dimensions := texture.get_size() * player.visual_scale * scale_value
		var position := center + player.visual_offset * scale_value - dimensions / 2
		draw_texture_rect(texture, Rect2(position, dimensions), false)
	_draw_radius(center, player.collision_radius * scale_value, Color("f0b46b"))
	_draw_radius(center, player.hitbox_radius * scale_value, Color("80d4be"))
	_draw_radius(center, player.pickup_radius * scale_value, Color("83aaff"))
	var mount := center + player.weapon_offset * scale_value
	var art := player.weapon_art
	if art != null and art.texture != null:
		var dimensions := art.texture.get_size() * art.sprite_scale * scale_value
		draw_texture_rect(art.texture, Rect2(mount + art.offset * scale_value - dimensions / 2, dimensions), false)
	var muzzle := mount + player.muzzle_offset * scale_value
	draw_line(mount, muzzle, Color(1, 1, 1, 0.6))
	draw_circle(muzzle, 3, Color.WHITE)


func _draw_radius(center: Vector2, radius: float, color: Color) -> void:
	if is_finite(radius) and radius > 0:
		draw_arc(center, radius, 0, TAU, 64, color, 1.5, true)
