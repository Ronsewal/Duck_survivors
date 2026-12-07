extends RefCounted


static func fixture_library(count: int) -> Array[AbilityData]:
	var result: Array[AbilityData] = []
	for index: int in count:
		var ability := (load("res://data/abilities/pistol.tres") as AbilityData).duplicate(true) as AbilityData
		ability.id = StringName("fixture_ability_%d" % index)
		result.append(ability)
	return result


static func fixture_player(library: Array[AbilityData]) -> PlayerData:
	var data := (load("res://data/player/default_player.tres") as PlayerData).duplicate(true) as PlayerData
	data.starting_ability = library[0]
	data.experience = data.experience.duplicate(true) as ExperienceData
	data.experience.thresholds = [1]
	return data


static func ids(offers: Array[AbilityData]) -> Array[StringName]:
	var result: Array[StringName] = []
	for offer: AbilityData in offers:
		result.append(offer.id)
	return result


static func run(tree: SceneTree, check: Callable) -> void:
	var library := fixture_library(6)
	var data := fixture_player(library)
	var loadout := AbilityLoadout.new(data, library)
	for index: int in range(1, 5):
		loadout.grant(library[index].id)
	check.call(loadout.levels.size() == 5 and not loadout.grant(library[5].id), "Starting plus four additional slots reject a sixth ability")
	for index: int in 4:
		loadout.grant(library[0].id)
	check.call(loadout.levels[library[0].id] == 5 and not loadout.grant(library[0].id), "Normal ability stops at its five absolute levels")
	check.call(loadout.levels.size() == 5, "Upgrading an owned ability never creates a duplicate slot")
	library = fixture_library(6)
	data = fixture_player(library)
	library[1].enabled = false
	library[2].selection_weight = 0
	library[3].min_player_level = 10
	library[4].prerequisites = [&"missing_ability"]
	library[0].exclusive_group = &"exclusive_fixture"
	library[5].exclusive_group = &"exclusive_fixture"
	loadout = AbilityLoadout.new(data, library)
	check.call(ids(loadout.available(2)) == [library[0].id], "Pool filters disabled, zero-weight, minimum level, prerequisites and exclusive group")
	library[4].prerequisites = [library[0].id]
	check.call(loadout.available(10).size() == 3, "Newly satisfied prerequisites and player level unlock candidates")
	library = fixture_library(6)
	data = fixture_player(library)
	loadout = AbilityLoadout.new(data, library)
	var progress := ExperienceProgress.new(data.experience)
	progress.add_experience(1)
	var choices := LevelUpChoices.new(loadout, progress, 42)
	choices.roll()
	var first_ids := ids(choices.offers)
	check.call(first_ids.size() == 3 and first_ids[0] != first_ids[1] and first_ids[0] != first_ids[2] and first_ids[1] != first_ids[2], "Weighted sampling yields up to three unique offers without replacement")
	var twin := LevelUpChoices.new(loadout, progress, 42)
	twin.roll()
	check.call(ids(twin.offers) == first_ids, "Offer generation is reproducible from its seed")
	check.call(choices.reroll() and choices.reroll() and choices.reroll() and not choices.reroll() and choices.rerolls_remaining == 0 and progress.pending_levelups == 1, "Three rerolls refresh offers without consuming a pending level")
	check.call(not choices.choose(&"not_an_offer") and progress.pending_levelups == 1, "Unlisted choice cannot spend a level")
	check.call(choices.skip() and not choices.skip() and loadout.fallback_bonus == 0, "Skip consumes one level without granting a fallback bonus")
	# Full ordinary progression requires exactly 24 choices after the starting ability.
	library = fixture_library(5)
	data = fixture_player(library)
	loadout = AbilityLoadout.new(data, library)
	progress = ExperienceProgress.new(data.experience)
	progress.add_experience(24)
	choices = LevelUpChoices.new(loadout, progress, 99)
	choices.roll()
	var selected: int = 0
	while progress.pending_levelups > 0 and not choices.offers.is_empty():
		choices.choose(choices.offers[0].id)
		selected += 1
	var fully_maxed: bool = loadout.levels.size() == 5
	for ability_id: StringName in loadout.levels:
		fully_maxed = fully_maxed and loadout.levels[ability_id] == 5
	check.call(selected == 24 and progress.level == 25 and fully_maxed and loadout.fallback_bonus == 0, "Level 1 to 25 fills five abilities to level five in exactly 24 ordinary choices")
	progress.add_experience(1)
	choices.roll()
	check.call(choices.fallback_available and choices.offers.is_empty() and choices.choose_fallback() and loadout.fallback_bonus == 1, "Exhausted pool grants one flat damage bonus for a newly earned level")
	choices.roll()
	check.call(not choices.choose_fallback() and loadout.fallback_bonus == 1 and progress.pending_levelups == 0, "Fallback cannot trigger another reward without new XP")
	await _check_offer_cards(tree, check)
	# Integration: all world timers freeze, while modals can resolve stacked reasons.
	var level := (load("res://scenes/test_level.tscn") as PackedScene).instantiate()
	level.combat_enabled = false
	tree.root.add_child(level)
	level.pause_controller.pause_on_focus_loss = false
	await tree.physics_frame
	await tree.process_frame
	var enemy: EnemyController = level.spawn_enemy(load("res://data/enemies/tank.tres"), Vector2(1500, 1500))
	var bullet := Projectile.new()
	bullet.position = Vector2(350, 2000)
	bullet.event = DamageEvent.new(1, HealthComponent.Team.ALLY)
	bullet.remaining_lifetime = 2
	level.projectiles.add_child(bullet)
	level.player.health.receive(DamageEvent.new(1000, HealthComponent.Team.ENEMY))
	level.player.health.invulnerability_remaining = 0.8
	level.weapon.cooldown_remaining = 0.7
	var enemy_position: Vector2 = enemy.position
	var paused_burn := EffectData.new()
	paused_burn.kind = EffectData.Kind.BURNING
	paused_burn.amount = 3
	paused_burn.duration = 1
	paused_burn.interval = 0.03
	var burn_snapshots: Array[EffectSnapshot] = [EffectSnapshot.new(paused_burn, 20)]
	level.effects.impact(enemy.position, DamageEvent.new(0, HealthComponent.Team.ALLY), burn_snapshots, enemy.health)
	level.experience.add_experience(20)
	check.call(tree.paused and level.get_node("HUD/Layout/LevelUp").visible and level.experience.pending_levelups == 2, "Multiple earned levels open a real modal and pause the world")
	var reroll := level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Actions/Reroll") as Button
	var previous_rerolls: int = level.choices.rerolls_remaining
	reroll.pressed.emit()
	check.call(tree.paused and level.experience.pending_levelups == 2 and level.choices.rerolls_remaining == previous_rerolls - 1 and reroll.text == TranslationServer.translate("REROLL_BUTTON") % (previous_rerolls - 1), "The actual Reroll button refreshes its remaining count without spending either queued choice")
	await tree.create_timer(0.15, true).timeout
	check.call(level.player.ghost_remaining == 5 and is_equal_approx(level.player.health.invulnerability_remaining, 0.8) and is_equal_approx(level.weapon.cooldown_remaining, 0.7) and bullet.remaining_lifetime == 2 and enemy.position == enemy_position, "Level Up freezes Ghost, invulnerability, cooldown, projectiles and enemy movement together")
	check.call(enemy.health.state.health == 300, "Level Up also freezes status effect ticks")
	level.pause_controller.set_reason(&"pause", true)
	level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Card0").pressed.emit()
	check.call(tree.paused and level.experience.pending_levelups == 2, "A covered card cannot spend a pending upgrade")
	level.pause_controller.resume_manual()
	check.call(tree.paused and level.pause_controller.reasons.has(&"level_up"), "Closing manual pause cannot cancel a pending Level Up reason")
	level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Card0").pressed.emit()
	check.call(tree.paused and level.experience.pending_levelups == 1, "Choosing one upgrade leaves the next pending level paused")
	level.get_node("HUD/Layout/LevelUp/Center/Panel/Content/Actions/Skip").pressed.emit()
	check.call(not tree.paused and not level.get_node("HUD/Layout/LevelUp").visible, "World resumes only after all pending choices and pause reasons are cleared")
	level.pause_controller.pause_on_focus_loss = true
	level.pause_controller._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	level.pause_controller._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check.call(tree.paused and level.get_node("HUD/Layout/Pause").visible, "Losing focus pauses and returning focus does not resume silently")
	level.get_node("HUD/Layout/Pause/Center/Panel/Content/Resume").pressed.emit()
	check.call(not tree.paused, "Pause UI remains functional while the world is paused")
	level.experience.add_experience(10)
	var hq := level.get_node("Map/Objects/Hq") as BuildingSlot
	hq.health.receive(DamageEvent.new(10000, HealthComponent.Team.ENEMY))
	check.call(level.defeated and not tree.paused and not level.get_node("HUD/Layout/LevelUp").visible, "HQ defeat takes priority over a pending Level Up modal")
	level.queue_free()
	await tree.process_frame


static func _check_offer_cards(tree: SceneTree, check: Callable) -> void:
	var library := fixture_library(2)
	var data := fixture_player(library)
	var loadout := AbilityLoadout.new(data, library)
	var progress := ExperienceProgress.new(data.experience)
	var choices := LevelUpChoices.new(loadout, progress, 1)
	var panel := (load("res://ui/level_up_panel.tscn") as PackedScene).instantiate() as LevelUpPanel
	tree.root.add_child(panel)
	panel.show()
	var card0 := panel.get_node("Center/Panel/Content/Card0") as Button
	var card1 := panel.get_node("Center/Panel/Content/Card1") as Button
	var card2 := panel.get_node("Center/Panel/Content/Card2") as Button
	var reroll := panel.get_node("Center/Panel/Content/Actions/Reroll") as Button
	var stats := StatBlock.new()
	stats.set_source(&"fixture_damage", [StatModifier.new(&"damage", 2)])
	library[1].description = "Authored ability description"
	progress.add_experience(1)
	choices.roll()
	panel.render(choices, stats)
	var new_card := card0 if choices.offers[0] == library[1] else card1
	check.call(card0.visible and card1.visible and not card2.visible and new_card.icon == library[1].icon and library[1].description in new_card.text and TranslationServer.translate("NEW_ABILITY") in new_card.text, "Two offers show two cards with the authored ability icon, rank and description")
	library[1].enabled = false
	choices.roll()
	panel.render(choices, stats)
	var damage: String = TranslationServer.translate("DAMAGE_CHANGE") % [library[0].levels[0].damage + 2, library[0].levels[1].damage + 2]
	check.call(card0.visible and not card1.visible and not card2.visible and damage in card0.text, "One offer hides the other cards and compares the live modified damage")
	var previous_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru" if previous_locale.begins_with("en") else "en")
	await tree.process_frame
	check.call(TranslationServer.translate("ABILITY_RANK") % [2, library[0].level_cap()] in card0.text, "An open card immediately follows the UI language")
	TranslationServer.set_locale(previous_locale)
	library[0].enabled = false
	choices.roll()
	panel.render(choices, stats)
	var fallback_description: String = TranslationServer.translate("LEVEL_UP_FALLBACK_DESCRIPTION")
	check.call(card0.visible and not card1.visible and not card2.visible and reroll.disabled and fallback_description in card0.text and card0.icon == null, "Empty offers display the damage fallback with its explanation and disable Reroll")
	panel.free()
