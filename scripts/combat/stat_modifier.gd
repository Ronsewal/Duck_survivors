@tool
class_name StatModifier
extends RefCounted

enum Operation { FLAT, PERCENT, MULTIPLIER }

var stat: StringName
var operation: Operation
var amount: float


func _init(stat_name: StringName = &"damage", value: float = 0.0, mode: Operation = Operation.FLAT) -> void:
	stat = stat_name
	amount = value
	operation = mode
