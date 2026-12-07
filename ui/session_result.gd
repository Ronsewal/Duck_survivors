extends ColorRect
## Present the frozen session report in the current UI language.


func present(won: bool, map_title: String, report: Dictionary, has_next: bool, progression: Dictionary = {}) -> void:
	%Outcome.text = "SESSION_VICTORY" if won else "HQ_DESTROYED"
	%MapTitle.text = map_title
	var seconds := floori(report.combat_seconds)
	@warning_ignore("integer_division")
	var clock := "%d:%02d" % [seconds / 60, seconds % 60]
	%Waves.text = "%d / %d" % [report.waves_completed, report.waves_total]
	%Time.text = clock
	%Kills.text = str(report.kills)
	%Level.text = str(report.player_level)
	%Income.text = str(report.coins_earned)
	%Deaths.text = str(report.player_deaths)
	_present_campaign(won, has_next, progression)
	var rows := PackedStringArray()
	var total := 0.0
	for source: Dictionary in report.damage_sources:
		total += source.amount
	for source: Dictionary in report.damage_sources:
		var title := tr(source.ability_name) if not String(source.ability_name).is_empty() else tr("RESULT_OTHER")
		if not String(source.building_name).is_empty():
			var building := tr(source.building_name)
			var weapon := title
			var separate_weapon := weapon != building
			if source.building_number > 0:
				building = tr("RESULT_BUILDING_NUMBER") % [building, source.building_number]
			title = tr("RESULT_BUILDING_WEAPON") % [building, weapon] if separate_weapon else building
		rows.append(tr("RESULT_DAMAGE_ROW") % [title, String.num(source.amount, 1).trim_suffix(".0"), roundi(source.amount * 100.0 / total)])
	%Sources.text = "\n".join(rows) if not rows.is_empty() else tr("RESULT_NO_DAMAGE")


func _present_campaign(won: bool, has_next: bool, progression: Dictionary) -> void:
	var in_campaign := not progression.is_empty()
	%Next.visible = not in_campaign and has_next and won
	%Restart.text = "RESULT_CAMPAIGN_REPEAT" if in_campaign else "RESTART_BUTTON"
	%Restart.visible = not in_campaign or not won
	%Menu.text = "RESULT_CAMPAIGN_MAP" if in_campaign else "LEAVE_SESSION_MENU"
	%Shop.visible = progression.get("show_shop", false)
	%RetrySave.visible = progression.get("save_error", false)
	%ProfileError.visible = %RetrySave.visible
	%ReachedWaveLabel.visible = in_campaign and not won
	%ReachedWave.visible = %ReachedWaveLabel.visible
	%CampaignRewards.visible = in_campaign
	if not in_campaign:
		return
	%ReachedWave.text = str(progression.get("reached_wave", 0))
	%SupplyTokens.text = "◆ %s  %d" % [tr("RESULT_SUPPLY_TOKENS"), progression.get("total_tokens", 0)]
	%TokenBreakdown.text = tr("RESULT_TOKEN_BREAKDOWN") % [progression.get("milestone_tokens", 0), progression.get("win_tokens", 0)]
	%CampaignStatus.text = ""
	if progression.has("unlocked_title"):
		%CampaignStatus.text = tr("RESULT_UNLOCKED_MAP") % tr(progression.unlocked_title)
	elif progression.get("campaign_complete", false):
		%CampaignStatus.text = tr("RESULT_CAMPAIGN_COMPLETE")
	%CampaignStatus.visible = not %CampaignStatus.text.is_empty()
