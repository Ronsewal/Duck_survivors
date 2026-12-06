@tool
extends VBoxContainer

const UI = preload("res://addons/designer_toolkit/designer_controls.gd")
const Chart = preload("res://addons/designer_toolkit/designer_chart.gd")
const GeometryPreview = preload("res://addons/designer_toolkit/player_geometry_preview.gd")
const DEFAULT_PLAYER := preload("res://data/player/default_player.tres")

var plugin: EditorPlugin
var map: LevelMap
var player: PlayerData
var _picker: EditorResourcePicker
var _xp_picker: EditorResourcePicker
var _geometry := GeometryPreview.new()
var _chart := Chart.new()
var _table := TextEdit.new()
var _levels: SpinBox
var _first: SpinBox
var _growth: SpinBox
var _status: Label
var _source: Label
var _details: Label
var _refresh_pending := false
var _rendered_xp: ExperienceData
var _rendered_thresholds: Array[int] = []


func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_source = UI.label(self)
	_picker = UI.picker(self, "PlayerData")
	_picker.resource_changed.connect(_set_player)
	var actions := HFlowContainer.new()
	add_child(actions)
	UI.button(actions, "Player Settings", func() -> void: _inspect(player))
	UI.button(actions, "Assign to Level", _assign)
	UI.button(actions, "Level Overrides", func() -> void:
		if is_instance_valid(map):
			_inspect(map.data))
	UI.button(actions, "Save Player and XP", _save)
	var animation := OptionButton.new()
	for state: String in ["idle", "walk", "ghost"]:
		animation.add_item(state)
	animation.item_selected.connect(func(index: int) -> void:
		_geometry.animation = StringName(animation.get_item_text(index))
		_geometry.queue_redraw())
	add_child(animation)
	add_child(_geometry)
	UI.label(self, "Gold: collision · Green: hitbox · Blue: pickup · White: muzzle")
	_details = UI.label(self)
	_xp_picker = UI.picker(self, "ExperienceData")
	_xp_picker.resource_changed.connect(_select_xp)
	var xp_actions := HFlowContainer.new()
	add_child(xp_actions)
	UI.button(xp_actions, "XP Settings", func() -> void:
		if player != null:
			_inspect(player.experience))
	_levels = UI.number(xp_actions, "Rows", 1, 250, 1, 10)
	_first = UI.number(xp_actions, "First XP", 1, 1000000, 1, 5)
	_growth = UI.number(xp_actions, "Growth %", 0, 100, 0.1, 20)
	UI.button(xp_actions, "Generate Draft", _generate)
	_table.placeholder_text = "One XP threshold per line"
	_table.custom_minimum_size.y = 105
	add_child(_table)
	var commands := HFlowContainer.new()
	add_child(commands)
	UI.button(commands, "Apply XP Table", _apply)
	UI.button(commands, "Play Player", _play)
	add_child(_chart)
	_status = UI.label(self)
	plugin.scene_changed.connect(_scene_changed)
	plugin.get_undo_redo().version_changed.connect(schedule_refresh)
	plugin.get_undo_redo().history_changed.connect(schedule_refresh)
	EditorInterface.get_inspector().property_edited.connect(func(_property: String) -> void: schedule_refresh())
	visibility_changed.connect(schedule_refresh)
	_scene_changed(EditorInterface.get_edited_scene_root())


func _scene_changed(root: Node) -> void:
	map = UI.current_map(root)
	_set_player(map.data.player if map != null and map.data != null else DEFAULT_PLAYER)


func _set_player(value: Resource) -> void:
	player = value as PlayerData
	_picker.edited_resource = player
	schedule_refresh()


func _select_xp(value: Resource) -> void:
	if player != null:
		UI.edit(plugin, player, "Assign XP Table", {&"experience": value})


func schedule_refresh() -> void:
	if _refresh_pending or not is_inside_tree() or not is_visible_in_tree():
		return
	_refresh_pending = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_pending = false
	_source.text = "Map: %s" % map.name if is_instance_valid(map) else "Shared player resource"
	_geometry.display(player)
	var xp := player.experience if player != null else null
	_xp_picker.edited_resource = xp
	var series: Array[Vector3] = []
	if xp != null:
		var lines := PackedStringArray()
		for threshold: int in xp.thresholds:
			lines.append(str(threshold))
			series.append(Vector3.ONE * threshold)
		if _rendered_xp != xp or _rendered_thresholds != xp.thresholds:
			_table.text = "\n".join(lines)
			_rendered_xp = xp
			_rendered_thresholds = xp.thresholds.duplicate()
	elif _rendered_xp != null:
		_table.text = ""
		_rendered_xp = null
	_chart.show_values("XP to advance by current level", "XP", series)
	_details.text = "Choose a PlayerData resource."
	if player != null:
		var ability := player.starting_ability
		if is_instance_valid(map) and map.data != null and map.data.starting_ability != null:
			ability = map.data.starting_ability
		var ability_name := String(ability.id) if ability != null else "missing"
		_details.text = "HP %.0f · Speed %.0f · Ghost %.1f s · Starting ability %s" % [player.max_health, player.movement_speed, player.ghost_duration, ability_name]


func _generate() -> void:
	var lines := PackedStringArray()
	var step := 1.0 + _growth.value / 100.0
	var amount := _first.value
	for index: int in int(_levels.value):
		lines.append(str(roundi(amount)))
		amount = minf(1000000000.0, amount * step)
	_table.text = "\n".join(lines)
	_status.text = "Review and edit the generated draft, then apply the table."


func _apply() -> void:
	if player == null or player.experience == null:
		_status.text = "Assign an ExperienceData resource first."
		return
	var values: Array[int] = []
	for line: String in _table.text.split("\n", false):
		var number := line.strip_edges()
		if not number.is_valid_int() or number.to_int() <= 0:
			_status.text = "Each threshold must be a positive integer: %s" % line
			return
		values.append(number.to_int())
	if values.is_empty():
		_status.text = "Enter at least one XP threshold."
		return
	UI.edit(plugin, player.experience, "Edit XP Thresholds", {&"thresholds": values})
	_status.text = "XP thresholds applied. The final threshold repeats for later levels."


func _inspect(resource: Resource) -> void:
	if resource != null:
		EditorInterface.edit_resource(resource)


func _assign() -> void:
	if is_instance_valid(map) and map.data != null and player != null:
		UI.edit(plugin, map.data, "Assign Level Player", {&"player": player})


func _save() -> void:
	if player == null:
		return
	for resource: Resource in [player, player.experience]:
		if resource == null:
			continue
		var path := resource.resource_path.get_slice("::", 0)
		if path.is_empty() or path.ends_with(".tscn"):
			_inspect(resource)
			_status.text = "Save this resource through the Inspector, or save its containing scene."
			return
		var top := load(path) as Resource
		if top == null:
			_status.text = "Could not open %s" % path
			return
		var result := ResourceSaver.save(top, path)
		if result != OK:
			_status.text = error_string(result)
			return
	_status.text = "Saved player and XP table."


func _play() -> void:
	if player == null:
		return
	var error := UI.play(map, {"player": player})
	_status.text = "Running player test" if error.is_empty() else error
