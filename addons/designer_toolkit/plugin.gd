@tool
extends EditorPlugin

const PANELS := {
	"Resource Library": "library_panel.gd",
	"Level Editor": "level_panel.gd",
	"Enemy Editor": "enemy_editor.gd",
	"Ability Editor": "ability_editor.gd",
	"Wave Editor": "wave_panel.gd",
	"Building Editor": "building_editor.gd",
	"Perk Editor": "perk_editor.gd",
	"Player Editor": "player_panel.gd",
	"Economy Editor": "economy_panel.gd",
	"Balance CSV": "csv_panel.gd"
}
var dock: EditorDock
var level: Control
var pages := TabContainer.new()
var selector := OptionButton.new()


func _enter_tree() -> void:
	dock = EditorDock.new()
	dock.name = "DesignerToolkit"
	dock.title = "Designer Toolkit"
	dock.default_slot = EditorDock.DOCK_SLOT_LEFT_BR
	var column := VBoxContainer.new()
	column.name = "ToolkitPages"
	dock.add_child(column)
	column.add_child(selector)
	pages.tabs_visible = false
	pages.use_hidden_tabs_for_min_size = false
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(pages)
	selector.item_selected.connect(_open)
	for title: String in PANELS:
		selector.add_item(title)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		pages.add_child(scroll)
	_open(0)
	set_input_event_forwarding_always_enabled()
	set_force_draw_over_forwarding_enabled()
	add_dock(dock)


func _exit_tree() -> void:
	level = null
	remove_dock(dock)
	dock.queue_free()


func _open(index: int) -> void:
	pages.current_tab = index
	var scroll := pages.get_child(index)
	if scroll.get_child_count() > 0:
		return
	var title := selector.get_item_text(index)
	var script := load("res://addons/designer_toolkit/" + String(PANELS[title])) as GDScript
	if script == null or not script.can_instantiate():
		return
	var content: Control = script.new()
	if "plugin" in content:
		content.set("plugin", self)
	if title == "Level Editor":
		level = content
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)


func _handles(object: Object) -> bool:
	return object is Node2D and EditorInterface.get_edited_scene_root() is LevelMap


func _forward_canvas_gui_input(event: InputEvent) -> bool:
	return is_instance_valid(level) and level.input(event)


func _forward_canvas_force_draw_over_viewport(overlay: Control) -> void:
	if is_instance_valid(level):
		level.draw_map_preview(overlay)
