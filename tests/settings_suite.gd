extends RefCounted


static func run(tree: SceneTree, check: Callable) -> void:
	var prefix := "user://settings_test_%d" % OS.get_process_id()
	var path := prefix + ".json"
	var legacy_path := prefix + ".cfg"
	var settings := LocaleSettings.new(path, legacy_path)
	check.call(settings.language() == "ru", "Settings default to Russian")
	var options := [
		LocaleSettings.MUSIC, LocaleSettings.SOUND, LocaleSettings.EFFECTS,
		LocaleSettings.DAMAGE_NUMBERS, LocaleSettings.CAMERA_SHAKE, LocaleSettings.VIBRATION,
	]
	check.call(options.all(settings.enabled), "Settings default to enabled for all presentation options")
	check.call(settings.set_preference(LocaleSettings.LANGUAGE, "en") == OK, "Settings save an initial preference")
	for key: StringName in options:
		check.call(settings.set_preference(key, false) == OK, "Settings save %s" % key)
	var reopened := LocaleSettings.new(path, legacy_path)
	check.call(reopened.language() == "en" and not options.any(reopened.enabled), "Language and presentation settings reload from disk")

	_write(path, "{\"language\": \"de\", \"music\": \"false\", \"effects\": false}")
	reopened = LocaleSettings.new(path, legacy_path)
	check.call(reopened.language() == "ru" and reopened.enabled(LocaleSettings.MUSIC) and not reopened.enabled(LocaleSettings.EFFECTS), "Invalid values use defaults while valid settings still load")
	_write(path, "{\"language\":")
	reopened = LocaleSettings.new(path, legacy_path)
	check.call(reopened.language() == "ru" and options.all(reopened.enabled), "Unparseable settings use safe defaults")
	check.call(reopened.set_preference(LocaleSettings.LANGUAGE, "uk") == ERR_INVALID_PARAMETER, "Unsupported locales cannot be set")
	check.call(reopened.set_preference(LocaleSettings.LANGUAGE, "en") == OK and LocaleSettings.new(path).language() == "en", "A valid write repairs the corrupted file")
	DirAccess.remove_absolute(path)

	var legacy := ConfigFile.new()
	legacy.set_value("combat", "damage_numbers", false)
	legacy.save(legacy_path)
	reopened = LocaleSettings.new(path, legacy_path)
	check.call(not reopened.enabled(LocaleSettings.DAMAGE_NUMBERS), "An existing damage number preference is preserved")
	DirAccess.remove_absolute(legacy_path)

	var active := LocaleSettings.initialize(tree)
	var music_bus := AudioServer.get_bus_index(LocaleSettings.MUSIC_BUS)
	var sound_bus := AudioServer.get_bus_index(LocaleSettings.SOUND_BUS)
	check.call(music_bus >= 0 and sound_bus >= 0 and music_bus != sound_bus, "Music and sound effects have independent audio buses")
	if music_bus >= 0 and sound_bus >= 0:
		var music := active.enabled(LocaleSettings.MUSIC)
		var sound := active.enabled(LocaleSettings.SOUND)
		active.set_preference(LocaleSettings.MUSIC, false)
		active.set_preference(LocaleSettings.SOUND, true)
		check.call(AudioServer.is_bus_mute(music_bus) and not AudioServer.is_bus_mute(sound_bus), "Music can be muted independently of sound effects")
		active.set_preference(LocaleSettings.MUSIC, true)
		active.set_preference(LocaleSettings.SOUND, false)
		check.call(not AudioServer.is_bus_mute(music_bus) and AudioServer.is_bus_mute(sound_bus), "Sound effects can be muted independently of music")
		active.set_preference(LocaleSettings.MUSIC, music)
		active.set_preference(LocaleSettings.SOUND, sound)
	_check_hit_feedback(tree, active, check)


static func _check_hit_feedback(tree: SceneTree, settings: LocaleSettings, check: Callable) -> void:
	var level := preload("res://scenes/test_level.tscn").instantiate()
	tree.root.add_child(level)
	var player: PlayerController = level.player
	var resting := Vector2(5, -7)
	player.camera.offset = resting
	var shake := settings.enabled(LocaleSettings.CAMERA_SHAKE)
	var visuals := settings.enabled(LocaleSettings.EFFECTS)
	settings.set_preference(LocaleSettings.CAMERA_SHAKE, true)
	player.health.receive(DamageEvent.new(1, HealthComponent.Team.ENEMY))
	player._physics_process(0.01)
	check.call(player.camera.offset != resting, "Player damage shakes the camera relative to its map offset")
	settings.set_preference(LocaleSettings.CAMERA_SHAKE, false)
	check.call(player.camera.offset == resting, "Disabling shake immediately restores the map camera offset")
	var blast := EffectData.new()
	blast.kind = EffectData.Kind.EXPLOSION
	var attack := DamageEvent.new(2, HealthComponent.Team.ENEMY)
	var effects: Array[EffectSnapshot] = [EffectSnapshot.new(blast, 48)]
	settings.set_preference(LocaleSettings.EFFECTS, true)
	level.effects.impact(player.global_position, attack, effects)
	var flash := level.effects.get_child(0) as ExplosionFlash
	settings.set_preference(LocaleSettings.EFFECTS, false)
	var health_before := player.state.health
	player.health.invulnerability_remaining = 0
	level.effects.impact(player.global_position, attack, effects)
	player._physics_process(0.01)
	check.call(not flash.visible and level.effects.get_child_count() == 1 and player.state.health < health_before, "Suppressing flashes keeps blast damage active and hides the current flash")
	check.call(player.camera.offset == resting, "A new hit respects disabled camera shake")
	level.free()
	settings.set_preference(LocaleSettings.EFFECTS, visuals)
	settings.set_preference(LocaleSettings.CAMERA_SHAKE, shake)


static func _write(path: String, contents: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()
