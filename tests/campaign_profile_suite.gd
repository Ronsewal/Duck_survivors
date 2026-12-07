extends RefCounted

const Profile := preload("res://scripts/progression/campaign_profile.gd")


static func run(_tree: SceneTree, check: Callable) -> void:
	var path := "res://.godot/campaign_profile_test_%s.json" % Profile.new_battle_id()
	Profile.load_profile(path)
	check.call(
		Profile.balance() == 0
		and Profile.equipped_weapon_id() == Profile.PISTOL
		and Profile.owned_weapons().size() == 1,
		"New campaign profile starts with the pistol"
	)
	check.call(
		Profile.default_map_id() == "first_line"
		and not Profile.is_map_unlocked("two_approaches")
		and not Profile.is_map_unlocked("unknown"),
		"New campaign opens only First Line"
	)
	check.call(
		Profile.buy_weapon("starter_uzi") != OK and Profile.equip_weapon("starter_uzi") != OK,
		"Locked weapons cannot be bought or equipped"
	)

	var first := Profile.record_wave("first_line", "defeat", 2)
	check.call(
		first.error == OK and first.milestone_tokens == 15 and Profile.balance() == 15,
		"Clearing a milestone pays before the battle ends"
	)
	Profile.load_profile(path)
	check.call(
		Profile.map_progress("first_line").best_wave == 2 and Profile.balance() == 15,
		"Milestone and best wave survive a reload"
	)
	var defeat := Profile.finish_battle("first_line", "defeat", 2, false)
	check.call(
		defeat.error == OK and defeat.total_tokens == 15 and defeat.finished,
		"Defeat reports previously earned milestone tokens"
	)
	var retry := Profile.record_wave("first_line", "first_win", 2)
	check.call(retry.error == OK and retry.total_tokens == 0, "A claimed milestone pays only once per map")
	var win := Profile.finish_battle("first_line", "first_win", 5, true)
	check.call(
		win.error == OK and win.first_win and win.total_tokens == 85
		and win.unlocked_map_id == "two_approaches"
		and Profile.default_map_id() == "two_approaches"
		and Profile.balance() == 100,
		"First win pays 70 plus unclaimed milestones and opens the next map"
	)
	Profile.load_profile(path)
	var duplicate := Profile.finish_battle("first_line", "first_win", 5, true)
	check.call(
		duplicate.error == OK and duplicate.total_tokens == 85
		and Profile.balance() == 100 and Profile.map_progress("first_line").wins == 1,
		"Finalization remains idempotent across reloads"
	)
	check.call(
		Profile.finish_battle("two_approaches", "first_win", 6, true).error != OK,
		"A battle identifier cannot finalize a different map"
	)
	var repeat := Profile.finish_battle("first_line", "repeat", 5, true)
	check.call(
		repeat.error == OK and not repeat.first_win
		and repeat.total_tokens == 10 and repeat.unlocked_map_id.is_empty(),
		"Replay pays its smaller win bonus"
	)
	check.call(
		Profile.tutorial_step() == "open_shop"
		and Profile.open_shop() == OK and Profile.tutorial_step() == "buy",
		"The first win introduces the supply shop"
	)

	var temp_path := ProjectSettings.globalize_path(path + ".tmp")
	check.call(DirAccess.make_dir_absolute(temp_path) == OK, "Test blocks the temporary profile file path")
	check.call(
		Profile.buy_weapon("starter_uzi") != OK and Profile.balance() == 110
		and not Profile.owns_weapon("starter_uzi") and Profile.tutorial_step() == "buy",
		"Failed save leaves the purchase and tutorial unchanged"
	)
	check.call(DirAccess.remove_absolute(temp_path) == OK, "Test releases the temporary profile file path")
	check.call(
		Profile.buy_weapon("starter_uzi") == OK and Profile.tutorial_step() == "equip"
		and Profile.equip_weapon("starter_uzi") == OK and Profile.tutorial_step() == "done",
		"Buying then equipping a weapon completes the tutorial"
	)
	Profile.load_profile(path)
	check.call(
		Profile.balance() == 50 and Profile.equipped_weapon_id() == "starter_uzi"
		and Profile.buy_weapon("starter_uzi") == ERR_ALREADY_EXISTS,
		"Purchase and loadout survive reload"
	)

	var cleared_waves := [6, 6, 8, 10]
	for map_index: int in range(1, Profile.MAP_IDS.size()):
		var map_id: String = Profile.MAP_IDS[map_index]
		var result := Profile.finish_battle(map_id, map_id, cleared_waves[map_index - 1], true)
		check.call(
			result.error == OK and result.total_tokens == 100
			and result.campaign_complete == (map_index == 4),
			"First clear of %s pays 100 tokens" % map_id
		)
	check.call(
		Profile.balance() == 450 and Profile.default_map_id() == "last_bastion",
		"The first campaign contributes 500 tokens before purchase and replay"
	)
	check.call(Profile.buy_weapon("starter_shotgun") == OK, "The player can buy a second weapon")
	Profile.load_profile(path)
	check.call(
		Profile.balance() == 365 and Profile.owns_weapon("starter_shotgun")
		and Profile.owns_weapon("starter_uzi") and Profile.equipped_weapon_id() == "starter_uzi",
		"Atomic replacement preserves both purchases, balance and loadout after reload"
	)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var skipped_path := path + ".skipped"
	Profile.load_profile(skipped_path)
	Profile.finish_battle("first_line", "skip_test", 5, true)
	check.call(
		Profile.skip_tutorial() == OK and Profile.open_shop() == OK and Profile.tutorial_step() == "skipped",
		"The optional tutorial remains skipped when opening the shop"
	)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(skipped_path))
	Profile.load_profile()
