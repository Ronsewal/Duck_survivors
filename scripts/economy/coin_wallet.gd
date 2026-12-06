class_name CoinWallet
extends RefCounted
## One balance per session. Commit callbacks and notifications cannot reenter it.

signal changed

var balance: int:
	get:
		return _balance
var _balance: int = 0
var _busy: bool = false
var starting_balance: int = 0
var _transactions: Array[Dictionary] = []


func _init(starting_coins: int = 0) -> void:
	_balance = maxi(0, starting_coins)
	starting_balance = _balance


func can_afford(cost: int) -> bool:
	return cost >= 0 and cost <= _balance


func exchange(delta: int, commit: Callable = Callable(), category: StringName = &"adjustment", source: StringName = &"") -> bool:
	if _busy or (delta < 0 and delta < -_balance) or (delta > 0 and _balance > 9223372036854775807 - delta):
		return false
	_busy = true
	_balance += delta
	if commit.is_valid():
		commit.call()
	_transactions.append({"category": category, "source": source, "delta": delta, "balance": _balance})
	changed.emit()
	_busy = false
	return true


func transactions() -> Array[Dictionary]:
	return _transactions.duplicate(true)
