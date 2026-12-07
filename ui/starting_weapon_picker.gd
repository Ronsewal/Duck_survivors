class_name StartingWeaponPicker
extends PanelContainer

signal picked(ability: AbilityData)
signal cancelled

const OPTIONS: Array[AbilityData] = [
	preload("res://data/abilities/starting/pistol.tres"),
	preload("res://data/abilities/starting/uzi.tres"),
	preload("res://data/abilities/starting/bat.tres"),
	preload("res://data/abilities/starting/bazooka.tres"),
	preload("res://data/abilities/starting/shotgun.tres"),
	preload("res://data/abilities/starting/sniper.tres"),
]

var buttons: Array[Button] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := StyleBoxFlat.new()
	background.bg_color = Color("182328")
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		background.set_content_margin(side, 28)
	add_theme_stylebox_override("panel", background)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 20)
	add_child(layout)
	var heading := Label.new()
	heading.text = "START_WEAPON_TITLE"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 48)
	layout.add_child(heading)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	layout.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 14)
	scroll.add_child(list)
	for option: AbilityData in OPTIONS:
		var button := Button.new()
		button.name = option.id
		button.custom_minimum_size.y = 118
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.icon = option.icon
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 96)
		button.add_theme_font_size_override("font_size", 30)
		button.pressed.connect(picked.emit.bind(option))
		list.add_child(button)
		buttons.append(button)
	var back := Button.new()
	back.text = "START_WEAPON_BACK"
	back.custom_minimum_size.y = 104
	back.pressed.connect(cancelled.emit)
	layout.add_child(back)
	_refresh_labels()
	buttons[0].grab_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_labels()


func _refresh_labels() -> void:
	for index: int in buttons.size():
		var option := OPTIONS[index]
		buttons[index].text = "%s\n%s" % [tr(option.display_name), tr(option.description)]
