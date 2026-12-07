extends SceneTree
## Sample the overlap of two real game entities before and after crossing their pivots.

const ArtSuite := preload("res://tests/art_pipeline_suite.gd")
var viewport := SubViewport.new()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	viewport.size = Vector2i(96, 96)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var world := Node2D.new()
	world.y_sort_enabled = true
	viewport.add_child(world)
	var slot := BuildingSlot.new()
	slot.building = preload("res://data/buildings/farm.tres").duplicate()
	slot.building.texture = ArtSuite.tile(1)
	slot.building.visual_offset = Vector2(0, -12)
	slot.position = Vector2(48, 58)
	slot.initial_state = BuildingSlot.InitialState.BUILT
	world.add_child(slot)
	var duck := preload("res://scenes/player.tscn").instantiate() as PlayerController
	duck.data = preload("res://data/player/default_player.tres").duplicate()
	duck.data.texture = ArtSuite.tile(0)
	duck.data.visual_offset = Vector2(0, -12)
	duck.data.visual_scale = Vector2.ONE
	duck.position = Vector2(48, 55)
	world.add_child(duck)
	duck.camera.enabled = false
	duck.set_physics_process(false)
	await _sample(Vector2i(43, 44), Color.SEA_GREEN, "Building covers the duck behind its foot pivot")
	duck.position.y = 61
	await _sample(Vector2i(43, 44), Color.ROYAL_BLUE, "Duck covers the building after crossing its pivot")
	await _sample(Vector2i(57, 48), Color.GOLD, "Right-facing PNG shows its asymmetric mark on the right")
	duck.visual.flip_h = true
	duck._sync_animation()
	await _sample(Vector2i(39, 48), Color.GOLD, "Horizontal reflection moves the mark to the left")
	duck._enter_ghost(DamageEvent.new())
	var ghost_mark := Color.GOLD * duck.visual.modulate
	await _sample(Vector2i(39, 48), Color.SEA_GREEN.blend(ghost_mark), "Ghost tint and alpha blend the PNG with the building underneath")
	var frames := SpriteFrames.new()
	frames.add_animation(&"walk")
	frames.set_animation_speed(&"walk", 12)
	frames.set_animation_loop(&"walk", false)
	frames.add_frame(&"walk", ArtSuite.tile(0))
	frames.add_frame(&"walk", ArtSuite.tile(1))
	duck.visual.modulate = Color.WHITE
	duck.visual.configure(null, frames, duck.data.visual_offset, Vector2.ONE)
	duck.visual.pose(&"walk", &"idle", true, 0, 0)
	# Outside the building bounds, the sampled pixel can only come from the duck.
	duck.position.x = 74
	await create_timer(0.35).timeout
	await _sample(Vector2i(78, 48), Color.SEA_GREEN, "The authored sheet advances to its second frame")
	viewport.free()
	quit(1 if failures else 0)


func _sample(point: Vector2i, expected: Color, description: String) -> void:
	await RenderingServer.frame_post_draw
	var actual := viewport.get_texture().get_image().get_pixelv(point)
	var difference := Vector3(actual.r - expected.r, actual.g - expected.g, actual.b - expected.b)
	if difference.length() > 0.04:
		failures += 1
		printerr("FAIL ", description, " expected ", expected, " saw ", actual)
	else:
		print("PASS ", description)
