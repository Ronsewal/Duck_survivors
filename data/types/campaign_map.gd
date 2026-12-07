class_name CampaignMap
extends Resource
## A map explicitly included in the ordered list shown to players.

@export var id: String
@export var title_key: String
@export var scene: PackedScene
@export var wave_count: int
@export var milestone_waves: PackedInt32Array
@export var milestone_tokens: int = 15
@export var first_win_tokens: int = 70
@export var repeat_win_tokens: int


static func launch(tree: SceneTree, maps: Array[CampaignMap], index: int, starter: AbilityData = null) -> void:
	if index < 0 or index >= maps.size() or maps[index] == null or maps[index].scene == null:
		return
	var entry := maps[index]
	if not entry.id.is_empty():
		var profile = load("res://scripts/progression/campaign_profile.gd")
		if not profile.is_map_unlocked(entry.id):
			return
		var starter_id: String = String(starter.id) if starter != null else profile.equipped_weapon_id()
		if not profile.owns_weapon(starter_id):
			return
		starter = profile.weapon_resource(starter_id)
		if starter == null:
			return
	var level = (load("res://scenes/core_level.tscn") as PackedScene).instantiate()
	level.campaign = maps
	level.campaign_index = index
	level.campaign_progression_enabled = not entry.id.is_empty()
	level.map_scene = entry.scene
	level.starting_weapon_override = starter
	tree.change_scene_to_node(level)
