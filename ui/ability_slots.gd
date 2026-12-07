class_name AbilitySlots
extends VBoxContainer

class SlotButton extends Button:
	func _make_custom_tooltip(for_text: String) -> Object:
		var label := Label.new()
		label.text = for_text
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = minf(640, get_viewport_rect().size.x - 48)
		label.add_theme_font_size_override("font_size", 28)
		return label


var buttons: Array[Button] = []


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	var slot_style := StyleBoxTexture.new()
	slot_style.texture = preload("res://assets/ui/panels/ability_slot.png")
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		slot_style.set_texture_margin(side, 20)
		slot_style.set_content_margin(side, 8)
	var other_style := slot_style.duplicate() as StyleBoxTexture
	other_style.modulate_color = Color(0.75, 0.81, 0.79, 0.85)
	for index: int in 5:
		var button := SlotButton.new()
		button.custom_minimum_size = Vector2(170, 108)
		button.add_theme_constant_override("icon_max_width", 52)
		button.expand_icon = true
		button.add_theme_font_size_override("font_size", 28)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_stylebox_override("normal", slot_style if index == 0 else other_style)
		button.add_theme_stylebox_override("hover", slot_style)
		add_child(button)
		buttons.append(button)


func refresh(loadout: AbilityLoadout, stats: StatBlock, perks: PerkSystem = null) -> void:
	var ordered: Array[StringName] = [loadout.starting_id]
	for ability_id: StringName in loadout.levels:
		if ability_id != loadout.starting_id:
			ordered.append(ability_id)
	for index: int in buttons.size():
		var button: Button = buttons[index]
		if index < ordered.size():
			var ability: AbilityData = loadout.find(ordered[index])
			var rank: int = loadout.levels[ability.id]
			button.icon = ability.icon
			button.text = "%d/%d" % [rank, ability.level_cap()]
			button.tooltip_text = AbilityDescriptions.current(ability, rank, perks.ability_stats(ability) if perks != null else stats)
		else:
			button.icon = null
			button.text = "—"
			button.tooltip_text = tr("EMPTY_ABILITY_SLOT")
