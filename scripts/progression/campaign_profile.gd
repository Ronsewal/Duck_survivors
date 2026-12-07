class_name CampaignProfile
extends RefCounted
## Local campaign economy. Transactions run synchronously on the game thread.

const PATH := "user://campaign_profile.json"
const MAP_IDS: Array[String] = [
	"first_line", "two_approaches", "crossroads", "triple_assault", "last_bastion",
]
const PISTOL := "starter_pistol"
const WEAPONS: Array[Dictionary] = [
	{"id": PISTOL, "resource": preload("res://data/abilities/starting/pistol.tres"), "price": 0, "requires_map": ""},
	{"id": "starter_bat", "resource": preload("res://data/abilities/starting/bat.tres"), "price": 55, "requires_map": "first_line"},
	{"id": "starter_uzi", "resource": preload("res://data/abilities/starting/uzi.tres"), "price": 60, "requires_map": "first_line"},
	{"id": "starter_shotgun", "resource": preload("res://data/abilities/starting/shotgun.tres"), "price": 85, "requires_map": "two_approaches"},
	{"id": "starter_sniper", "resource": preload("res://data/abilities/starting/sniper.tres"), "price": 95, "requires_map": "crossroads"},
	{"id": "starter_bazooka", "resource": preload("res://data/abilities/starting/bazooka.tres"), "price": 110, "requires_map": "triple_assault"},
]
const _VERSION := 1
const _CONSTRUCTION_TUTORIAL_VERSION := 2
const _TUTORIAL_STEPS := ["none", "open_shop", "buy", "equip", "done", "skipped"]
const _EMPTY_PROGRESS := {"best_wave": 0, "wins": 0, "paid_milestones": []}
const _EMPTY_RECEIPT := {
	"error": OK, "milestone_tokens": 0, "win_tokens": 0, "total_tokens": 0,
	"won": false, "first_win": false, "finished": false, "campaign_complete": false,
	"unlocked_map_id": "", "best_wave": 0,
}

static var _path := PATH
static var _data: Dictionary = {}
static var _load_error: Error = OK
static var _maps: Dictionary = {}


static func balance() -> int:
	_load()
	return _data.balance


static func map_progress(map_id: String) -> Dictionary:
	_load()
	return _data.maps.get(map_id, _EMPTY_PROGRESS).duplicate(true)


static func is_map_unlocked(map_id: String) -> bool:
	var index := MAP_IDS.find(map_id)
	return index == 0 or (index > 0 and int(map_progress(MAP_IDS[index - 1]).wins) > 0)


static func default_map_id() -> String:
	for map_id: String in MAP_IDS:
		if int(map_progress(map_id).wins) == 0 and is_map_unlocked(map_id):
			return map_id
	return MAP_IDS.back()


static func weapon_catalog() -> Array[Dictionary]:
	return WEAPONS.duplicate(true)


static func weapon_resource(id: String) -> AbilityData:
	return _weapon(id).get("resource") as AbilityData


static func owns_weapon(id: String) -> bool:
	_load()
	return id in _data.owned_weapons


static func equipped_weapon_id() -> String:
	_load()
	return _data.equipped_weapon


static func owned_weapons() -> Array[AbilityData]:
	var result: Array[AbilityData] = []
	for item: Dictionary in WEAPONS:
		if owns_weapon(item.id):
			result.append(item.resource)
	return result


static func buy_weapon(id: String) -> Error:
	var item := _weapon(id)
	if item.is_empty():
		return ERR_INVALID_PARAMETER
	if owns_weapon(id):
		return ERR_ALREADY_EXISTS
	if int(map_progress(item.requires_map).wins) == 0 or balance() < int(item.price):
		return ERR_UNAUTHORIZED
	var next := _data.duplicate(true)
	next.balance = int(next.balance) - int(item.price)
	next.owned_weapons.append(id)
	if next.tutorial in ["open_shop", "buy"]:
		next.tutorial = "equip"
	return _commit(next)


static func equip_weapon(id: String) -> Error:
	if not owns_weapon(id):
		return ERR_UNAUTHORIZED
	var completes_tutorial: bool = _data.tutorial == "equip" and id != PISTOL
	if _data.equipped_weapon == id and not completes_tutorial:
		return OK
	var next := _data.duplicate(true)
	next.equipped_weapon = id
	if completes_tutorial:
		next.tutorial = "done"
	return _commit(next)


static func tutorial_step() -> String:
	_load()
	return _data.tutorial


static func construction_tutorial_completed() -> bool:
	_load()
	return int(_data.get("construction_tutorial_version", 0)) >= _CONSTRUCTION_TUTORIAL_VERSION


static func complete_construction_tutorial() -> Error:
	if construction_tutorial_completed():
		return OK
	var next := _data.duplicate(true)
	next.construction_tutorial_version = _CONSTRUCTION_TUTORIAL_VERSION
	return _commit(next)


static func open_shop() -> Error:
	if tutorial_step() != "open_shop":
		return OK
	var next := _data.duplicate(true)
	next.tutorial = "buy"
	return _commit(next)


static func skip_tutorial() -> Error:
	if tutorial_step() not in ["open_shop", "buy", "equip"]:
		return OK
	var next := _data.duplicate(true)
	next.tutorial = "skipped"
	return _commit(next)


static func new_battle_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func record_wave(map_id: String, battle_id: String, wave: int) -> Dictionary:
	return _record_battle(map_id, battle_id, wave, false, false)


static func finish_battle(map_id: String, battle_id: String, wave: int, won: bool) -> Dictionary:
	return _record_battle(map_id, battle_id, wave, true, won)


static func _battle_rewards(map_id: String, battle_id: String) -> Dictionary:
	_load()
	var receipt: Dictionary = _data.battles.get(battle_id, {})
	if receipt.is_empty() or receipt.map_id != map_id:
		return _EMPTY_RECEIPT.duplicate()
	return receipt.duplicate()


## Selects an isolated profile, or reloads the default profile when called without a path.
static func load_profile(path: String = PATH) -> void:
	_path = path
	_data = {}
	_load_error = OK
	_load()


static func _record_battle(map_id: String, battle_id: String, wave: int, finished: bool, won: bool) -> Dictionary:
	var receipt := _battle_rewards(map_id, battle_id)
	if _data.battles.has(battle_id) and _data.battles[battle_id].map_id != map_id:
		receipt.error = ERR_INVALID_PARAMETER
		return receipt
	if receipt.finished:
		return receipt
	var map := _map_for(map_id)
	if (
		map == null
		or battle_id.is_empty()
		or wave < 0
		or wave > map.wave_count
		or (won and wave != map.wave_count)
		or not is_map_unlocked(map_id)
	):
		receipt.error = ERR_INVALID_PARAMETER
		return receipt
	var next := _data.duplicate(true)
	var progress: Dictionary = next.maps.get(map_id, _EMPTY_PROGRESS.duplicate(true))
	var updated := receipt.duplicate()
	updated.map_id = map_id
	updated.best_wave = maxi(wave, int(updated.best_wave))
	progress.best_wave = maxi(wave, int(progress.best_wave))
	for milestone: int in map.milestone_waves:
		if wave >= milestone and milestone not in progress.paid_milestones:
			progress.paid_milestones.append(milestone)
			updated.milestone_tokens = int(updated.milestone_tokens) + map.milestone_tokens
			next.balance = int(next.balance) + map.milestone_tokens
	updated.finished = finished
	updated.won = won
	if won:
		updated.first_win = int(progress.wins) == 0
		progress.wins = int(progress.wins) + 1
		updated.win_tokens = map.first_win_tokens if updated.first_win else map.repeat_win_tokens
		next.balance = int(next.balance) + int(updated.win_tokens)
		var index := MAP_IDS.find(map_id)
		updated.campaign_complete = index == MAP_IDS.size() - 1
		if updated.first_win and not updated.campaign_complete:
			updated.unlocked_map_id = MAP_IDS[index + 1]
		if index == 0 and next.tutorial == "none":
			next.tutorial = "open_shop"
	updated.total_tokens = int(updated.milestone_tokens) + int(updated.win_tokens)
	next.maps[map_id] = progress
	next.battles[battle_id] = updated
	if updated == receipt:
		return receipt
	var error := _commit(next)
	if error != OK:
		receipt.error = error
		return receipt
	return updated.duplicate()


static func _weapon(id: String) -> Dictionary:
	for item: Dictionary in WEAPONS:
		if item.id == id:
			return item
	return {}


static func _map_for(map_id: String) -> CampaignMap:
	if map_id not in MAP_IDS:
		return null
	if not _maps.has(map_id):
		_maps[map_id] = load("res://data/campaign/%s.tres" % map_id)
	return _maps[map_id] as CampaignMap


static func _load() -> void:
	if not _data.is_empty():
		return
	_data = {
		"version": _VERSION, "balance": 0, "owned_weapons": [PISTOL],
		"equipped_weapon": PISTOL, "tutorial": "none", "maps": {}, "battles": {},
	}
	if not FileAccess.file_exists(_path):
		return
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		_load_error = FileAccess.get_open_error()
		return
	var loaded: Variant = JSON.parse_string(file.get_as_text())
	if not _valid_save(loaded):
		_load_error = ERR_FILE_CORRUPT
		return
	loaded.version = int(loaded.version)
	loaded.balance = int(loaded.balance)
	for progress: Dictionary in loaded.maps.values():
		progress.best_wave = int(progress.best_wave)
		progress.wins = int(progress.wins)
		for index: int in progress.paid_milestones.size():
			progress.paid_milestones[index] = int(progress.paid_milestones[index])
	for receipt: Dictionary in loaded.battles.values():
		for field: String in _EMPTY_RECEIPT:
			if _EMPTY_RECEIPT[field] is int:
				receipt[field] = int(receipt[field])
	_data = loaded


static func _valid_save(saved: Variant) -> bool:
	if (
		not saved is Dictionary
		or saved.get("version") != _VERSION
		or not _nonnegative_integer(saved.get("balance"))
		or not saved.get("owned_weapons") is Array
		or PISTOL not in saved.owned_weapons
		or saved.get("equipped_weapon") not in saved.owned_weapons
		or saved.get("tutorial") not in _TUTORIAL_STEPS
		or not saved.get("construction_tutorial_completed", false) is bool
		or not _nonnegative_integer(saved.get("construction_tutorial_version", 0))
		or not saved.get("maps") is Dictionary
		or not saved.get("battles") is Dictionary
	):
		return false
	for id: Variant in saved.owned_weapons:
		if not id is String or _weapon(id).is_empty():
			return false
	for progress: Variant in saved.maps.values():
		if (
			not progress is Dictionary
			or not _nonnegative_integer(progress.get("best_wave"))
			or not _nonnegative_integer(progress.get("wins"))
			or not progress.get("paid_milestones") is Array
		):
			return false
		for milestone: Variant in progress.paid_milestones:
			if not _nonnegative_integer(milestone):
				return false
	for receipt: Variant in saved.battles.values():
		if not receipt is Dictionary or not receipt.get("map_id") is String:
			return false
		for field: String in _EMPTY_RECEIPT:
			var kind := typeof(_EMPTY_RECEIPT[field])
			if kind == TYPE_INT:
				if not _nonnegative_integer(receipt.get(field)):
					return false
			elif typeof(receipt.get(field)) != kind:
				return false
	return true


static func _nonnegative_integer(value: Variant) -> bool:
	return (
		(value is int or value is float)
		and value >= 0
		and value < 9007199254740992
		and floorf(float(value)) == value
	)


static func _commit(next: Dictionary) -> Error:
	if _load_error != OK:
		return _load_error
	var path := ProjectSettings.globalize_path(_path)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored := file.store_string(JSON.stringify(next) + "\n")
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path) if stored else ERR_FILE_CANT_WRITE
	if error == OK:
		_data = next
	else:
		DirAccess.remove_absolute(temporary)
	return error
