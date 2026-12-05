@tool
class_name BuildingSlot
extends Node2D
## Authoring marker with a fixed building type. Transactions arrive in B01.

enum InitialState { EMPTY, BUILT, DESTROYED }

signal destroyed(slot: BuildingSlot, event: DamageEvent)

var health: HealthComponent
var physics_body: StaticBody2D
var runtime_destroyed: bool = false

@export var slot_id: StringName
@export var building: BuildingData
@export_range(1, 100) var unlock_wave: int = 1
@export var initial_state: InitialState = InitialState.EMPTY
@export var initial_upgrades: Array[StringName] = []


func _ready() -> void:
	queue_redraw()
	if Engine.is_editor_hint() or building == null:
		return
	if initial_state == InitialState.BUILT:
		health = HealthComponent.new()
		health.name = "Health"
		var stats := StatBlock.new({&"max_health": building.max_health, &"armor": building.armor})
		health.configure(EntityState.new(building), stats, HealthComponent.Team.ALLY, HealthComponent.Category.BUILDING)
		health.target_radius = minf(building.footprint.x, building.footprint.y) / 2
		health.targetable = building.targetable
		health.died.connect(_on_destroyed)
		add_child(health)
		var hit_shape := RectangleShape2D.new()
		hit_shape.size = building.footprint
		add_child(HitboxComponent.create(health, hit_shape, 32))
		var bar := WorldHealthBar.new()
		bar.health = health
		bar.width = building.footprint.x
		bar.position = Vector2(0, -building.footprint.y / 2 - 8)
		add_child(bar)
	if initial_state == InitialState.BUILT and building.blocks_movement:
		var body := StaticBody2D.new()
		physics_body = body
		body.collision_layer = 2
		body.collision_mask = 0
		var collider := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = building.footprint
		collider.shape = shape
		body.add_child(collider)
		add_child(body)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()


func _get_configuration_warnings() -> PackedStringArray:
	var errors := PackedStringArray()
	if slot_id.is_empty():
		errors.append("Slot ID is required")
	if building == null:
		errors.append("Exactly one BuildingData reference is required")
	return errors


func _draw() -> void:
	if building == null:
		return
	var rect := Rect2(-building.footprint / 2, building.footprint)
	if runtime_destroyed:
		draw_rect(rect, Color("42514a"))
		return
	if initial_state != InitialState.BUILT:
		draw_rect(rect, Color(0.8, 0.83, 0.62, 0.07))
		draw_rect(rect, Color(0.8, 0.83, 0.62, 0.55), false, 2)
		draw_line(Vector2(-10, 0), Vector2(10, 0), Color("b4c598"), 2)
		draw_line(Vector2(0, -10), Vector2(0, 10), Color("b4c598"), 2)
		return
	draw_rect(Rect2(rect.position + Vector2(8, 12), rect.size), Color(0.06, 0.14, 0.12, 0.35))
	draw_rect(rect.grow(4), Color("1d342f"))
	draw_rect(rect, building.preview_color)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.55)), building.preview_color.lightened(0.13))
	if building.is_headquarters():
		draw_rect(Rect2(-15, 5, 30, rect.size.y / 2 - 5), Color("233f37"))
		draw_line(Vector2(-28, -25), Vector2(28, -25), Color("f2d38a"), 8)
		draw_line(Vector2(0, -45), Vector2(0, -5), Color("f2d38a"), 8)


func _on_destroyed(event: DamageEvent) -> void:
	runtime_destroyed = true
	if physics_body != null:
		physics_body.set_deferred("collision_layer", 0)
	queue_redraw()
	destroyed.emit(self, event)
