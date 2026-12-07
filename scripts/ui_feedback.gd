extends AudioStreamPlayer

const VIBRATION_MS := 20


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	bus = LocaleSettings.SOUND_BUS
	stream = load("res://assets/audio/ui_click.wav")
	get_tree().node_added.connect(_register_button)


func _register_button(node: Node) -> void:
	# The same button can enter the tree again when a panel is moved or reopened.
	if node is BaseButton and not node.pressed.is_connected(_play_feedback):
		# Let settings toggles apply their new value before responding to this press.
		node.pressed.connect(_play_feedback, CONNECT_DEFERRED)


func _play_feedback() -> void:
	var settings := LocaleSettings.initialize(get_tree())
	if settings.enabled(LocaleSettings.SOUND):
		play()
	settings.vibrate(VIBRATION_MS)
