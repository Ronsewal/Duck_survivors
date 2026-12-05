class_name Projectile
extends Node2D
## Swept ray delivery prevents tunnelling. Independent from its original owner.

var direction: Vector2 = Vector2.RIGHT
var speed: float = 500.0
var remaining_lifetime: float = 2.0
var remaining_pierce: int = 0
var event: DamageEvent
var color: Color = Color("f6da82")
var _exclude: Array[RID] = []


func _ready() -> void:
	add_to_group("projectiles")
	queue_redraw()


func _physics_process(delta: float) -> void:
	var travel_time: float = minf(delta, remaining_lifetime)
	remaining_lifetime -= delta
	var finish := global_position + direction * speed * maxf(0, travel_time)
	var from: Vector2 = global_position
	var mask: int = 1 | 16 if event.source_team == HealthComponent.Team.ALLY else 1 | 8 | 32
	while true:
		var query := PhysicsRayQueryParameters2D.create(from, finish, mask, _exclude)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			break
		var collider: Object = hit.collider
		if collider is HitboxComponent:
			var hitbox: HitboxComponent = collider as HitboxComponent
			if is_instance_valid(hitbox.receiver):
				hitbox.receiver.receive(event)
			remaining_pierce -= 1
			if remaining_pierce >= 0:
				_exclude.append(hitbox.get_rid())
				from = hit.position + direction * 0.01
				continue
		global_position = hit.position
		queue_free()
		return
	global_position = finish
	if remaining_lifetime <= 0:
		queue_free()


func _draw() -> void:
	draw_line(-direction * 8, direction * 5, color.darkened(0.5), 7, true)
	draw_line(-direction * 8, direction * 5, color, 3, true)
