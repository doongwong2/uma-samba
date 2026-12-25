extends RefCounted
## Runtime state of one player on court (stats incl. outfit, stamina, skill cooldown).
## Pure logic — no Nodes.

const STATS := ["POW", "TEC", "STM", "SPD"]

var id: String = ""
var display_name: String = ""
var color: Color = Color.WHITE
var outfit_id: String = ""
var team_index: int = -1
var slot: int = -1
var base: Dictionary = {}      # stat -> float (character + outfit bonus)
var skill: Dictionary = {}
var max_stamina: float = 100.0
var stamina: float = 100.0
var skill_cooldown: int = 0


func _init(character: Dictionary, outfit: Dictionary) -> void:
	id = character["id"]
	display_name = character["name"]
	color = Color.from_string(character.get("color", "#ffffff"), Color.WHITE)
	outfit_id = outfit["id"]
	skill = character.get("skill", {})
	var bonus: Dictionary = outfit.get("bonus", {})
	for s in STATS:
		base[s] = float(character["stats"][s]) + float(bonus.get(s, 0))
	max_stamina = 60.0 + float(base["STM"]) * 0.6
	stamina = max_stamina


func stamina_ratio() -> float:
	return clampf(stamina / max_stamina, 0.0, 1.0)


## Effective stat: base × stamina factor × buff.
func eff(stat: String, buff: float = 1.0) -> float:
	return float(base[stat]) * (0.6 + 0.4 * stamina_ratio()) * buff


func spend(amount: float) -> void:
	stamina = clampf(stamina - amount, 0.0, max_stamina)


func restore(amount: float) -> void:
	stamina = clampf(stamina + amount, 0.0, max_stamina)
