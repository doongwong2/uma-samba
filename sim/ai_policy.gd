extends RefCounted
## Heuristic decisions for the CPU team (and auto-choice when the player times out).
## Uses the sim's RNG so whole matches stay deterministic for a seed.

const ON_TWO_MULT := 0.85
const TEC_STRENGTH_MULT := 0.92


## Expected attack-vs-defence ratio for one option (higher is better for the attacker).
static func option_score(sim, team_idx: int, attacker: int, style: String, target: int) -> float:
	var team = sim.teams[team_idx]
	var opp = sim.teams[1 - team_idx]
	var a = team.athletes[attacker]
	var d = opp.athletes[target]
	var on_two: bool = attacker != sim.receiver_slot
	var setq: float = sim.pass_quality * (ON_TWO_MULT if on_two else 0.95)
	var atk: float
	var def: float
	if style == "POW":
		atk = a.eff("POW", team.buff())
		def = 0.7 * d.eff("POW", opp.buff()) + 0.3 * d.eff("SPD", opp.buff())
	else:
		atk = a.eff("TEC", team.buff()) * TEC_STRENGTH_MULT
		def = 0.7 * d.eff("TEC", opp.buff()) + 0.3 * d.eff("SPD", opp.buff())
	atk *= 0.55 + 0.45 * setq
	var score := atk / maxf(def, 1.0)
	if style == "POW":
		score *= 0.97 if on_two else 0.93   # block risk
	return score


static func decide(sim, team_idx: int, noise: float = 0.12) -> Dictionary:
	var best := {}
	var best_score := -INF
	for attacker in [0, 1]:
		for style in ["POW", "TEC"]:
			for target in [0, 1]:
				var s := option_score(sim, team_idx, attacker, style, target)
				s *= 1.0 + sim.rng.randf_range(-noise, noise)
				if s > best_score:
					best_score = s
					best = {"attacker": attacker, "style": style, "target": target}
	best["boost"] = sim.teams[team_idx].can_boost()
	return best


## Serve at the opponent with the weaker serve-receive (TEC + SPD), with some noise.
static func serve_target(sim, serving_team: int, noise: float = 0.1) -> int:
	var opp = sim.teams[1 - serving_team]
	var best := 0
	var best_def := INF
	for slot in [0, 1]:
		var d = opp.athletes[slot]
		var def: float = (0.7 * d.eff("TEC", opp.buff()) + 0.3 * d.eff("SPD", opp.buff()))
		def *= 1.0 + sim.rng.randf_range(-noise, noise)
		if def < best_def:
			best_def = def
			best = slot
	return best
