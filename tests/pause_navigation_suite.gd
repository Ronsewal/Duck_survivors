extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var level := preload("res://scenes/core_level.tscn").instantiate()
	tree.root.add_child(level)
	level.pause_controller.reset()
	level.session.start_wave()
	level.experience.add_experience(10)
	var cards: Control = level.get_node("HUD/Layout/LevelUp")
	var pause: Control = level.pause_panel
	var content: VBoxContainer = pause.content
	var offered: Array = level.choices.offers.duplicate()
	tree.root.go_back_requested.emit()
	check.call(tree.paused and pause.visible and not cards.visible, "Back from a pending choice opens the pause menu")
	content.get_node("SettingsButton").pressed.emit()
	level.pause_controller.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	level.pause_controller.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check.call(pause.get_node("Settings").is_visible_in_tree() and tree.paused, "Settings stay open and paused across application background and foreground")
	var elapsed: float = level.session.elapsed
	await tree.create_timer(0.1).timeout
	check.call(level.session.elapsed == elapsed, "The active wave clock stays frozen in settings")
	tree.root.go_back_requested.emit()
	check.call(tree.paused and content.is_visible_in_tree(), "Back from settings returns to pause")
	content.get_node("Menu").pressed.emit()
	check.call(pause.get_node("Confirm").is_visible_in_tree(), "Leaving an unfinished session requires confirmation")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	tree.root.push_input(escape, true)
	check.call(tree.paused and content.is_visible_in_tree(), "Escape cancels exit and keeps the session paused")
	content.get_node("Menu").pressed.emit()
	pause.get_node("Confirm/Panel/Content/Cancel").pressed.emit()
	content.get_node("Resume").pressed.emit()
	check.call(tree.paused and cards.visible and level.choices.offers == offered, "Resuming restores exactly the pending choices")
	cards.get_node("Center/Panel/Content/Actions/Skip").pressed.emit()
	check.call(not tree.paused and not pause.visible and not cards.visible, "Resolving the last modal resumes the wave")
	level.session.defeat()
	level.pause_controller.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check.call(level.result_panel.visible and not pause.visible and not tree.paused, "Focus changes keep a completed session on its result screen")
	level.free()
