class_name DamageNumber
extends Node2D
## Configure actual health damage and critical status before adding to the tree.

var amount: float = 0.0
var critical: bool = false

const LIFETIME: float = 0.7
const RISE_SPEED: float = 42.0
var _age: float = 0.0
var _label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	z_index = 100
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.text = str(roundi(amount)) if is_equal_approx(amount, roundf(amount)) else "%.1f" % amount
	if amount < 0.1:
		_label.text = "<0.1"
	if critical:
		_label.text += "!"
	_label.add_theme_font_size_override("font_size", 22 if critical else 17)
	_label.add_theme_color_override("font_color", Color("ffd264") if critical else Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color("24202b"))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	_label.position = Vector2(-_label.get_minimum_size().x * 0.5, -28.0)


func _process(delta: float) -> void:
	_age += delta
	position.y -= RISE_SPEED * delta
	modulate.a = 1.0 - clampf((_age - 0.35) / (LIFETIME - 0.35), 0.0, 1.0)
	if _age >= LIFETIME:
		queue_free()
