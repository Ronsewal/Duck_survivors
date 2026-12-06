class_name ResearchSystem
extends Node
## Unlock conditions are checked live, without changing authored Resources.

signal changed

var slots: Array[BuildingSlot] = []


func configure(buildings: Array[BuildingSlot]) -> void:
	for slot: BuildingSlot in slots:
		if is_instance_valid(slot) and slot.changed.is_connected(_slot_changed):
			slot.changed.disconnect(_slot_changed)
	slots = buildings.duplicate()
	for slot: BuildingSlot in slots:
		slot.changed.connect(_slot_changed)
	changed.emit()


func _slot_changed(_slot: BuildingSlot) -> void:
	changed.emit()


func allows(ability: AbilityData) -> bool:
	for requirement: ResearchRequirement in ability.research_requirements:
		if requirement == null or not requirement.validate().is_empty() or not _satisfied(requirement):
			return false
	return true


func _satisfied(requirement: ResearchRequirement) -> bool:
	for slot: BuildingSlot in slots:
		if not is_instance_valid(slot) or not slot.is_built() or slot.health == null or not slot.health.is_alive():
			continue
		if slot.building.id != requirement.building_id or slot.effective_building == null:
			continue
		if BuildingData.Module.RESEARCH not in slot.effective_building.modules:
			continue
		if requirement.upgrade_id.is_empty() or slot.health.state.purchased_upgrades.count(requirement.upgrade_id) >= requirement.minimum_upgrade_level:
			return true
	return false
