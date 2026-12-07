@tool
class_name AbilityDescriptions
extends RefCounted


static func preview(ability: AbilityData, current_level: int, stats: StatBlock) -> String:
	var next: AbilityLevelData = ability.levels[mini(current_level, ability.levels.size() - 1)]
	var previous: AbilityLevelData = ability.levels[maxi(0, current_level - 1)]
	var title: String = TranslationServer.translate(ability.display_name)
	var rank: String = TranslationServer.translate("NEW_ABILITY") if current_level == 0 else TranslationServer.translate("ABILITY_RANK") % [current_level + 1, ability.level_cap()]
	if current_level == 0 and ability.evolution_from != null:
		rank = TranslationServer.translate("EVOLUTION_REPLACEMENT")
	var compare: bool = current_level > 0
	var damage_text := _detail("DAMAGE", stats.resolve(&"damage", previous.damage), stats.resolve(&"damage", next.damage), compare)
	var details := _delivery_details(ability.delivery, previous, next, stats, compare)
	return "%s\n%s\n%s\n%s" % [title, rank, damage_text, " · ".join(details)]


static func offer_details(ability: AbilityData, current_level: int, stats: StatBlock) -> String:
	var values := ability.levels[clampi(current_level, 0, ability.level_cap() - 1)]
	var previous := ability.levels[clampi(current_level - 1, 0, ability.level_cap() - 1)]
	var compare := current_level > 0
	var details := PackedStringArray([_detail("DAMAGE", stats.resolve(&"damage", previous.damage), stats.resolve(&"damage", values.damage), compare)])
	details.append_array(_delivery_details(ability.delivery, previous, values, stats, compare))
	return " · ".join(details)


static func theoretical_direct_dps(ability: AbilityData, rank: int, stats: StatBlock) -> float:
	var values: AbilityLevelData = ability.levels[clampi(rank - 1, 0, ability.levels.size() - 1)]
	var damage: float = stats.resolve(&"damage", values.damage)
	var chance: float = stats.resolve(&"critical_chance", values.critical_chance)
	var multiplier: float = stats.resolve(&"critical_multiplier", values.critical_multiplier)
	damage *= 1.0 + chance * (multiplier - 1.0)
	# One stationary target stays in reach and receives every possible direct hit.
	# Each temporary zone contributes its own pulses, even when zones overlap.
	var interval := _hit_interval(values, stats)
	var cooldown := stats.resolve(&"cooldown", values.cooldown)
	match ability.delivery:
		AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT:
			return damage / interval if values.repeat_hits else 0.0
		AbilityData.Delivery.PROJECTILE:
			return damage * stats.resolve(&"amount", values.amount) / cooldown
		AbilityData.Delivery.AREA, AbilityData.Delivery.BEAM, AbilityData.Delivery.DEPLOYABLE:
			var duration := _active_duration(ability.delivery, values, stats)
			# AbilityField excludes pulses at the expiry boundary within one microsecond.
			var hits: int = maxi(1, ceili((duration - 0.000001) / interval)) if _can_repeat(ability.delivery, values) else 1
			return damage * hits / cooldown
	return damage / cooldown


static func current(ability: AbilityData, rank: int, stats: StatBlock) -> String:
	var values: AbilityLevelData = ability.levels[clampi(rank - 1, 0, ability.levels.size() - 1)]
	var details := _delivery_details(ability.delivery, values, values, stats, false)
	return "%s\n%s\n%s\n%s\n%s" % [
		_equipped_name(ability, rank),
		TranslationServer.translate("ABILITY_RANK") % [rank, ability.level_cap()],
		TranslationServer.translate("DAMAGE_VALUE") % stats.resolve(&"damage", values.damage),
		" · ".join(details),
		TranslationServer.translate("THEORETICAL_DPS") % theoretical_direct_dps(ability, rank, stats),
	]


static func _equipped_name(ability: AbilityData, rank: int) -> String:
	var title := TranslationServer.translate(ability.display_name)
	if not ability.armory_affix.is_empty() and rank == ability.level_cap():
		title += " · " + TranslationServer.translate(ability.armory_affix)
	return title


static func _delivery_details(delivery: AbilityData.Delivery, previous: AbilityLevelData, values: AbilityLevelData, stats: StatBlock, compare: bool) -> PackedStringArray:
	var details := PackedStringArray()
	var persistent: bool = delivery in [AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT]
	if not persistent:
		details.append(_detail("ABILITY_COOLDOWN", stats.resolve(&"cooldown", previous.cooldown), stats.resolve(&"cooldown", values.cooldown), compare))
	match delivery:
		AbilityData.Delivery.PROJECTILE:
			details.append(_detail("COUNT", stats.resolve(&"amount", previous.amount), stats.resolve(&"amount", values.amount), compare))
			details.append(_detail("PIERCE", stats.resolve(&"pierce", previous.pierce), stats.resolve(&"pierce", values.pierce), compare))
			var bounce := stats.resolve(&"bounce", values.bounce)
			var previous_bounce := stats.resolve(&"bounce", previous.bounce)
			if bounce > 0 or previous_bounce > 0:
				details.append(_detail("ABILITY_BOUNCE", previous_bounce, bounce, compare))
			if values.homing_strength > 0 or previous.homing_strength > 0:
				details.append(_detail("ABILITY_HOMING", previous.homing_strength, values.homing_strength, compare))
		AbilityData.Delivery.AREA, AbilityData.Delivery.AURA, AbilityData.Delivery.DEPLOYABLE:
			details.append(_detail("RADIUS", stats.resolve(&"area", previous.area_radius), stats.resolve(&"area", values.area_radius), compare))
		AbilityData.Delivery.ORBIT:
			details.append(_detail("COUNT", stats.resolve(&"amount", previous.amount), stats.resolve(&"amount", values.amount), compare))
			details.append(_detail("RADIUS", stats.resolve(&"area", previous.orbit_radius), stats.resolve(&"area", values.orbit_radius), compare))
		AbilityData.Delivery.CHAIN:
			details.append(_detail("ABILITY_CHAIN_TARGETS", stats.resolve(&"amount", previous.amount), stats.resolve(&"amount", values.amount), compare))
			details.append(_detail("ABILITY_JUMP_RANGE", stats.resolve(&"range", previous.chain_jump_range), stats.resolve(&"range", values.chain_jump_range), compare))
			details.append(_detail("ABILITY_JUMP_MULTIPLIER", previous.chain_damage_multiplier, values.chain_damage_multiplier, compare))
		AbilityData.Delivery.BEAM:
			details.append(_detail("ABILITY_BEAM_LENGTH", stats.resolve(&"range", previous.beam_length), stats.resolve(&"range", values.beam_length), compare))
			details.append(_detail("ABILITY_BEAM_WIDTH", stats.resolve(&"area", previous.beam_width), stats.resolve(&"area", values.beam_width), compare))
		AbilityData.Delivery.MELEE:
			details.append(_detail("RADIUS", stats.resolve(&"range", previous.attack_range), stats.resolve(&"range", values.attack_range), compare))
	if delivery == AbilityData.Delivery.DEPLOYABLE:
		var kind_keys := [&"ABILITY_MINE", &"ABILITY_TRAP", &"ABILITY_TURRET"]
		details.append(TranslationServer.translate(kind_keys[values.deployable_kind]))
	var duration := _active_duration(delivery, values, stats)
	var previous_duration := _active_duration(delivery, previous, stats)
	if duration > 0 or previous_duration > 0:
		details.append(_detail("ABILITY_DURATION", previous_duration, duration, compare))
	if persistent or duration > 0:
		if _can_repeat(delivery, values):
			details.append(_detail("INTERVAL", _hit_interval(previous, stats), _hit_interval(values, stats), compare))
		elif delivery != AbilityData.Delivery.DEPLOYABLE or values.deployable_kind != AbilityLevelData.DeployableKind.MINE:
			details.append(TranslationServer.translate("ABILITY_SINGLE_HIT"))
	return details


static func _detail(key: String, previous: float, value: float, compare: bool) -> String:
	if compare and not is_equal_approx(previous, value):
		return TranslationServer.translate(key + "_CHANGE") % [previous, value]
	return TranslationServer.translate(key + "_VALUE") % value


static func _hit_interval(values: AbilityLevelData, stats: StatBlock) -> float:
	return maxf(0.01, stats.resolve(&"hit_interval", values.hit_interval))


static func _active_duration(delivery: AbilityData.Delivery, values: AbilityLevelData, stats: StatBlock) -> float:
	match delivery:
		AbilityData.Delivery.DEPLOYABLE:
			return stats.resolve(&"duration", values.lifetime)
		AbilityData.Delivery.AREA, AbilityData.Delivery.BEAM:
			if values.duration > 0:
				return stats.resolve(&"duration", values.duration)
	return 0.0


static func _can_repeat(delivery: AbilityData.Delivery, values: AbilityLevelData) -> bool:
	return values.repeat_hits and (delivery != AbilityData.Delivery.DEPLOYABLE or values.deployable_kind != AbilityLevelData.DeployableKind.MINE)
