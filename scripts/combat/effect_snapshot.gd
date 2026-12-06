class_name EffectSnapshot
extends RefCounted

var kind: int
var amount: float
var overrides_attack_damage: bool
var chance: float
var duration: float
var interval: float
var radius: float


func _init(data: EffectData = null, level_radius: float = 0.0) -> void:
	if data == null:
		return
	kind = data.kind
	amount = data.amount
	overrides_attack_damage = data.kind == EffectData.Kind.EXPLOSION and amount > 0
	chance = data.chance
	duration = data.duration
	interval = maxf(0.01, data.interval)
	radius = data.area_radius if data.area_radius > 0 else level_radius


func copy() -> EffectSnapshot:
	var result := EffectSnapshot.new()
	result.kind = kind
	result.amount = amount
	result.overrides_attack_damage = overrides_attack_damage
	result.chance = chance
	result.duration = duration
	result.interval = interval
	result.radius = radius
	return result
