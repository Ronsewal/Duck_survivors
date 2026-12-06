@tool
extends RefCounted


static func duplicate_sequence(source: WaveSequenceData, id: StringName) -> WaveSequenceData:
	var copy := source.duplicate(false) as WaveSequenceData
	copy.id = id
	var waves: Array[WaveData] = []
	for index: int in source.waves.size():
		var wave := source.waves[index]
		var wave_id := StringName("%s_wave_%d" % [id, index + 1])
		waves.append(null if wave == null else duplicate_wave(wave, wave_id))
	copy.waves = waves
	return copy


static func duplicate_wave(source: WaveData, id: StringName, known_ids: Callable = Callable()) -> WaveData:
	var copy := source.duplicate(false) as WaveData
	copy.id = id
	var id_map: Dictionary[StringName, StringName] = {}
	var events: Array[SpawnEvent] = []
	for index: int in source.events.size():
		var event := source.events[index]
		if event == null:
			events.append(null)
			continue
		var candidate := StringName("%s_event_%d" % [id, index + 1])
		var cloned := duplicate_event(event, known_ids.call(candidate) if known_ids.is_valid() else candidate)
		id_map[event.id] = cloned.id
		events.append(cloned)
	for event: SpawnEvent in events:
		if event != null and id_map.has(event.condition_event_id):
			event.condition_event_id = id_map[event.condition_event_id]
	copy.events = events
	return copy


static func duplicate_event(source: SpawnEvent, id: StringName) -> SpawnEvent:
	var copy := source.duplicate(false) as SpawnEvent
	copy.id = id
	copy.enemy_variants = source.enemy_variants.duplicate()
	return copy
