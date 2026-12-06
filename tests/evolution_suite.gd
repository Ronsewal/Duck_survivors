extends RefCounted
## B06 research gates and in-place ability evolution.


static func ability(id: StringName) -> AbilityData:
	var result := (load("res://data/abilities/pistol.tres") as AbilityData).duplicate(true) as AbilityData
	result.id = id
	return result


static func player(library: Array[AbilityData]) -> PlayerData:
	var result := (load("res://data/player/default_player.tres") as PlayerData).duplicate(true) as PlayerData
	result.starting_ability = library[0]
	result.additional_ability_slots = 4
	result.experience = result.experience.duplicate(true) as ExperienceData
	result.experience.thresholds = [1]
	return result


static func offered(loadout: AbilityLoadout, candidate: AbilityData) -> bool:
	return candidate in loadout.available(100)


static func maximize(loadout: AbilityLoadout, source: AbilityData) -> void:
	while loadout.levels.get(source.id, 0) < source.level_cap():
		if not loadout.grant(source.id):
			break


static func run(tree: SceneTree, check: Callable) -> void:
	validation_checks(check)
	var graph := UpgradeTree.new()
	graph.id = &"evolution_research_tree"
	var upgrade := UpgradeNodeData.new()
	upgrade.id = &"evolution_research"
	upgrade.max_purchases = 2
	graph.nodes = [upgrade]
	var building := BuildingData.new()
	building.id = &"evolution_lab"
	building.modules = [BuildingData.Module.RESEARCH]
	building.upgrades = graph
	var lab := BuildingSlot.new()
	lab.slot_id = &"evolution_lab_slot"
	lab.building = building
	lab.initial_state = BuildingSlot.InitialState.BUILT
	tree.root.add_child(lab)
	var research := ResearchSystem.new()
	tree.root.add_child(research)
	research.configure([lab])
	var changes: Array[bool] = []
	research.changed.connect(func() -> void: changes.append(true))
	var requirement := ResearchRequirement.new()
	requirement.building_id = building.id
	requirement.upgrade_id = upgrade.id
	requirement.minimum_upgrade_level = 2
	var source := ability(&"evolution_source")
	var evolved := ability(&"evolution_result")
	evolved.evolution_from = source
	evolved.research_requirements = [requirement]
	var ordinary := ability(&"research_ordinary")
	ordinary.research_requirements = [requirement]
	var library: Array[AbilityData] = [source, evolved, ordinary]
	var loadout := AbilityLoadout.new(player(library), library)
	loadout.research = research
	check.call(not offered(loadout, evolved) and not loadout.grant(evolved.id), "Evolution cannot be offered or granted before its source reaches maximum level")
	maximize(loadout, source)
	check.call(not offered(loadout, evolved) and not offered(loadout, ordinary), "Maximum source alone does not bypass research requirements")
	var exhausted_library: Array[AbilityData] = [source, evolved]
	var exhausted := AbilityLoadout.new(player(exhausted_library), exhausted_library)
	exhausted.research = research
	maximize(exhausted, source)
	var fallback_progress := ExperienceProgress.new(exhausted.data.experience)
	fallback_progress.add_experience(1)
	var fallback_choices := LevelUpChoices.new(exhausted, fallback_progress, 42)
	fallback_choices.roll()
	check.call(fallback_choices.fallback_available and fallback_choices.offers.is_empty(), "A research-blocked evolution does not prevent exhausted-pool fallback")
	lab._purchase_upgrade(upgrade.id, 0)
	check.call(not research.allows(evolved), "Research minimum upgrade level counts repeated purchases")
	lab._purchase_upgrade(upgrade.id, 0)
	check.call(research.allows(evolved) and offered(loadout, evolved) and not changes.is_empty(), "A live research building with sufficient upgrade rank unlocks evolution and emits changes")
	fallback_choices.roll()
	check.call(not fallback_choices.fallback_available and fallback_choices.offers == [evolved] and not fallback_choices.choose_fallback(), "An unlocked evolution replaces fallback with a real offer without consuming its pending reward")
	lab.health.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
	check.call(lab.health.state.health < lab.health.state.max_health and research.allows(evolved), "Partial building damage leaves Research active")
	lab._reset_upgrade([upgrade.id], 0)
	check.call(not research.allows(evolved) and not offered(loadout, evolved), "Resetting the required upgrade immediately blocks an unacquired evolution")
	lab._purchase_upgrade(upgrade.id, 0)
	lab._purchase_upgrade(upgrade.id, 0)
	check.call(loadout.grant(ordinary.id), "Research also gates learning an ordinary ability")
	for index: int in 3:
		var filler := ability(StringName("evolution_filler_%d" % index))
		loadout.library.append(filler)
		loadout.grant(filler.id)
	var before: Array = loadout.levels.keys()
	check.call(before.size() == 5 and offered(loadout, evolved) and loadout.grant(evolved.id), "Evolution replaces its maximum source even with every ability slot occupied")
	var expected: Array = before.duplicate()
	expected[0] = evolved.id
	check.call(loadout.levels.keys() == expected and loadout.levels[evolved.id] == 1 and not loadout.levels.has(source.id) and loadout.starting_id == evolved.id, "Starting evolution preserves slot order, starts at rank one and updates the reserved starting identity")
	lab._sell()
	check.call(not research.allows(evolved) and loadout.levels.has(evolved.id) and offered(loadout, evolved), "Selling research retains the acquired evolution and allows its later ranks")
	check.call(offered(loadout, ordinary) and loadout.grant(ordinary.id) and loadout.levels[ordinary.id] == 2, "An ordinary research-gated ability continues upgrading after research loss")
	# Additional-slot evolution must preserve both neighbors and the starting slot.
	lab._construct(0)
	lab._purchase_upgrade(upgrade.id, 0)
	lab._purchase_upgrade(upgrade.id, 0)
	var starter := ability(&"evolution_other_start")
	var tail := ability(&"evolution_tail")
	library = [starter, source, evolved, tail]
	loadout = AbilityLoadout.new(player(library), library)
	loadout.research = research
	loadout.grant(source.id)
	loadout.grant(tail.id)
	maximize(loadout, source)
	var progress := ExperienceProgress.new(loadout.data.experience)
	progress.add_experience(1)
	var choices := LevelUpChoices.new(loadout, progress, 42)
	loadout.data.levelup_choices = 10
	choices.roll()
	check.call(evolved in choices.offers, "An eligible additional-slot evolution appears in level-up offers")
	lab.health.receive(DamageEvent.new(100000, HealthComponent.Team.ENEMY))
	check.call(not choices.choose(evolved.id) and progress.pending_levelups == 1 and loadout.levels.has(source.id), "A stale evolution choice rejects destroyed research without spending XP or removing its source")
	lab.restore()
	check.call(loadout.grant(evolved.id) and loadout.levels.keys() == [starter.id, evolved.id, tail.id] and loadout.starting_id == starter.id, "Additional evolution replaces exactly its old slot and preserves starting identity")
	check.call(loadout.levels.size() < 5 and not offered(loadout, source) and not loadout.grant(source.id), "A retired evolution source cannot be learned again even when slots are available")
	# A research module in another building cannot satisfy this lab's requirement.
	var peer := BuildingSlot.new()
	peer.slot_id = &"evolution_other_lab_slot"
	peer.building = building.duplicate(true) as BuildingData
	peer.building.id = &"evolution_other_lab"
	peer.initial_state = BuildingSlot.InitialState.BUILT
	peer.initial_upgrades = [upgrade.id, upgrade.id]
	tree.root.add_child(peer)
	research.configure([lab, peer])
	lab.effective_building.modules.clear()
	lab.changed.emit(lab)
	check.call(not research.allows(evolved), "Required building and research module must belong to the same built slot")
	lab.effective_building.modules.append(BuildingData.Module.RESEARCH)
	lab._reset_upgrade([upgrade.id], 0)
	check.call(not research.allows(evolved), "Required building identity in one slot and upgrade rank in another cannot combine into research")
	research.queue_free()
	lab.queue_free()
	peer.queue_free()
	await tree.process_frame


static func validation_checks(check: Callable) -> void:
	var requirement := ResearchRequirement.new()
	check.call(not requirement.validate().is_empty(), "Research authoring rejects an empty required building identity")
	requirement.building_id = &"fixture_lab"
	requirement.minimum_upgrade_level = 0
	check.call(not requirement.validate().is_empty(), "Research authoring rejects a nonpositive upgrade rank")
	requirement.minimum_upgrade_level = 1
	check.call(requirement.validate().is_empty(), "A building-only research requirement is valid without an upgrade ID")
	var first := ability(&"cycle_first")
	var second := ability(&"cycle_second")
	second.evolution_from = first
	check.call(not second.validate().is_empty(), "Evolution authoring requires an explicit research condition")
	second.research_requirements = [requirement]
	check.call(second.validate().is_empty(), "Acyclic evolution with a valid research condition validates")
	first.research_requirements = [requirement]
	first.evolution_from = second
	var cyclic_rejected: bool = not first.validate().is_empty() and not second.validate().is_empty()
	# Release both strong references before assertions or fixture teardown.
	first.evolution_from = null
	second.evolution_from = null
	check.call(cyclic_rejected, "Evolution authoring rejects indirect cycles without leaking fixture resources")
	first.evolution_from = first
	var self_rejected: bool = not first.validate().is_empty()
	first.evolution_from = null
	check.call(self_rejected, "Evolution authoring rejects a direct self-cycle")
	first.research_requirements = [null]
	check.call(not first.validate().is_empty(), "Ability authoring rejects a missing research condition resource")
