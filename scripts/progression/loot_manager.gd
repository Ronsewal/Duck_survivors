class_name LootManager
extends Node2D

var player: PlayerController
var experience: ExperienceProgress
var drop_bounds: Rect2
var available_xp: float = 0.0
var collected_xp: float = 0.0
var enabled: bool = true
var rng := RandomNumberGenerator.new()


func drop(table: LootTable, point: Vector2) -> void:
	if table == null:
		return
	if rng.randf() < table.experience_chance and table.experience_amount > 0:
		spawn(Pickup.Kind.EXPERIENCE, table.experience_amount, point)
	if rng.randf() < table.health_chance:
		spawn(Pickup.Kind.HEALTH, table.healing_amount, point + Vector2(-14, 0))
	if rng.randf() < table.magnet_chance:
		spawn(Pickup.Kind.MAGNET, 1, point + Vector2(14, 0))


func spawn(kind: Pickup.Kind, amount: float, point: Vector2) -> Pickup:
	var pickup := Pickup.new()
	pickup.kind = kind
	pickup.amount = amount
	pickup.manager = self
	if drop_bounds.has_area():
		point = point.clamp(drop_bounds.position, drop_bounds.end)
	pickup.position = to_local(point)
	if kind == Pickup.Kind.EXPERIENCE:
		available_xp += amount
	add_child(pickup)
	return pickup


func attract_all_experience() -> void:
	for pickup: Pickup in get_children():
		if pickup.kind == Pickup.Kind.EXPERIENCE and not pickup.collected:
			pickup.attracted = true
