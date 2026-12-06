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


func final_wave_from(first: int = 1) -> int:
	for index: int in range(maxi(0, first - 1), waves.size()):
		if waves[index] != null and waves[index].final_wave:
			return index + 1
	return waves.size()
