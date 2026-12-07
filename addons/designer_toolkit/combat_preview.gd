@tool
extends Control

const COLLISION := Color("8cdb9f")
const HITBOX := Color("f092aa")
const ATTACK := Color("f6c975")
const DETECTION := Color("82c9f0")
const LEASH := Color("b6a0fc")

var enemy: EnemyData
var enemy_attack: AttackData
var ability: AbilityData
var rank := 1
var _look := Vector2.RIGHT
var _aim := Vector2.RIGHT
var _line_width := 1.0


func _ready() -> void:
	custom_minimum_size.y = 220
	size_flags_horizontal = SIZE_EXPAND_FILL


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var offset: Vector2 = event.position - size * 0.5
		if not offset.is_zero_approx():
			_aim = offset.normalized()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if enemy != null:
		_look = Vector2.from_angle(rotate_toward(_look.angle(), _aim.angle(), maxf(0, enemy.look_turn_speed) * delta))
		queue_redraw()
	elif ability != null and _aim != _look:
		_look = _aim
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("142022"))
	if enemy != null:
		_draw_enemy()
	elif ability != null and rank <= ability.levels.size() and ability.levels[rank - 1] != null and ability.levels[rank - 1].validate().is_empty():
		_draw_ability(ability.levels[rank - 1])


func _scale(extent: float) -> void:
	var zoom := minf(size.x, size.y) * 0.43 / maxf(20, extent)
	if zoom <= 0 or not is_finite(zoom):
		zoom = 1.0
	_line_width = 1.25 / zoom
	draw_set_transform(size * 0.5, 0, Vector2.ONE * zoom)


func _ring(center: Vector2, radius: float, color: Color) -> void:
	if radius > 0 and is_finite(radius):
		draw_arc(center, radius, 0, TAU, 64, color, _line_width, true)


func _draw_enemy() -> void:
	var reach := enemy_attack.reach_from_center(enemy.collision_radius) if enemy_attack != null else 0.0
	var attack_extent := reach
	if enemy_attack != null and enemy_attack.kind == AttackData.Kind.CHARGE and enemy_attack.charge_speed > 0:
		attack_extent = enemy_attack.charge_speed * enemy_attack.dash_duration()
	var extent := maxf(maxf(enemy.leash_radius, enemy.detection_radius), maxf(attack_extent, enemy.collision_radius))
	var dimensions := Vector2.ZERO
	if enemy.sprite != null:
		dimensions = enemy.sprite.get_size() * enemy.sprite_scale
		var sprite_extent := dimensions * 0.5 + enemy.sprite_offset.abs()
		extent = maxf(extent, maxf(sprite_extent.x, sprite_extent.y))
	_scale(extent)
	if enemy.sprite != null:
		draw_texture_rect(enemy.sprite, Rect2(enemy.sprite_offset - dimensions * 0.5, dimensions), false)
	else:
		draw_circle(Vector2.ZERO, maxf(0, enemy.collision_radius), enemy.preview_color)
		var face := _look * enemy.face_offset
		for side: float in [-1.0, 1.0]:
			var eye := face + _look.orthogonal() * (side * 5.0)
			draw_circle(eye, 3.5, Color("e5e5c7"))
			draw_circle(eye + _look * 1.3, 2.2, Color("263e33"))
	draw_line(Vector2.ZERO, _look * (maxf(enemy.collision_radius, enemy.face_offset) + 18), Color("edf6f8"), _line_width, true)
	_ring(Vector2.ZERO, enemy.collision_radius, COLLISION)
	_ring(Vector2.ZERO, enemy.hitbox_radius, HITBOX)
	_ring(Vector2.ZERO, enemy.detection_radius, DETECTION)
	_ring(Vector2.ZERO, enemy.leash_radius, LEASH)
	_ring(Vector2.ZERO, reach, ATTACK)
	if enemy_attack == null or not enemy_attack.show_telegraph:
		return
	var telegraph := enemy_attack.telegraph_color
	match enemy_attack.kind:
		AttackData.Kind.CHARGE:
			draw_line(Vector2.ZERO, _look * attack_extent, Color(telegraph, 0.3), maxf(_line_width, enemy.collision_radius * 2), true)
		AttackData.Kind.AREA, AttackData.Kind.SUICIDE:
			draw_circle(Vector2.ZERO, maxf(0, enemy_attack.area_radius), Color(telegraph, 0.16))
		_:
			draw_arc(Vector2.ZERO, maxf(0, enemy.collision_radius + 4), _look.angle() - 0.7, _look.angle() + 0.7, 20, telegraph, _line_width * 2, true)


func _draw_ability(level: AbilityLevelData) -> void:
	var reach := level.attack_range
	var aim_point := _look * reach * 0.55 if ability.targeting != AbilityData.Targeting.SELF else Vector2.ZERO
	var extent := maxf(reach, maxf(level.beam_length, maxf(level.area_radius + aim_point.length(), level.orbit_radius + level.blade_radius)))
	_scale(extent)
	draw_circle(Vector2.ZERO, _line_width * 4.0, Color("edf6f8"))
	_ring(Vector2.ZERO, reach, DETECTION)
	match ability.delivery:
		AbilityData.Delivery.PROJECTILE:
			var projectile_reach := maxf(0, minf(reach, level.projectile_speed * level.lifetime))
			var count := clampi(level.amount, 1, 32)
			for index: int in count:
				var offset := float(index) / (count - 1) - 0.5 if count > 1 else 0.0
				var origin := _look.orthogonal() * level.muzzle_spacing * offset
				var end := origin + _look.rotated(deg_to_rad(level.spread_degrees) * offset) * projectile_reach
				draw_line(origin, end, ability.projectile_color, _line_width, true)
				draw_circle(end, maxf(ability.projectile_radius, _line_width), ability.projectile_color)
			if level.impact_area_duration > 0:
				_ring(aim_point, level.impact_area_radius, ATTACK)
		AbilityData.Delivery.MELEE:
			var angle := deg_to_rad(level.swing_degrees)
			draw_arc(Vector2.ZERO, reach, _look.angle() - angle * 0.5, _look.angle() + angle * 0.5, 36, ATTACK, _line_width * 2, true)
		AbilityData.Delivery.AREA, AbilityData.Delivery.DEPLOYABLE:
			_ring(aim_point, level.area_radius, ATTACK)
			draw_circle(aim_point, _line_width * 2, ATTACK)
		AbilityData.Delivery.AURA:
			_ring(Vector2.ZERO, level.area_radius, ATTACK)
		AbilityData.Delivery.ORBIT:
			_ring(Vector2.ZERO, level.orbit_radius, ATTACK)
			var count := clampi(level.amount, 1, 48)
			for index: int in count:
				_ring(_look.rotated(TAU * index / count) * level.orbit_radius, level.blade_radius, ATTACK)
		AbilityData.Delivery.CHAIN:
			draw_line(Vector2.ZERO, aim_point, ATTACK, _line_width * 2, true)
			_ring(aim_point, level.chain_jump_range, ATTACK)
		AbilityData.Delivery.BEAM:
			draw_line(Vector2.ZERO, _look * level.beam_length, Color(ATTACK, 0.35), maxf(1, level.beam_width), true)
