class_name EffectSnapshot
extends RefCounted

var kind: int
var amount: float
var chance: float
var duration: float
var interval: float
var radius: float


func _init(data: EffectData = null, level_radius: float = 0.0) -> void:
	if data == null:
		return
	kind = data.kind
	amount = data.amount
	chance = data.chance
	duration = data.duration
	interval = maxf(0.01, data.interval)
	radius = data.area_radius if data.area_radius > 0 else level_radius


func copy() -> EffectSnapshot:
	var result := EffectSnapshot.new()
	result.kind = kind
	result.amount = amount
	result.chance = chance
	result.duration = duration
	result.interval = interval
	result.radius = radius
	result.radius = radius
	return result
