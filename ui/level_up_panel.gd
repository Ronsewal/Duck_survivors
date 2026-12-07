class_name LevelUpPanel
extends ColorRect

@onready var _panel: ScrollContainer = $Center/Panel
@onready var _content: VBoxContainer = $Center/Panel/Content
@onready var _cards: Array[Button] = [
	_content.get_node("Card0") as Button,
	_content.get_node("Card1") as Button,
	_content.get_node("Card2") as Button,
]
@onready var _reroll: Button = _content.get_node("Actions/Reroll")

var _choices: LevelUpChoices
var _stats: StatBlock
var _perks: PerkSystem


func _ready() -> void:
	resized.connect(_fit_panel)
	_content.minimum_size_changed.connect(_fit_panel)


func render(choices: LevelUpChoices, stats: StatBlock, perks: PerkSystem = null) -> void:
	_choices = choices
	_stats = stats
	_perks = perks
	_refresh()
	_panel.scroll_vertical = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and visible and _choices != null:
		_refresh()


func _refresh() -> void:
	_content.get_node("Pending").text = tr("LEVEL_UP_PENDING") % [_choices.progress.level, _choices.progress.pending_levelups]
	for index: int in _cards.size():
		var card := _cards[index]
		card.visible = index < _choices.offers.size() or (index == 0 and _choices.fallback_available)
		card.icon = null
		if index < _choices.offers.size():
			_render_offer(card, _choices.offers[index])
		elif card.visible:
			card.text = "%s\n%s" % [
				tr("FALLBACK_DAMAGE") % _choices.loadout.data.fallback_damage_bonus,
				tr("LEVEL_UP_FALLBACK_DESCRIPTION"),
			]
		else:
			card.text = ""
	_reroll.text = tr("REROLL_BUTTON") % _choices.rerolls_remaining
	_reroll.disabled = _choices.rerolls_remaining <= 0 or _choices.fallback_available
	_fit_panel.call_deferred()


func _render_offer(card: Button, ability: AbilityData) -> void:
	var loadout := _choices.loadout
	var rank: int = loadout.levels.get(ability.id, 0)
	var source: AbilityData = ability.evolution_from if rank == 0 else null
	var source_rank: int = loadout.levels.get(source.id, 0) if source != null else 0
	var replaces_starting := source != null and source.id == loadout.starting_id
	var stats: StatBlock = _perks.ability_stats(ability, replaces_starting) if _perks != null else _stats
	var source_stats: StatBlock = _perks.ability_stats(source) if _perks != null and source_rank > 0 else _stats
	var title: String = tr(ability.display_name) if not ability.display_name.is_empty() else ability.id
	card.icon = ability.icon
	card.text = "%s\n%s\n%s\n%s" % [
		title,
		AbilityDescriptions.offer_rank(ability, rank),
		AbilityDescriptions.offer_description(ability, rank),
		AbilityDescriptions.offer_details(ability, rank, stats, source_rank, source_stats),
	]


func _fit_panel() -> void:
	var margin := _panel.get_theme_stylebox("panel").get_minimum_size().y
	_panel.custom_minimum_size.y = minf($Center.size.y, _content.get_combined_minimum_size().y + margin)
