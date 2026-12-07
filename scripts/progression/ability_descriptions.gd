@tool
class_name AbilityDescriptions
extends RefCounted


static func preview(ability: AbilityData, current_level: int, stats: StatBlock) -> String:
	var title: String = TranslationServer.translate(ability.display_name)
	return "%s\n%s\n%s" % [title, offer_rank(ability, current_level), offer_details(ability, current_level, stats)]


static func offer_rank(ability: AbilityData, current_level: int) -> String:
	if current_level > 0:
		return TranslationServer.translate("ABILITY_RANK") % [current_level + 1, ability.level_cap()]
	if ability.evolution_from != null:
		return TranslationServer.translate("EVOLUTION_FROM") % TranslationServer.translate(ability.evolution_from.display_name)
	return TranslationServer.translate("NEW_ABILITY")


static func offer_description(ability: AbilityData, current_level: int) -> String:
	var description: String = TranslationServer.translate(ability.description)
	if description.strip_edges().is_empty():
		description = TranslationServer.translate("ABILITY_DELIVERY_DESCRIPTION_%d" % ability.delivery)
	if current_level == 0 and ability.evolution_from != null:
		description += " · " + TranslationServer.translate("EVOLUTION_REPLACEMENT")
	return description


static func offer_details(
	ability: AbilityData, current_level: int, stats: StatBlock,
	source_level: int = 0, source_stats: StatBlock = null,
) -> String:
	var next: AbilityLevelData = ability.levels[clampi(current_level, 0, ability.levels.size() - 1)]
	var previous_ability := ability
	var previous_rank := current_level
	var previous_stats := stats
	if current_level == 0 and source_level > 0 and ability.evolution_from != null:
		previous_ability = ability.evolution_from
		previous_rank = source_level
		if source_stats != null:
			previous_stats = source_stats
	var previous: AbilityLevelData = previous_ability.levels[clampi(previous_rank - 1, 0, previous_ability.levels.size() - 1)]
	var compare := previous_rank > 0
	var same_delivery := previous_ability.delivery == ability.delivery
	var damage_text := _detail("DAMAGE", previous_stats.resolve(&"damage", previous.damage), stats.resolve(&"damage", next.damage), compare)
	var details := PackedStringArray([damage_text])
	details.append_array(_delivery_details(
		ability.delivery, previous if same_delivery else next, next,
		stats, compare and same_delivery, previous_stats if same_delivery else stats,
	))
	_append_stat_details(details, ability.delivery, previous, next, previous_stats, stats, compare, same_delivery, true)
	_append_effect_details(details, previous_ability, previous, previous_stats, ability, next, stats, compare)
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
	if ability.delivery == AbilityData.Delivery.MELEE and values.breath_ticks > 0:
		var total := damage * values.breath_ticks
		if values.breath_core_duration > 0.0:
			total += damage * values.breath_core_ticks
			total += stats.resolve(&"damage", values.breath_finish_damage) * (1.0 + chance * (multiplier - 1.0))
		return total / maxf(cooldown, _active_duration(ability.delivery, values, stats))
	if ability.delivery == AbilityData.Delivery.BEAM and (values.beam_scan_duration > 0.0 or values.beam_flash_duration > 0.0):
		var activation := stats.resolve(&"duration", values.beam_scan_duration) if values.beam_scan_duration > 0.0 else 0.0
		return damage / maxf(cooldown, activation)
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


static func current_details(ability: AbilityData, rank: int, stats: StatBlock) -> String:
	var values: AbilityLevelData = ability.levels[clampi(rank - 1, 0, ability.levels.size() - 1)]
	var details := _delivery_details(ability.delivery, values, values, stats, false)
	_append_stat_details(details, ability.delivery, values, values, stats, stats, false, true)
	for effect: String in _effect_details(ability.effects + values.effects, values, stats).values():
		details.append(effect)
	return "%s\n%s\n%s\n%s\n%s\n%s" % [
		_equipped_name(ability, rank),
		TranslationServer.translate("ABILITY_RANK") % [rank, ability.level_cap()],
		offer_description(ability, rank),
		TranslationServer.translate("DAMAGE_VALUE") % stats.resolve(&"damage", values.damage),
		" · ".join(details),
		TranslationServer.translate("THEORETICAL_DPS") % theoretical_direct_dps(ability, rank, stats),
	]


static func _equipped_name(ability: AbilityData, rank: int) -> String:
	var title := TranslationServer.translate(ability.display_name)
	if not ability.armory_affix.is_empty() and rank == ability.level_cap():
		title += " · " + TranslationServer.translate(ability.armory_affix)
	return title


static func _delivery_details(
	delivery: AbilityData.Delivery, previous: AbilityLevelData, values: AbilityLevelData,
	stats: StatBlock, compare: bool, old_stats: StatBlock = null,
) -> PackedStringArray:
	var details := PackedStringArray()
	if old_stats == null:
		old_stats = stats
	var persistent: bool = delivery in [AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT]
	if not persistent:
		details.append(_detail("ABILITY_COOLDOWN", old_stats.resolve(&"cooldown", previous.cooldown), stats.resolve(&"cooldown", values.cooldown), compare))
	match delivery:
		AbilityData.Delivery.PROJECTILE:
			details.append(_detail("COUNT", old_stats.resolve(&"amount", previous.amount), stats.resolve(&"amount", values.amount), compare))
			details.append(_detail("PIERCE", old_stats.resolve(&"pierce", previous.pierce), stats.resolve(&"pierce", values.pierce), compare))
			var bounce := stats.resolve(&"bounce", values.bounce)
			var previous_bounce := old_stats.resolve(&"bounce", previous.bounce)
			if bounce > 0 or previous_bounce > 0:
				details.append(_detail("ABILITY_BOUNCE", previous_bounce, bounce, compare))
			if values.homing_strength > 0 or previous.homing_strength > 0:
				details.append(_detail("ABILITY_HOMING", previous.homing_strength, values.homing_strength, compare))
		AbilityData.Delivery.AREA, AbilityData.Delivery.AURA, AbilityData.Delivery.DEPLOYABLE:
			details.append(_detail("RADIUS", old_stats.resolve(&"area", previous.area_radius), stats.resolve(&"area", values.area_radius), compare))
		AbilityData.Delivery.ORBIT:
			details.append(_detail("COUNT", old_stats.resolve(&"amount", previous.amount), stats.resolve(&"amount", values.amount), compare))
			details.append(_detail("RADIUS", old_stats.resolve(&"area", previous.orbit_radius), stats.resolve(&"area", values.orbit_radius), compare))
			if values.orbit_outer_radius > 0.0:
				details.append(_detail("ABILITY_OUTER_RADIUS", old_stats.resolve(&"area", maxf(previous.orbit_radius, previous.orbit_outer_radius)), stats.resolve(&"area", values.orbit_outer_radius), compare))
		AbilityData.Delivery.CHAIN:
			details.append(_detail("ABILITY_CHAIN_TARGETS", old_stats.resolve(&"amount", previous.amount), stats.resolve(&"amount", values.amount), compare))
			details.append(_detail("ABILITY_JUMP_RANGE", old_stats.resolve(&"range", previous.chain_jump_range), stats.resolve(&"range", values.chain_jump_range), compare))
			details.append(_detail("ABILITY_JUMP_MULTIPLIER", previous.chain_damage_multiplier, values.chain_damage_multiplier, compare))
			if values.chain_link_duration > 0.0:
				details.append(_detail("ABILITY_LINK_WIDTH", old_stats.resolve(&"area", previous.chain_link_width), stats.resolve(&"area", values.chain_link_width), compare and previous.chain_link_duration > 0.0))
				details.append(_detail("ABILITY_LINK_DAMAGE", old_stats.resolve(&"damage", previous.chain_link_damage), stats.resolve(&"damage", values.chain_link_damage), compare and previous.chain_link_duration > 0.0))
				details.append(_detail("ABILITY_DURATION", 0.0, stats.resolve(&"duration", values.chain_link_duration), false))
		AbilityData.Delivery.BEAM:
			details.append(_detail("ABILITY_BEAM_LENGTH", old_stats.resolve(&"range", previous.beam_length), stats.resolve(&"range", values.beam_length), compare))
			details.append(_detail("ABILITY_BEAM_WIDTH", old_stats.resolve(&"area", previous.beam_width), stats.resolve(&"area", values.beam_width), compare))
		AbilityData.Delivery.MELEE:
			details.append(_detail("RADIUS", old_stats.resolve(&"range", previous.attack_range), stats.resolve(&"range", values.attack_range), compare))
			details.append(_detail("ABILITY_ANGLE", previous.swing_degrees, values.swing_degrees, compare))
			if values.breath_ticks > 0:
				details.append(_detail("ABILITY_WIDE_TICKS", previous.breath_ticks, values.breath_ticks, compare))
			if values.breath_core_duration > 0.0:
				details.append(_detail("ABILITY_CORE_RANGE", 0.0, stats.resolve(&"range", values.breath_core_range), false))
				details.append(_detail("ABILITY_ANGLE", 0.0, values.breath_core_degrees, false))
				details.append(_detail("ABILITY_FINISH_DAMAGE", 0.0, stats.resolve(&"damage", values.breath_finish_damage), false))
	if delivery == AbilityData.Delivery.DEPLOYABLE:
		var kind_keys := [&"ABILITY_MINE", &"ABILITY_TRAP", &"ABILITY_TURRET"]
		var kind: String = TranslationServer.translate(kind_keys[values.deployable_kind])
		if compare and previous.deployable_kind != values.deployable_kind:
			kind = "%s → %s" % [TranslationServer.translate(kind_keys[previous.deployable_kind]), kind]
		details.append(kind)
		if values.mine_trigger_radius > 0.0:
			details.append(_detail("ABILITY_ARM_TIME", old_stats.resolve(&"duration", previous.mine_arm_time), stats.resolve(&"duration", values.mine_arm_time), compare))
			details.append(_detail("ABILITY_FUSE_RADIUS", old_stats.resolve(&"area", previous.mine_trigger_radius), stats.resolve(&"area", values.mine_trigger_radius), compare))
			if values.mine_pull_duration > 0.0:
				details.append(_detail("ABILITY_PULL_RADIUS", 0.0, stats.resolve(&"area", values.mine_pull_radius), false))
				details.append(_detail("ABILITY_PULL_DURATION", 0.0, stats.resolve(&"duration", values.mine_pull_duration), false))
	var duration := _active_duration(delivery, values, stats)
	var previous_duration := _active_duration(delivery, previous, old_stats)
	if duration > 0 or previous_duration > 0:
		details.append(_detail("ABILITY_DURATION", previous_duration, duration, compare))
	if (persistent or duration > 0) and values.breath_ticks == 0:
		if _can_repeat(delivery, values):
			details.append(_detail("INTERVAL", _hit_interval(previous, old_stats), _hit_interval(values, stats), compare))
		elif delivery != AbilityData.Delivery.DEPLOYABLE or values.deployable_kind != AbilityLevelData.DeployableKind.MINE:
			details.append(TranslationServer.translate("ABILITY_SINGLE_HIT"))
	return details


static func _append_stat_details(
	details: PackedStringArray, delivery: AbilityData.Delivery,
	previous: AbilityLevelData, values: AbilityLevelData, old_stats: StatBlock,
	stats: StatBlock, compare: bool, same_delivery: bool, compact: bool = false,
) -> void:
	var fields := {
		&"critical_chance": &"critical_chance",
		&"critical_multiplier": &"critical_multiplier",
		&"knockback": &"knockback",
	}
	if same_delivery:
		match delivery:
			AbilityData.Delivery.PROJECTILE:
				fields.merge({&"projectile_speed": &"projectile_speed", &"duration": &"lifetime", &"spread": &"spread_degrees"})
			AbilityData.Delivery.AURA:
				var aura_modes := [&"ABILITY_AURA_CONTACT", &"ABILITY_AURA_PERIODIC"]
				var mode: String = TranslationServer.translate(aura_modes[int(values.aura_periodic)])
				if compare and previous.aura_periodic != values.aura_periodic:
					mode = "%s → %s" % [TranslationServer.translate(aura_modes[int(previous.aura_periodic)]), mode]
				details.append(mode)
			AbilityData.Delivery.ORBIT:
				fields[&"orbit_speed"] = &"orbit_speed"
				if not compare or not is_equal_approx(previous.blade_radius, values.blade_radius):
					details.append(_detail("ABILITY_BLADE_RADIUS", previous.blade_radius, values.blade_radius, compare))
			AbilityData.Delivery.DEPLOYABLE:
				if values.deployable_kind == AbilityLevelData.DeployableKind.TURRET:
					fields[&"projectile_speed"] = &"projectile_speed"
		if delivery not in [AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT]:
			fields[&"range"] = &"attack_range"
		if (delivery == AbilityData.Delivery.BEAM and (values.beam_scan_duration > 0.0 or values.beam_flash_duration > 0.0)) or values.mine_trigger_radius > 0.0 or values.breath_ticks > 0:
			fields.erase(&"range")
	for key: StringName in fields:
		var before := old_stats.resolve(key, previous.get(fields[key]))
		var after := stats.resolve(key, values.get(fields[key]))
		if compare and is_equal_approx(before, after):
			continue
		if compact and not compare:
			if is_zero_approx(after) or (key == &"critical_multiplier" and stats.resolve(&"critical_chance", values.critical_chance) == 0):
				continue
		var unit := ""
		match key:
			&"critical_chance":
				before *= 100.0
				after *= 100.0
				unit = "%"
			&"spread":
				unit = "°"
			&"range":
				unit = " " + TranslationServer.translate("ABILITY_DISTANCE_UNIT")
		var label: String = TranslationServer.translate("BUILD_VALUE_STAT_" + String(key).to_upper())
		var value_text := String.num(after, 2) + unit
		if compare:
			value_text = "%s%s → %s" % [String.num(before, 2), unit, value_text]
		details.append("%s %s" % [label, value_text])


static func _append_effect_details(
	details: PackedStringArray, previous_ability: AbilityData, previous: AbilityLevelData,
	old_stats: StatBlock, ability: AbilityData, values: AbilityLevelData, stats: StatBlock, compare: bool,
) -> void:
	var before := _effect_details(previous_ability.effects + previous.effects, previous, old_stats) if compare else {}
	var after := _effect_details(ability.effects + values.effects, values, stats)
	for key: String in after:
		var effect: String = after[key]
		if before.has(key) and before[key] != effect:
			details.append("%s → %s" % [before[key], effect])
		else:
			details.append(effect)
	for key: String in before:
		if not after.has(key):
			details.append(TranslationServer.translate("ABILITY_EFFECT_REMOVED") % before[key])


static func _effect_details(effects: Array[EffectData], values: AbilityLevelData, stats: StatBlock) -> Dictionary:
	var details := {}
	var occurrences := {}
	var strength := stats.resolve(&"status_efficiency", 1.0)
	for effect: EffectData in effects:
		if effect == null or effect.chance <= 0:
			continue
		var number: int = occurrences.get(effect.kind, 0)
		occurrences[effect.kind] = number + 1
		var snapshot := EffectSnapshot.new(effect, values.area_radius)
		var key := "ABILITY_EFFECT_%d" % snapshot.kind
		var amount := snapshot.amount
		var seconds := stats.resolve(&"duration", snapshot.duration)
		var description: String
		match snapshot.kind:
			EffectData.Kind.DAMAGE:
				description = TranslationServer.translate(key) % stats.resolve(&"damage", amount)
			EffectData.Kind.BURNING, EffectData.Kind.POISON:
				var interval := maxf(0.01, stats.resolve(&"hit_interval", snapshot.interval))
				description = TranslationServer.translate(key) % [stats.resolve(&"damage", amount) * strength, interval, seconds]
			EffectData.Kind.SLOW, EffectData.Kind.ARMOR_REDUCTION:
				var magnitude := minf(amount * strength, 1.0) if snapshot.kind == EffectData.Kind.SLOW else amount * strength
				description = TranslationServer.translate(key) % [magnitude * 100.0, seconds]
			EffectData.Kind.STUN:
				description = TranslationServer.translate(key) % (seconds * strength)
			EffectData.Kind.KNOCKBACK:
				description = TranslationServer.translate(key) % stats.resolve(&"knockback", amount * strength)
			EffectData.Kind.EXPLOSION:
				description = TranslationServer.translate(key) % stats.resolve(&"area", snapshot.radius)
				if snapshot.overrides_attack_damage:
					description += " · " + _detail("DAMAGE", 0, stats.resolve(&"damage", amount), false)
			_:
				continue
		if snapshot.chance < 1.0:
			description += " " + TranslationServer.translate("ABILITY_EFFECT_CHANCE") % (snapshot.chance * 100.0)
		details["%d:%d" % [snapshot.kind, number]] = description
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
			if delivery == AbilityData.Delivery.BEAM and values.beam_scan_duration > 0.0:
				return stats.resolve(&"duration", values.beam_scan_duration)
			if delivery == AbilityData.Delivery.BEAM and values.beam_flash_duration > 0.0:
				return stats.resolve(&"duration", values.beam_flash_duration)
			if values.duration > 0:
				return stats.resolve(&"duration", values.duration)
		AbilityData.Delivery.MELEE:
			if values.breath_ticks > 0:
				return stats.resolve(&"duration", values.duration + values.breath_core_duration)
	return 0.0


static func _can_repeat(delivery: AbilityData.Delivery, values: AbilityLevelData) -> bool:
	if delivery == AbilityData.Delivery.BEAM and (values.beam_scan_duration > 0.0 or values.beam_flash_duration > 0.0):
		return false
	return values.repeat_hits and (delivery != AbilityData.Delivery.DEPLOYABLE or values.deployable_kind != AbilityLevelData.DeployableKind.MINE)
