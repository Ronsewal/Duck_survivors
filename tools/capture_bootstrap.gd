extends SceneTree
## Optional visual check: run with a rendering driver, not --headless.


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	root.add_child(packed.instantiate())
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var result: Error = image.save_png("res://.tools/bootstrap.png")
	print("Bootstrap image saved; result = ", result)
	quit(0 if result == OK else 1)
