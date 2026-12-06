@tool
class_name WaveSequenceData
extends GameData

@export_group("Sequence")
@export var waves: Array[WaveData] = []


func validate() -> PackedStringArray:
	var errors := super.validate()
	if waves.is_empty() or waves.has(null):
		errors.append("A sequence requires non-null waves")
	return errors
