class_name CampaignMap
extends Resource
## A map explicitly included in the ordered list shown to players.

@export var title_key: String
@export var scene: PackedScene


static func launch(tree: SceneTree, maps: Array[CampaignMap], index: int, starter: AbilityData = null) -> void:
	var level = (load("res://scenes/core_level.tscn") as PackedScene).instantiate()
	level.campaign = maps
	level.campaign_index = index
	level.map_scene = maps[index].scene
	level.starting_weapon_override = starter
	tree.change_scene_to_node(level)
