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
	for index: int in 5:
		var button := SlotButton.new()
		button.custom_minimum_size = Vector2(170, 108)
		button.add_theme_constant_override("icon_max_width", 52)
		button.expand_icon = true
		button.add_theme_font_size_override("font_size", 28)
		button.focus_mode = Control.FOCUS_NONE
		if index == 0:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("213c32")
			style.set_border_width_all(3)
			style.border_color = Color("d4b771")
			button.add_theme_stylebox_override("normal", style)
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
