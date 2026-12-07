extends VBoxContainer
## The supply shop and pre-battle loadout share the same weapon cards.

signal buy_requested(id: String)
signal equip_requested(id: String)
signal start_requested
signal back_requested

const Profile = preload("res://scripts/progression/campaign_profile.gd")

var heading := Label.new()
var subtitle := Label.new()
var scroll := ScrollContainer.new()
var cards := VBoxContainer.new()
var start := Button.new()
var back := Button.new()
var buy_targets: Array[Button] = []
var equip_targets: Array[Button] = []


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	heading.add_theme_font_size_override("font_size", 62)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(heading)
	subtitle.add_theme_color_override("font_color", Color("f4cb7b"))
	add_child(subtitle)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("separation", 16)
	scroll.add_child(cards)
	start.name = "Start"
	start.text = "START_WAVE"
	start.theme_type_variation = &"BattleButton"
	start.custom_minimum_size.y = 118
	start.pressed.connect(func() -> void: start_requested.emit())
	add_child(start)
	back.name = "Back"
	back.text = "SETTINGS_BACK"
	back.custom_minimum_size.y = 106
	back.pressed.connect(func() -> void: back_requested.emit())
	add_child(back)


func present(preparing: bool, map_title: String, campaign: Array[CampaignMap]) -> void:
	heading.text = "CAMPAIGN_PREPARE" if preparing else "SUPPLY_SHOP"
	subtitle.text = tr(map_title) if preparing else tr("SUPPLY_BALANCE") % Profile.balance()
	start.visible = preparing
	buy_targets.clear()
	equip_targets.clear()
	for child in cards.get_children():
		cards.remove_child(child)
		child.queue_free()
	for item: Dictionary in Profile.weapon_catalog():
		var weapon: AbilityData = item.resource
		var owned := Profile.owns_weapon(item.id)
		if preparing and not owned:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		var panel := PanelContainer.new()
		var box := StyleBoxFlat.new()
		box.bg_color = Color("21372e")
		box.border_color = Color("50654f")
		box.set_border_width_all(2)
		box.set_corner_radius_all(16)
		for side: Side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
			box.set_content_margin(side, 18)
		panel.add_theme_stylebox_override("panel", box)
		cards.add_child(panel)
		panel.add_child(row)
		var icon := TextureRect.new()
		icon.texture = weapon.icon
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(100, 100)
		row.add_child(icon)
		var details := VBoxContainer.new()
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		details.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(details)
		_add_label(details, tr(weapon.display_name), 38)
		_add_label(details, tr(weapon.description), 30)
		var button := Button.new()
		button.name = item.id
		button.add_theme_font_size_override("font_size", 32)
		button.custom_minimum_size = Vector2(230, 110)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(button)
		if owned:
			button.disabled = Profile.equipped_weapon_id() == item.id
			button.text = "SUPPLY_EQUIPPED" if button.disabled else "SUPPLY_EQUIP"
			button.accessibility_name = "%s · %s" % [tr(button.text), tr(weapon.display_name)]
			button.pressed.connect(equip_requested.emit.bind(item.id))
			if not button.disabled:
				equip_targets.append(button)
				if not preparing and Profile.tutorial_step() == "equip":
					_show_weapon_on_action(button, weapon)
			continue
		var required: String = item.requires_map
		var affordable := Profile.balance() >= int(item.price)
		var unlocked := required.is_empty() or int(Profile.map_progress(required).wins) > 0
		button.disabled = not unlocked or not affordable
		button.text = tr("SUPPLY_PRICE") % item.price if button.disabled else tr("SUPPLY_BUY") % item.price
		button.accessibility_name = "%s · %s" % [tr(weapon.display_name), button.text]
		if not unlocked:
			for map: CampaignMap in campaign:
				if map.id == required:
					_add_label(details, tr("SUPPLY_REQUIRES") % tr(map.title_key), 28)
					break
		elif not affordable:
			_add_label(details, tr("SUPPLY_SHORT") % (int(item.price) - Profile.balance()), 28)
		else:
			button.pressed.connect(buy_requested.emit.bind(item.id))
			buy_targets.append(button)
			if Profile.tutorial_step() == "buy":
				_show_weapon_on_action(button, weapon)


func _show_weapon_on_action(button: Button, weapon: AbilityData) -> void:
	# Keep the item identifiable when the tutorial dims the surrounding card.
	button.icon = weapon.icon
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 68)
	button.custom_minimum_size.x += 78


func _add_label(parent: Control, value: String, font_size: int) -> void:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
