@tool
extends VBoxContainer

const Library = preload("res://addons/designer_toolkit/resource_library.gd")
const Balance = preload("res://addons/designer_toolkit/balance_csv.gd")
const Exchange = preload("res://scripts/runtime/designer_patch.gd")

var balance := Balance.new()
var dialog := EditorFileDialog.new()
var apply_changes := Button.new()
var summary := Label.new()
var diff := ItemList.new()
var plan := {}


func _ready() -> void:
	var actions := HFlowContainer.new()
	add_child(actions)
	for title: String in ["Export CSV", "Preview CSV", "Preview Sandbox Patch"]:
		var button := Button.new()
		button.text = title
		actions.add_child(button)
		button.pressed.connect(_choose.bind(title))
	dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	dialog.add_filter("*.csv", "Balance CSV")
	dialog.file_selected.connect(_selected)
	add_child(dialog)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(summary)
	diff.custom_minimum_size.y = 220
	diff.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(diff)
	apply_changes.text = "Confirm import"
	apply_changes.disabled = true
	apply_changes.pressed.connect(_apply)
	add_child(apply_changes)


func _choose(action: String) -> void:
	apply_changes.disabled = true
	if action == "Preview Sandbox Patch":
		_preview(Exchange.PATH)
		return
	dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE if action == "Export CSV" else EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.current_file = "balance.csv"
	dialog.popup_file_dialog()


func _index() -> void:
	var library := Library.new()
	library.refresh()
	balance.index(library)


func _selected(path: String) -> void:
	if dialog.file_mode == EditorFileDialog.FILE_MODE_OPEN_FILE:
		_preview(path)
	else:
		_index()
		var err := balance.export_to(path)
		summary.text = "Exported %s" % path if err == OK else "%s\n%s" % [error_string(err), "\n".join(balance.index_errors)]


func _preview(path: String) -> void:
	_index()
	plan = balance.preview(path)
	diff.clear()
	for message: String in plan.errors:
		diff.add_item(message)
	for change: Dictionary in plan.changes:
		var line := "%s · %s · %s → %s" % [change.id, change.key, balance._text(change.before), balance._text(change.after)]
		var row := diff.add_item(line)
		diff.set_item_tooltip(row, "%s\n%s" % [change.field.owner, line])
	summary.text = "%d changes, %d errors" % [plan.changes.size(), plan.errors.size()]
	apply_changes.disabled = not plan.errors.is_empty() or plan.changes.is_empty()


func _apply() -> void:
	apply_changes.disabled = true
	var err := balance.apply(plan)
	if err == OK:
		summary.text = "Saved %d changes. Backup: %s" % [plan.changes.size(), balance.backup_dir]
		EditorInterface.get_resource_filesystem().scan()
	else:
		summary.text = "%s. Preview the current files again. %s" % [error_string(err), balance.backup_dir]
