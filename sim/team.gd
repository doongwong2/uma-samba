extends RefCounted
## Two athletes, score, tension gauge and serve rotation. Pure logic.

const TENSION_MAX := 100.0
const BOOST_RALLIES := 3
const BOOST_MULT := 1.2
const BOOST_STAMINA_DRAIN := 1.5

var index: int = -1
var athletes: Array = []
var score: int = 0
var tension: float = 0.0
var boost_rallies: int = 0
## Slot that serves the next time this team wins the serve.
var next_server: int = 0


func _init(team_index: int, members: Array) -> void:
	index = team_index
	athletes = members
	for i in athletes.size():
		athletes[i].team_index = team_index
		athletes[i].slot = i


func buff() -> float:
	return BOOST_MULT if boost_rallies > 0 else 1.0


func stamina_drain() -> float:
	return BOOST_STAMINA_DRAIN if boost_rallies > 0 else 1.0


func add_tension(amount: float) -> void:
	if boost_rallies > 0:
		return  # the gauge does not refill while a boost is running
	tension = clampf(tension + amount, 0.0, TENSION_MAX)


func can_boost() -> bool:
	return tension >= TENSION_MAX and boost_rallies == 0


func activate_boost() -> bool:
	if not can_boost():
		return false
	tension = 0.0
	boost_rallies = BOOST_RALLIES
	return true
