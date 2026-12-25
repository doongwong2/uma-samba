extends RefCounted
## Touch-by-touch 2v2 beach volleyball simulation (Mode A).
##
## Pure logic (no Nodes): deterministic for a given seed + decisions, so it runs headless in
## tests and can be reused by Modes C/B. Call step() repeatedly; each call returns one event
## Dictionary. When a human-controlled team must choose an attack, step() returns a
## "decision_needed" event and waits until submit_decision() is called.
##
## Event types: serve, receive, decision, set, attack, point, decision_needed, boost.

const AiPolicy = preload("res://sim/ai_policy.gd")

enum Phase { SERVE, RECEIVE, DECIDE, SET, ATTACK, POINT, MATCH_OVER }

const POINTS_TO_WIN := 8
const MAX_EVENTS := 20000
const MAX_TOUCHES_PER_RALLY := 300

## Every balance number in one place. Copy & tweak via `tuning` for experiments.
const DEFAULT_TUNING := {
	"serve_fault": 0.04,
	"serve_strength_mult": 0.78,
	"fail_r0": 0.8,            # defence/strength ratio where a receive fails 50% of the time
	"fail_k": 7.0,             # steepness of the logistic fail curve
	"set_error": 0.02,
	"on_two_mult": 0.85,       # set quality multiplier when attacking on two
	"on_two_block_mult": 0.5,
	"tec_strength_mult": 0.92,
	"pow_error_base": 0.05,
	"pow_error_bad_set": 0.15, # extra error per missing set quality below 0.9
	"tec_error": 0.03,
	"block_base": 0.10,
	"block_min": 0.03,
	"block_max": 0.25,
	"block_stuff_share": 0.5,
	"soft_block_mult": 0.6,
	"stamina_serve": 1.0,
	"stamina_receive": 2.0,
	"stamina_set": 1.0,
	"stamina_pow": 4.0,
	"stamina_tec": 2.0,
	"stamina_block": 2.0,
	"stamina_regen": 2.0,      # per player after each rally
	"tension_good_touch": 6.0,
	"tension_attack": 4.0,
	"tension_point": 10.0,
}

var tuning: Dictionary = DEFAULT_TUNING.duplicate()
var rng := RandomNumberGenerator.new()
var teams: Array = []
var human_teams: Array = [false, false]

var phase: int = Phase.SERVE
var serving_team: int = 0
var current_server: int = 0
var winner: int = -1
var rally: int = 1
var rally_touches: int = 0
var event_count: int = 0
var events: Array = []
var errors: PackedStringArray = []
var keep_log: bool = true

# Ball / rally state
var ball_team: int = -1        # team that must play the ball next
var ball_target: int = -1      # slot on ball_team the ball is aimed at
var ball_style: String = ""    # SERVE / POW / TEC
var ball_strength: float = 0.0
var receiver_slot: int = -1
var pass_quality: float = 0.0
var set_quality: float = 0.0
var decision: Dictionary = {}
var pending_decision: bool = false
var pending_point: Dictionary = {}


func _init(team_a, team_b, seed_value: int, first_server_team: int = 0) -> void:
	teams = [team_a, team_b]
	rng.seed = seed_value
	serving_team = first_server_team
	current_server = 0
	teams[first_server_team].next_server = 1
	teams[1 - first_server_team].next_server = 0


# ---------------------------------------------------------------- public API

func is_over() -> bool:
	return phase == Phase.MATCH_OVER


func score() -> Array:
	return [teams[0].score, teams[1].score]


func needs_decision() -> bool:
	return pending_decision


func submit_decision(d: Dictionary) -> bool:
	if not pending_decision or not _valid_decision(d):
		return false
	if d.get("boost", false):
		request_boost(ball_team)
	decision = d.duplicate()
	pending_decision = false
	_log({"type": "decision", "team": ball_team, "attacker": d["attacker"], "style": d["style"],
		"target": d["target"], "human": true})
	phase = Phase.SET
	return true


## Activate the team's tension boost (any time the gauge is full). Returns true if it fired.
func request_boost(team_idx: int) -> bool:
	if is_over() or not teams[team_idx].activate_boost():
		return false
	_log({"type": "boost", "team": team_idx})
	return true


## Advance one touch. Returns the event, or {} once the match is over.
func step() -> Dictionary:
	if phase == Phase.MATCH_OVER:
		return {}
	if pending_decision:
		return {"type": "decision_needed", "team": ball_team, "repeat": true}
	event_count += 1
	if event_count > MAX_EVENTS:
		_fail("event watchdog tripped (%d events)" % event_count)
		return {}
	if rally_touches > MAX_TOUCHES_PER_RALLY:
		_fail("rally watchdog tripped (%d touches)" % rally_touches)
		return {}
	match phase:
		Phase.SERVE:
			return _do_serve()
		Phase.RECEIVE:
			return _do_receive()
		Phase.DECIDE:
			return _do_decide()
		Phase.SET:
			return _do_set()
		Phase.ATTACK:
			return _do_attack()
		Phase.POINT:
			return _do_point()
	_fail("unknown phase %d" % phase)
	return {}


## Play the whole match with AI on both sides. Returns the final event.
func run_to_end() -> Dictionary:
	var last := {}
	while not is_over() and errors.is_empty():
		var ev := step()
		if ev.get("type", "") == "decision_needed":
			submit_decision(AiPolicy.decide(self, ball_team))
			continue
		if not ev.is_empty():
			last = ev
	return last


# ---------------------------------------------------------------- phases

func _do_serve() -> Dictionary:
	var team = teams[serving_team]
	var server = team.athletes[current_server]
	var opp := 1 - serving_team
	var target := AiPolicy.serve_target(self, serving_team)
	rally_touches += 1
	server.spend(tuning.stamina_serve * team.stamina_drain())
	var ev := {"type": "serve", "team": serving_team, "athlete": current_server, "target": target}
	if rng.randf() < tuning.serve_fault:
		ev["result"] = "fault"
		return _end_with_point(ev, opp, "serve_fault")
	var skill := _try_skill(server, "serve", team)
	var strength: float = server.eff("POW", team.buff()) * tuning.serve_strength_mult \
		* rng.randf_range(0.85, 1.15) * float(skill.get("strength_mult", 1.0))
	ev["strength"] = strength
	ev["skill"] = skill.get("name", "")
	ev["result"] = "in_play"
	_send_ball(opp, target, "SERVE", strength)
	return _log(ev)


func _do_receive() -> Dictionary:
	var team = teams[ball_team]
	var defender = team.athletes[ball_target]
	var dstat := "POW" if ball_style == "POW" else "TEC"
	rally_touches += 1
	var skill := _try_skill(defender, "receive", team)
	var rq: float = (0.7 * defender.eff(dstat, team.buff()) + 0.3 * defender.eff("SPD", team.buff())) \
		* rng.randf_range(0.85, 1.15) * float(skill.get("quality_mult", 1.0))
	defender.spend(tuning.stamina_receive * team.stamina_drain())
	var ratio := rq / maxf(ball_strength, 1.0)
	var p_fail := 1.0 / (1.0 + exp(tuning.fail_k * (ratio - tuning.fail_r0)))
	var ev := {"type": "receive", "team": ball_team, "athlete": ball_target, "incoming": ball_style,
		"ratio": ratio, "skill": skill.get("name", "")}
	if rng.randf() < p_fail:
		ev["result"] = "fail"
		return _end_with_point(ev, 1 - ball_team, "ace" if ball_style == "SERVE" else "kill")
	pass_quality = clampf(ratio * rng.randf_range(0.85, 1.05), 0.3, 1.2)
	receiver_slot = ball_target
	if ratio >= 1.0:
		team.add_tension(tuning.tension_good_touch)
	ev["result"] = "ok"
	ev["quality"] = pass_quality
	phase = Phase.DECIDE
	return _log(ev)


func _do_decide() -> Dictionary:
	if human_teams[ball_team]:
		pending_decision = true
		return _log({"type": "decision_needed", "team": ball_team, "receiver": receiver_slot})
	var d := AiPolicy.decide(self, ball_team)
	var boosted := false
	if d.get("boost", false):
		boosted = request_boost(ball_team)
	decision = d
	phase = Phase.SET
	return _log({"type": "decision", "team": ball_team, "attacker": d["attacker"], "style": d["style"],
		"target": d["target"], "boost": boosted, "human": false})


func _do_set() -> Dictionary:
	var team = teams[ball_team]
	var attacker_slot: int = decision["attacker"]
	if attacker_slot != receiver_slot:
		# Attack on two: the partner plays the receive straight over — no set touch.
		set_quality = pass_quality * tuning.on_two_mult
		phase = Phase.ATTACK
		return _do_attack()
	var setter_slot := 1 - attacker_slot
	var setter = team.athletes[setter_slot]
	rally_touches += 1
	setter.spend(tuning.stamina_set * team.stamina_drain())
	var ev := {"type": "set", "team": ball_team, "athlete": setter_slot, "attacker": attacker_slot}
	if rng.randf() < tuning.set_error:
		ev["result"] = "error"
		return _end_with_point(ev, 1 - ball_team, "set_error")
	set_quality = clampf(pass_quality * (0.65 + 0.35 * setter.eff("TEC", team.buff()) / 75.0)
		* rng.randf_range(0.9, 1.1), 0.2, 1.25)
	ev["result"] = "ok"
	ev["quality"] = set_quality
	phase = Phase.ATTACK
	return _log(ev)


func _do_attack() -> Dictionary:
	var team = teams[ball_team]
	var opp_idx := 1 - ball_team
	var opp = teams[opp_idx]
	var attacker_slot: int = decision["attacker"]
	var attacker = team.athletes[attacker_slot]
	var style: String = decision["style"]
	var target_slot: int = decision["target"]
	var on_two := attacker_slot != receiver_slot
	rally_touches += 1
	attacker.spend((tuning.stamina_pow if style == "POW" else tuning.stamina_tec) * team.stamina_drain())
	var skill := _try_skill(attacker, "attack_pow" if style == "POW" else "attack_tec", team)
	var base: float = attacker.eff("POW", team.buff()) if style == "POW" \
		else attacker.eff("TEC", team.buff()) * tuning.tec_strength_mult
	var strength: float = base * (0.55 + 0.45 * set_quality) * rng.randf_range(0.85, 1.15) \
		* float(skill.get("strength_mult", 1.0))
	team.add_tension(tuning.tension_attack)
	var ev := {"type": "attack", "team": ball_team, "athlete": attacker_slot, "style": style,
		"target": target_slot, "on_two": on_two, "strength": strength, "skill": skill.get("name", "")}
	var err: float = tuning.tec_error
	if style == "POW":
		err = tuning.pow_error_base + maxf(0.0, 0.9 - set_quality) * tuning.pow_error_bad_set
	if rng.randf() < err:
		ev["result"] = "error"
		return _end_with_point(ev, opp_idx, "attack_error")
	if style == "POW" and not skill.get("ignore_block", false):
		var blocker_slot := 1 - target_slot
		var blocker = opp.athletes[blocker_slot]
		blocker.spend(tuning.stamina_block * opp.stamina_drain())
		var bp := clampf(tuning.block_base * blocker.eff("POW", opp.buff()) / maxf(strength, 1.0),
			tuning.block_min, tuning.block_max)
		if on_two:
			bp *= tuning.on_two_block_mult
		if rng.randf() < bp:
			ev["blocker"] = blocker_slot
			if rng.randf() < tuning.block_stuff_share:
				ev["result"] = "stuffed"
				return _end_with_point(ev, opp_idx, "block")
			strength *= tuning.soft_block_mult
			ev["result"] = "soft_block"
			ev["strength"] = strength
	if not ev.has("result"):
		ev["result"] = "in_play"
	_send_ball(opp_idx, target_slot, style, strength)
	return _log(ev)


func _do_point() -> Dictionary:
	var w: int = pending_point["team"]
	var reason: String = pending_point["reason"]
	pending_point = {}
	var wt = teams[w]
	wt.score += 1
	wt.add_tension(tuning.tension_point)
	for t in teams:
		if t.boost_rallies > 0:
			t.boost_rallies -= 1
		for a in t.athletes:
			a.skill_cooldown = maxi(0, a.skill_cooldown - 1)
			a.restore(tuning.stamina_regen)
	var ev := {"type": "point", "team": w, "reason": reason}
	if wt.score >= POINTS_TO_WIN:
		winner = w
		phase = Phase.MATCH_OVER
		ev["match_over"] = true
		ev["winner"] = w
		return _log(ev)
	# Serve rotation: side-out hands the serve to the other team's next server.
	if w != serving_team:
		serving_team = w
		current_server = wt.next_server
		wt.next_server = 1 - current_server
	ev["next_server_team"] = serving_team
	ev["next_server"] = current_server
	rally += 1
	rally_touches = 0
	receiver_slot = -1
	ball_team = -1
	phase = Phase.SERVE
	return _log(ev)


# ---------------------------------------------------------------- helpers

func _send_ball(team_idx: int, target: int, style: String, strength: float) -> void:
	ball_team = team_idx
	ball_target = target
	ball_style = style
	ball_strength = strength
	phase = Phase.RECEIVE


func _end_with_point(ev: Dictionary, point_team: int, reason: String) -> Dictionary:
	pending_point = {"team": point_team, "reason": reason}
	ev["point_to"] = point_team
	phase = Phase.POINT
	return _log(ev)


func _try_skill(athlete, trigger: String, team) -> Dictionary:
	var s: Dictionary = athlete.skill
	if s.is_empty() or athlete.skill_cooldown > 0:
		return {}
	var trig: String = s.get("trigger", "")
	var matches := trig == trigger or (trig == "attack_any" and trigger.begins_with("attack_"))
	if not matches or not _condition_ok(s.get("condition", ""), athlete, team):
		return {}
	if rng.randf() >= float(s.get("chance", 1.0)):
		return {}
	athlete.skill_cooldown = int(s.get("cooldown", 2))
	athlete.spend(float(s.get("stamina_cost", 0)))
	var eff: Dictionary = s.get("effect", {}).duplicate()
	if eff.has("random_mult"):
		var r: Array = eff["random_mult"]
		eff["strength_mult"] = rng.randf_range(float(r[0]), float(r[1]))
	if eff.has("stamina_restore"):
		athlete.restore(float(eff["stamina_restore"]))
	eff["name"] = s.get("name", "")
	return eff


func _condition_ok(cond: String, athlete, team) -> bool:
	var opp = teams[1 - team.index]
	match cond:
		"":
			return true
		"not_ahead":
			return team.score <= opp.score
		"ahead":
			return team.score > opp.score
		"low_stamina":
			return athlete.stamina_ratio() < 0.4
	return false


func _valid_decision(d: Dictionary) -> bool:
	return d.has("attacker") and d.has("style") and d.has("target") \
		and [0, 1].has(int(d["attacker"])) and [0, 1].has(int(d["target"])) \
		and ["POW", "TEC"].has(d["style"])


func _log(ev: Dictionary) -> Dictionary:
	ev["rally"] = rally
	ev["score"] = score()
	if keep_log:
		events.append(ev)
	return ev


func _fail(msg: String) -> void:
	errors.append(msg)
	phase = Phase.MATCH_OVER
