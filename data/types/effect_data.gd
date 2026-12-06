@tool
class_name EffectData
extends GameData

enum Kind { DAMAGE, BURNING, POISON, SLOW, STUN, KNOCKBACK, EXPLOSION, ARMOR_REDUCTION }

@export_group("Effect")
@export var kind: Kind = Kind.DAMAGE
@export var amount: float = 10.0
@export_range(0.0, 1.0) var chance: float = 1.0
@export var duration: float = 0.0
@export var interval: float = 1.0
@export var area_radius: float = 0.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not is_finite(amount) or not is_finite(duration) or not is_finite(interval) or not is_finite(chance) or amount < 0 or duration < 0 or interval <= 0 or chance < 0 or chance > 1:
		errors.append("Invalid effect amount, timing or probability")
	if not is_finite(area_radius) or area_radius < 0:
		errors.append("Area radius cannot be negative; zero uses the ability level radius")
	if kind < Kind.DAMAGE or kind > Kind.ARMOR_REDUCTION:
		errors.append("Unknown effect kind")
	if kind in [Kind.BURNING, Kind.POISON, Kind.SLOW, Kind.STUN, Kind.ARMOR_REDUCTION] and duration <= 0:
		errors.append("Timed effect duration must be positive")
	if kind in [Kind.SLOW, Kind.ARMOR_REDUCTION] and amount > 1:
		errors.append("Slow and armor reduction amounts use fractions between 0 and 1")
	return errors


static func validate_list(effects: Array[EffectData]) -> PackedStringArray:
	var errors := PackedStringArray()
	for index: int in effects.size():
		var effect := effects[index]
		if effect == null:
			errors.append("Missing effect %d" % (index + 1))
			continue
		for message: String in effect.validate():
			errors.append("Effect %d: %s" % [index + 1, message])
	return errors
