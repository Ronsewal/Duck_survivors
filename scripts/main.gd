extends Control
## Campaign selection, supply shop and the pre-battle loadout.

const HudSafeArea = preload("res://ui/hud_safe_area.gd")
const Profile = preload("res://scripts/progression/campaign_profile.gd")

@export var campaign: Array[CampaignMap] = []
var return_map_id := ""
var open_supply_shop := false
var selected := 0
var view := "map"
var shop_back := "map"

@onready var arsenal = %Arsenal
@onready var spotlight = $Spotlight


func _ready() -> void:
	LocaleSettings.initialize(get_tree())
	var initial := return_map_id if not return_map_id.is_empty() else Profile.default_map_id()
	for index in campaign.size():
		if campaign[index].id == initial:
			selected = index
	%Previous.pressed.connect(_move.bind(-1))
	%Following.pressed.connect(_move.bind(1))
	%Prepare.pressed.connect(_prepare)
	%MenuButton.pressed.connect(_show.bind("menu"))
	%RouteShop.pressed.connect(_open_shop)
	$Margin/Content/Shop.pressed.connect(_open_shop)
	$Margin/Content/Play.pressed.connect(_show.bind("map"))
	$Margin/Content/SettingsButton.pressed.connect(_show.bind("settings"))
	$Margin/Content/Quit.pressed.connect(get_tree().quit)
	$Margin/Content/Quit.visible = not OS.has_feature("mobile")
	$Settings.close_requested.connect(_show.bind("menu"))
	arsenal.start_requested.connect(_start)
	arsenal.back_requested.connect(_back)
	arsenal.buy_requested.connect(_buy)
	arsenal.equip_requested.connect(_equip)
	arsenal.scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: spotlight.queue_redraw())
	spotlight.skipped.connect(_skip_tutorial)
	get_window().go_back_requested.connect(_back)
	get_window().size_changed.connect(_apply_safe_area)
	if OS.is_debug_build():
		var sandbox := Button.new()
		sandbox.text = "Sandbox"
		sandbox.custom_minimum_size.y = 104
		sandbox.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/sandbox/sandbox.tscn"))
		$Margin/Content.add_child(sandbox)
		$Margin/Content.move_child(sandbox, $Margin/Content/Quit.get_index())
	_show("map")
	if open_supply_shop and Profile.tutorial_step() != "open_shop":
		_open_shop()


func _show(next_view: String) -> void:
	spotlight.clear()
	view = next_view
	$Margin.visible = view != "settings"
	$Settings.visible = view == "settings"
	%Maps.visible = view == "map"
	$Margin/Content.visible = view == "menu"
	arsenal.visible = view in ["shop", "prepare"]
	match view:
		"map":
			_refresh_map()
			if not %Prepare.disabled:
				%Prepare.grab_focus()
		"menu":
			$Margin/Content/Play.grab_focus()
		"shop", "prepare":
			_refresh_arsenal()
			arsenal.scroll.scroll_vertical = 0
			if view == "prepare":
				arsenal.start.grab_focus()
			else:
				arsenal.back.grab_focus()
	_apply_safe_area()


func _refresh_map() -> void:
	%Balance.text = tr("SUPPLY_BALANCE") % Profile.balance()
	if campaign.is_empty():
		%Previous.disabled = true
		%Following.disabled = true
		%Prepare.disabled = true
		%Preview.hide()
		return
	var map := campaign[selected]
	var progress := Profile.map_progress(map.id)
	var unlocked := Profile.is_map_unlocked(map.id)
	var won := int(progress.wins) > 0
	%Number.text = tr("CAMPAIGN_NUMBER") % [selected + 1, campaign.size()]
	%MapTitle.text = map.title_key
	%Preview.map_index = selected
	var status_key := "CAMPAIGN_CLEARED" if won else ("CAMPAIGN_AVAILABLE" if unlocked else "CAMPAIGN_LOCKED")
	%Status.text = tr("CAMPAIGN_WAVE_COUNT") % [tr(status_key), map.wave_count]
	%Previous.disabled = selected == 0
	%Following.disabled = selected == campaign.size() - 1
	%Prepare.disabled = not unlocked
	%Prepare.text = "CAMPAIGN_PREPARE" if unlocked else "CAMPAIGN_LOCKED"
	if not unlocked:
		%MapDetail.text = tr("SUPPLY_REQUIRES") % tr(campaign[selected - 1].title_key)
		return
	var detail := tr("CAMPAIGN_WIN_REWARD") % (map.repeat_win_tokens if won else map.first_win_tokens)
	for milestone in map.milestone_waves:
		if milestone not in progress.paid_milestones:
			detail = tr("CAMPAIGN_MILESTONE") % [map.milestone_tokens, milestone]
			break
	if int(progress.best_wave) > 0:
		detail += "\n" + tr("CAMPAIGN_BEST") % [progress.best_wave, map.wave_count]
	%MapDetail.text = detail


func _refresh_arsenal() -> void:
	var title := "" if campaign.is_empty() else campaign[selected].title_key
	arsenal.present(view == "prepare", title, campaign)


func _move(direction: int) -> void:
	selected = clampi(selected + direction, 0, campaign.size() - 1)
	_refresh_map()
	if %Previous.disabled:
		%Following.grab_focus()
	elif %Following.disabled:
		%Previous.grab_focus()


func _prepare() -> void:
	if not campaign.is_empty() and Profile.is_map_unlocked(campaign[selected].id):
		_show("prepare")


func _open_shop() -> void:
	if not _saved(Profile.open_shop()):
		return
	shop_back = view
	_show("shop")


func _buy(id: String) -> void:
	if _saved(Profile.buy_weapon(id)):
		_update_cards()


func _equip(id: String) -> void:
	if _saved(Profile.equip_weapon(id)):
		_update_cards()
		if view == "prepare":
			arsenal.start.grab_focus()


func _update_cards() -> void:
	var scroll_position: int = arsenal.scroll.scroll_vertical
	spotlight.clear()
	_refresh_arsenal()
	arsenal.scroll.scroll_vertical = scroll_position
	_apply_safe_area()
	if not spotlight.visible:
		arsenal.back.grab_focus()


func _start() -> void:
	CampaignMap.launch(get_tree(), campaign, selected, Profile.weapon_resource(Profile.equipped_weapon_id()))


func _skip_tutorial() -> void:
	if _saved(Profile.skip_tutorial()):
		spotlight.clear()
		if view == "map":
			%RouteShop.grab_focus()
		else:
			arsenal.back.grab_focus()


func _saved(error: Error) -> bool:
	if error != OK:
		$SaveError.popup_centered()
	return error == OK


func _sync_guide(safe: Rect2) -> void:
	var buttons: Array[Button] = []
	var step := Profile.tutorial_step()
	if view == "map" and step in ["open_shop", "buy", "equip"]:
		buttons.append(%RouteShop)
	elif view == "shop":
		if step == "buy":
			buttons.assign(arsenal.buy_targets)
		elif step == "equip":
			buttons.assign(arsenal.equip_targets)
	spotlight.present(buttons, $Margin, safe)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_map()
		if arsenal.visible:
			_update_cards()


func _apply_safe_area() -> void:
	var safe := HudSafeArea.get_safe_rect(get_window())
	var viewport_rect := get_window().get_visible_rect()
	for panel: Control in [$Margin, $Settings]:
		panel.offset_left = safe.position.x - viewport_rect.position.x
		panel.offset_top = safe.position.y - viewport_rect.position.y
		panel.offset_right = safe.end.x - viewport_rect.end.x
		panel.offset_bottom = safe.end.y - viewport_rect.end.y
	if OS.has_feature("mobile"):
		var minimum := HudSafeArea.get_minimum_touch_size(get_window())
		for button: BaseButton in find_children("*", "BaseButton", true, false):
			if not button.has_meta(&"menu_base_minimum"):
				button.set_meta(&"menu_base_minimum", button.custom_minimum_size)
			var base: Vector2 = button.get_meta(&"menu_base_minimum")
			button.custom_minimum_size = base.max(minimum)
	_sync_guide(safe)


func _back() -> void:
	if spotlight.visible:
		_skip_tutorial()
		return
	match view:
		"settings": _show("menu")
		"shop": _show(shop_back)
		"prepare", "menu": _show("map")
		"map": get_tree().quit()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if view == "map" and not spotlight.visible:
			_show("menu")
		else:
			_back()
		get_viewport().set_input_as_handled()
