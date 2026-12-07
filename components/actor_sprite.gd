@tool
class_name ActorSprite
extends Sprite2D
## Static PNG and authored frames share the same pivot and facing.

var frames_visual: AnimatedSprite2D
var rest_position: Vector2
var _step_phase := 0.0
var _playing_state: StringName


func configure(picture: Texture2D, frames: SpriteFrames, center: Vector2, size_scale: Vector2) -> void:
	texture = picture
	rest_position = center
	position = center
	scale = size_scale
	if frames != null:
		if frames_visual == null:
			frames_visual = AnimatedSprite2D.new()
			add_sibling(frames_visual)
			# Keep both representations behind weapons and status indicators.
			get_parent().move_child(frames_visual, get_index() + 1)
		if frames_visual.sprite_frames != frames:
			frames_visual.sprite_frames = frames
			_playing_state = &""
	elif frames_visual != null:
		frames_visual.queue_free()
		frames_visual = null


func pose(state: StringName, fallback: StringName, moving: bool, delta: float, bob_height: float) -> void:
	var play_frames := false
	if frames_visual != null:
		var frames := frames_visual.sprite_frames
		if not frames.has_animation(state) or frames.get_frame_count(state) == 0:
			state = fallback
		play_frames = frames.has_animation(state) and frames.get_frame_count(state) > 0
		frames_visual.visible = play_frames
		if play_frames:
			frames_visual.position = Vector2(-rest_position.x if flip_h else rest_position.x, rest_position.y)
			frames_visual.scale = scale
			frames_visual.flip_h = flip_h
			frames_visual.modulate = modulate
			if _playing_state != state:
				frames_visual.play(state)
				_playing_state = state
		else:
			if not _playing_state.is_empty():
				frames_visual.stop()
			_playing_state = &""
	visible = not play_frames
	_step_phase = fmod(_step_phase + delta * 12.0, TAU) if moving else 0.0
	position = Vector2(-rest_position.x if flip_h else rest_position.x, rest_position.y - absf(sin(_step_phase)) * bob_height)


func hit_flash() -> void:
	ArtFeedback.flash(self)
	if frames_visual != null:
		ArtFeedback.flash(frames_visual)


func clear_pose() -> void:
	hide()
	if frames_visual != null:
		frames_visual.hide()
		frames_visual.stop()
	_playing_state = &""


func top_at_rest() -> float:
	var height := texture.get_height() if texture != null else 0
	if frames_visual != null:
		var frames := frames_visual.sprite_frames
		for state: StringName in frames.get_animation_names():
			for i: int in frames.get_frame_count(state):
				var picture := frames.get_frame_texture(state, i)
				if picture != null:
					height = maxi(height, picture.get_height())
	return rest_position.y - height * scale.y * 0.5


static func preview_texture(picture: Texture2D, frames: SpriteFrames, state: StringName) -> Texture2D:
	if frames != null and frames.has_animation(state) and frames.get_frame_count(state) > 0:
		return frames.get_frame_texture(state, 0)
	return picture
