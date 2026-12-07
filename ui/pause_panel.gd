extends ColorRect

signal resume_requested
signal exit_confirmed

@onready var content: VBoxContainer = $Center/Panel/Content


func _ready() -> void:
	content.get_node("Resume").pressed.connect(resume_requested.emit)
	content.get_node("SettingsButton").pressed.connect(_show_page.bind($Settings))
	content.get_node("Menu").pressed.connect(confirm_exit)
	$Settings.close_requested.connect(_close_page)
	$Confirm/Panel/Content/Cancel.pressed.connect(_close_page)
	$Confirm/Panel/Content/Leave.pressed.connect(exit_confirmed.emit)
	visibility_changed.connect(_reset_pages)


func confirm_exit() -> void:
	_show_page($Confirm)
	$Confirm/Panel/Content/Cancel.grab_focus()


func back() -> void:
	if $Center.visible:
		resume_requested.emit()
	else:
		_close_page()


func _show_page(page: Control) -> void:
	$Center.hide()
	page.show()


func _close_page() -> void:
	var return_button := content.get_node("SettingsButton" if $Settings.visible else "Menu") as Button
	_reset_pages()
	return_button.grab_focus()


func _reset_pages() -> void:
	$Settings.hide()
	$Confirm.hide()
	$Center.show()
