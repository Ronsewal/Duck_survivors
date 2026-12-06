@tool
extends EditorPlugin

const LibraryPanel = preload("res://addons/designer_toolkit/library_panel.gd")
var dock: EditorDock


func _enter_tree() -> void:
	dock = EditorDock.new()
	dock.name = "DesignerToolkit"
	dock.title = "Designer Toolkit"
	dock.default_slot = EditorDock.DOCK_SLOT_LEFT_BR
	dock.add_child(LibraryPanel.new())
	add_dock(dock)


func _exit_tree() -> void:
	remove_dock(dock)
	dock.free()
