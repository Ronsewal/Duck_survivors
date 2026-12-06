extends Node2D
## An isolated arena running the same weapon, actors, and effects as a normal session.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const PLAYER_DATA := preload("res://data/player/default_player.tres")
const TANK_DATA := preload("res://data/enemies/tank.tres")
const FIREBALL := preload("res://data/abilities/fireball.tres")
const ARENA := Rect2(-485, -565, 970, 1130)
const RANGE_COLOR := Color(0.47, 0.73, 0.66, 0.28)

@export var fixture_title: String
@export_multiline var observation: String
@export var delivery: AbilityData.Delivery = AbilityData.Delivery.PROJECTILE
@export var targeting: AbilityData.Targeting = AbilityData.Targeting.NEAREST
@export var delivery_fixture: bool = false

var player: PlayerController
var weapon: AutoWeapon
var registry: TargetRegistry
var effects: EffectSystem

@onready var attack_nodes: Node2D = $AttackNodes
@onready var title_label: Label = $UI/Margin/Details/Title
@onready var observation_label: Label = $UI/Margin/Details/Observation
@onready var controls_label: Label = $UI/Margin/Details/Controls


func _ready() -> void:
	title_label.text = fixture_title
	observation_label.text = observation
	registry = TargetRegistry.new()
	add_child(registry)
	effects = EffectSystem.new()
	effects.registry = registry
	add_child(effects)
	player = PLAYER_SCENE.instantiate() as PlayerController
	player.data = PLAYER_DATA
	player.world_bounds = ARENA
	add_child(player)
	player.camera.enabled = false
	registry.register(player.health)
	_spawn_targets()
	weapon = AutoWeapon.new()
	weapon.ability = _create_ability()
	weapon.owner_health = player.health
	weapon.owner_stats = player.stats
	weapon.registry = registry
	weapon.projectile_parent = attack_nodes
	weapon.effects_system = effects
	weapon.muzzle = player.get_node("WeaponPivot/Muzzle") as Node2D
	weapon.aim_changed.connect(player.aim)
	add_child(weapon)
	_update_controls()


func _create_ability() -> AbilityData:
	var ability := AbilityData.new()
	ability.id = &"x02_fixture"
	ability.display_name = fixture_title
	ability.delivery = delivery
	ability.targeting = targeting
	var values := AbilityLevelData.new()
	values.damage = 18.0
	values.cooldown = 1.6
	values.attack_range = 450.0
	values.area_radius = 105.0
	values.hit_interval = 0.42
	values.projectile_speed = 370.0
	values.orbit_radius = 135.0
	values.orbit_speed = 2.2
	values.blade_radius = 22.0
	ability.projectile_radius = 7.0
	ability.projectile_color = Color("9de7cf")
	match delivery:
		AbilityData.Delivery.PROJECTILE:
			if delivery_fixture:
				values.effects = FIREBALL.levels[0].effects.duplicate()
				values.projectile_speed = 260.0
				values.area_radius = 82.0
				ability.projectile_color = FIREBALL.projectile_color
		AbilityData.Delivery.AREA:
			values.duration = 1.3
		AbilityData.Delivery.AURA:
			values.area_radius = 145.0
		AbilityData.Delivery.ORBIT:
			values.amount = 3
		AbilityData.Delivery.CHAIN:
			values.amount = 3
			values.chain_jump_range = 112.0
			values.chain_damage_multiplier = 0.65
		AbilityData.Delivery.BEAM:
			values.beam_length = 420.0
			values.beam_width = 32.0
			values.duration = 0.6
		AbilityData.Delivery.DEPLOYABLE:
			values.deployable_kind = AbilityLevelData.DeployableKind.MINE
	ability.levels = [values]
	return ability


func _spawn_targets() -> void:
	if delivery_fixture:
		_spawn_delivery_targets()
		return
	match targeting:
		AbilityData.Targeting.MOVEMENT_DIRECTION, AbilityData.Targeting.RANDOM_DIRECTION:
			_spawn_target("N", Vector2(0, -235), 300)
			_spawn_target("E", Vector2(240, 0), 300)
			_spawn_target("S", Vector2(0, 235), 300)
			_spawn_target("W", Vector2(-240, 0), 300)
		AbilityData.Targeting.SELF:
			_spawn_target("Inside", Vector2(0, -76), 300)
			_spawn_target("Outside", Vector2(0, -210), 300)
		AbilityData.Targeting.RANDOM_POSITION:
			_spawn_target("A", Vector2(-180, -165), 300)
			_spawn_target("B", Vector2(165, -225), 300)
			_spawn_target("C", Vector2(160, 205), 300)
			_spawn_target("D", Vector2(-180, 190), 300)
		AbilityData.Targeting.ENEMY_CLUSTER:
			_spawn_target("Lone", Vector2(-32, -125), 300)
			_spawn_target("B", Vector2(240, -155), 300)
			_spawn_target("C", Vector2(300, -225), 300)
			_spawn_target("D", Vector2(300, -90), 300)
		_:
			_spawn_target("A", Vector2(-32, -125), 240)
			_spawn_target("B", Vector2(280, -180), 440)
			_spawn_target("C", Vector2(162, 140), 120)
			_spawn_target("D", Vector2(-350, 240), 320)
			_spawn_target("Outside range", Vector2(65, 520), 530)


func _spawn_delivery_targets() -> void:
	match delivery:
		AbilityData.Delivery.AURA, AbilityData.Delivery.ORBIT:
			_spawn_target("A", Vector2(-98, -74), 300)
			_spawn_target("B", Vector2(103, -68), 300)
			_spawn_target("C", Vector2(0, 125), 300)
			_spawn_target("Outside", Vector2(0, -270), 300)
		AbilityData.Delivery.CHAIN:
			_spawn_target("A", Vector2(0, -154), 300)
			_spawn_target("B", Vector2(86, -203), 300)
			_spawn_target("C", Vector2(167, -251), 300)
			_spawn_target("Outside", Vector2(-290, 65), 300)
		AbilityData.Delivery.BEAM:
			_spawn_target("A", Vector2(0, -160), 300)
			_spawn_target("B", Vector2(0, -320), 300)
			_spawn_target("Outside", Vector2(145, -215), 300)
		_:
			_spawn_target("A", Vector2(0, -210), 300)
			_spawn_target("B", Vector2(70, -245), 300)
			_spawn_target("Outside", Vector2(-190, -255), 300)


func _spawn_target(marker: String, point: Vector2, hit_points: float) -> void:
	var enemy := EnemyController.new()
	enemy.data = TANK_DATA.duplicate() as EnemyData
	enemy.data.max_health = hit_points
	enemy.registry = registry
	enemy.projectile_parent = attack_nodes
	enemy.position = point
	enemy.simulation_enabled = false
	enemy.debug_view = true
	add_child(enemy)
	var caption := Label.new()
	caption.position = Vector2(-95, 31)
	caption.size.x = 190
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 21)
	caption.add_theme_color_override("font_color", Color("e6dccc"))
	enemy.add_child(caption)
	_update_health(hit_points, hit_points, caption, marker)
	enemy.health.health_changed.connect(_update_health.bind(caption, marker))


func _update_health(current: float, _maximum: float, caption: Label, marker: String) -> void:
	caption.text = "%s  ·  %.0f HP" % [marker, current]


func _physics_process(_delta: float) -> void:
	player.position = player.position.clamp(ARENA.position + Vector2(32, 32), ARENA.end - Vector2(32, 32))
	queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	match event.physical_keycode:
		KEY_R:
			get_tree().reload_current_scene()
		KEY_T:
			weapon.enabled = not weapon.enabled
			if not weapon.enabled:
				for attack: Node in attack_nodes.get_children():
					if attack is AbilityField:
						attack.retire()
			_update_controls()
		KEY_G:
			player.health.self_destruct(DamageEvent.new(0, HealthComponent.Team.ENEMY))


func _update_controls() -> void:
	var phase := "Night" if weapon.enabled else "Day"
	controls_label.text = "%s   ·   WASD move   ·   T change phase   ·   G enter Ghost   ·   R reset" % phase


func _draw() -> void:
	draw_rect(ARENA, Color("192735"))
	draw_rect(ARENA, Color("304354"), false, 2.0)
	if is_instance_valid(weapon):
		draw_arc(player.position, weapon.current_values().attack_range, 0, TAU, 96, RANGE_COLOR, 2.0, true)
