class_name AbilityDescriptions
extends RefCounted


static func preview(ability: AbilityData, current_level: int, stats: StatBlock) -> String:
	var next: AbilityLevelData = ability.levels[mini(current_level, ability.levels.size() - 1)]
	var previous: AbilityLevelData = ability.levels[maxi(0, current_level - 1)]
	var title: String = TranslationServer.translate(ability.display_name)
	var rank: String = TranslationServer.translate("NEW_ABILITY") if current_level == 0 else TranslationServer.translate("ABILITY_RANK") % [current_level + 1, ability.level_cap()]
	if current_level == 0 and ability.evolution_from != null:
		rank = TranslationServer.translate("EVOLUTION_REPLACEMENT")
	var damage: float = stats.resolve(&"damage", next.damage)
	var old_damage: float = stats.resolve(&"damage", previous.damage)
	var damage_text: String = TranslationServer.translate("DAMAGE_VALUE") % damage
	if current_level > 0:
		damage_text = TranslationServer.translate("DAMAGE_CHANGE") % [old_damage, damage]
	var orbit: bool = ability.delivery == AbilityData.Delivery.ORBIT
	var interval: float = stats.resolve(&"hit_interval", next.hit_interval) if orbit else stats.resolve(&"cooldown", next.cooldown)
	var detail: String = TranslationServer.translate("COUNT_VALUE") % int(stats.resolve(&"amount", next.amount))
	if current_level > 0:
		detail = TranslationServer.translate("COUNT_CHANGE") % [int(stats.resolve(&"amount", previous.amount)), int(stats.resolve(&"amount", next.amount))]
	if orbit:
		if current_level > 0:
			detail += " · " + TranslationServer.translate("RADIUS_CHANGE") % [stats.resolve(&"area", previous.orbit_radius), stats.resolve(&"area", next.orbit_radius)]
		else:
			detail += " · " + TranslationServer.translate("RADIUS_VALUE") % stats.resolve(&"area", next.orbit_radius)
	else:
		if current_level > 0:
			detail += " · " + TranslationServer.translate("PIERCE_CHANGE") % [int(stats.resolve(&"pierce", previous.pierce)), int(stats.resolve(&"pierce", next.pierce))]
		else:
			detail += " · " + TranslationServer.translate("PIERCE_VALUE") % int(stats.resolve(&"pierce", next.pierce))
	return "%s\n%s\n%s · %s\n%s" % [title, rank, damage_text, TranslationServer.translate("INTERVAL_VALUE") % interval, detail]


static func theoretical_direct_dps(ability: AbilityData, rank: int, stats: StatBlock) -> float:
	var values: AbilityLevelData = ability.levels[clampi(rank - 1, 0, ability.levels.size() - 1)]
	var damage: float = stats.resolve(&"damage", values.damage)
	var chance: float = stats.resolve(&"critical_chance", values.critical_chance)
	var multiplier: float = stats.resolve(&"critical_multiplier", values.critical_multiplier)
	damage *= 1.0 + chance * (multiplier - 1.0)
	if ability.delivery == AbilityData.Delivery.ORBIT:
		return damage / maxf(0.01, stats.resolve(&"hit_interval", values.hit_interval))
	return damage * stats.resolve(&"amount", values.amount) / stats.resolve(&"cooldown", values.cooldown)


static func current(ability: AbilityData, rank: int, stats: StatBlock) -> String:
	var values: AbilityLevelData = ability.levels[clampi(rank - 1, 0, ability.levels.size() - 1)]
	return "%s\n%s\n%s\n%s" % [TranslationServer.translate(ability.display_name), TranslationServer.translate("ABILITY_RANK") % [rank, ability.level_cap()], TranslationServer.translate("DAMAGE_VALUE") % stats.resolve(&"damage", values.damage), TranslationServer.translate("THEORETICAL_DPS") % theoretical_direct_dps(ability, rank, stats)]
