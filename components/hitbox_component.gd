class_name HitboxComponent
extends Area2D
## Damage geometry is independent of movement collision geometry.

var receiver: HealthComponent


static func create(health: HealthComponent, shape: Shape2D, layer: int) -> HitboxComponent:
	var hitbox := HitboxComponent.new()
	hitbox.name = "Hitbox"
	hitbox.receiver = health
	hitbox.collision_layer = layer
	hitbox.collision_mask = 0
	hitbox.monitoring = false
	var collider := CollisionShape2D.new()
	collider.shape = shape
	hitbox.add_child(collider)
	return hitbox
