extends SceneTree
## Headless smoke tests. Run from the project folder:
##   godot --headless --fixed-fps 60 --path . --script res://tests/run_smoke.gd
## Exit code 0 = all passed, 1 = failures.
##
## 1. Boots        — every script/scene under sim/, game/, tests/ loads.
## 2. Data         — roster + outfits validate (8 characters, known stats/skills/outfits).
## 3. Critical path— one match starts and ends with a winner at 8.
## 4. Soak + invariants — 1,000 seeded matches: no hang/crash, legal event order, scores,
##                    serve rotation, stamina/tension ranges.
## 5. Scene        — the 3D match scene plays a full AI-vs-AI match to the end.

const Roster = preload("res://sim/roster.gd")
const Team = preload("res://sim/team.gd")
const MatchSim = preload("res://sim/match_sim.gd")
const AiPolicy = preload("res://sim/ai_policy.gd")

const SOAK_MATCHES := 1000
const SCENE_FRAME_LIMIT := 60000

const NEXT_ALLOWED := {
	"serve": ["receive", "point"],
	"receive": ["decision", "decision_needed", "point"],
	"decision_needed": ["decision"],
	"decision": ["set", "attack"],
	"set": ["attack", "point"],
	"attack": ["receive", "point"],
	"point": ["serve"],
}
const POINT_RESULTS := ["fault", "fail", "error", "stuffed"]

var failures: PackedStringArray = []
var passed := 0
var roster
var scene_node: Node = null
var frames := 0
var scene_started_msec := 0


func _initialize() -> void:
	print("== Beach Volley smoke tests ==")
	roster = Roster.load_default()
	_run("1. boots: scripts and scenes load", _test_boot)
	_run("2. data: roster validates", _test_data)
	_run("3. critical path: a match reaches 8", _test_critical_path)
	_run("4. soak: %d matches, invariants hold" % SOAK_MATCHES, _test_soak)
	_start_scene_test()


func _process(_delta: float) -> bool:
	if scene_node == null:
		_finish()
		return false
	frames += 1
	if scene_node.is_finished():
		var errs: PackedStringArray = scene_node.sim.errors.duplicate()
		var s = scene_node.sim
		# every logged event except boosts and human decisions (handled via the panel) gets animated
		var expected: int = s.events.filter(_is_animated_event).size()
		if s.winner == -1:
			errs.append("no winner")
		if scene_node.played_events != expected:
			errs.append("animated %d events, sim logged %d" % [scene_node.played_events, expected])
		if scene_node.decisions_asked == 0:
			errs.append("player decision panel was never shown")
		if errs.is_empty():
			_pass("5. scene: full match in 3D scene, %d events animated, %d player decisions (%d frames, %d ms)"
				% [scene_node.played_events, scene_node.decisions_asked, frames, Time.get_ticks_msec() - scene_started_msec])
		else:
			_failure("5. scene", "; ".join(errs))
		scene_node.queue_free()
		scene_node = null
		return false
	if frames > SCENE_FRAME_LIMIT:
		_failure("5. scene", "match scene did not finish within %d frames" % SCENE_FRAME_LIMIT)
		scene_node.queue_free()
		scene_node = null
	return false


static func _is_animated_event(e: Dictionary) -> bool:
	return e["type"] != "boost" and e["type"] != "decision_needed" and not e.get("human", false)


# ---------------------------------------------------------------- tests

func _test_boot() -> PackedStringArray:
	var errs: PackedStringArray = []
	var count := 0
	for dir in ["res://sim", "res://game", "res://tests"]:
		for f in DirAccess.get_files_at(dir):
			var path: String = dir + "/" + f
			if f.ends_with(".gd"):
				var s = load(path)
				if s == null or not s.can_instantiate():
					errs.append("script failed to load: " + path)
				count += 1
			elif f.ends_with(".tscn"):
				var ps = load(path)
				if ps == null:
					errs.append("scene failed to load: " + path)
				else:
					var inst = ps.instantiate()
					if inst == null:
						errs.append("scene failed to instantiate: " + path)
					else:
						inst.free()
				count += 1
	if count < 8:
		errs.append("only %d scripts/scenes found — project layout wrong?" % count)
	return errs


func _test_data() -> PackedStringArray:
	return roster.validate()


func _test_critical_path() -> PackedStringArray:
	var errs: PackedStringArray = []
	var sim = _make_sim(12345, false)
	var last: Dictionary = sim.run_to_end()
	if not sim.errors.is_empty():
		errs.append_array(sim.errors)
	if sim.winner == -1:
		errs.append("no winner")
	elif sim.teams[sim.winner].score != MatchSim.POINTS_TO_WIN:
		errs.append("winner score %d != %d" % [sim.teams[sim.winner].score, MatchSim.POINTS_TO_WIN])
	if not last.get("match_over", false):
		errs.append("last event is not match_over: " + str(last))
	return errs


func _test_soak() -> PackedStringArray:
	var errs: PackedStringArray = []
	var t0 := Time.get_ticks_msec()
	var total_events := 0
	for i in SOAK_MATCHES:
		var human := i % 2 == 1   # half the matches exercise the human-decision path
		var sim = _make_sim(1000 + i, human)
		var match_errs := _play_and_check(sim)
		total_events += sim.events.size()
		for e in match_errs:
			errs.append("seed %d: %s" % [1000 + i, e])
		if errs.size() > 20:
			errs.append("… stopping after 20 errors")
			break
	print("   soak: %d matches, %d events, %d ms" % [SOAK_MATCHES, total_events, Time.get_ticks_msec() - t0])
	return errs


## Steps a match manually, checking ranges every step, then checks the event log.
func _play_and_check(sim) -> PackedStringArray:
	var errs: PackedStringArray = []
	var guard := 0
	while not sim.is_over():
		guard += 1
		if guard > MatchSim.MAX_EVENTS + 10:
			errs.append("hang: match did not end")
			return errs
		var ev: Dictionary = sim.step()
		if ev.get("type", "") == "decision_needed":
			var d: Dictionary = AiPolicy.decide(sim, sim.ball_team)
			# randomize the "human" choices to cover all branches
			d["attacker"] = sim.rng.randi() % 2
			d["style"] = "POW" if sim.rng.randf() < 0.5 else "TEC"
			d["target"] = sim.rng.randi() % 2
			if not sim.submit_decision(d):
				errs.append("valid decision rejected: " + str(d))
				return errs
			if sim.submit_decision(d):
				errs.append("decision accepted twice")
		for t in sim.teams:
			if t.tension < 0.0 or t.tension > t.TENSION_MAX:
				errs.append("tension out of range: %f" % t.tension)
			if t.boost_rallies < 0:
				errs.append("negative boost_rallies")
			for a in t.athletes:
				if a.stamina < 0.0 or a.stamina > a.max_stamina:
					errs.append("stamina out of range: %s %f" % [a.id, a.stamina])
		if not errs.is_empty():
			return errs
	errs.append_array(sim.errors)
	errs.append_array(_check_log(sim))
	return errs


func _check_log(sim) -> PackedStringArray:
	var errs: PackedStringArray = []
	var evs: Array = sim.events.filter(func(e): return e["type"] != "boost")
	if evs.is_empty():
		errs.append("empty event log")
		return errs
	if evs[0]["type"] != "serve":
		errs.append("first event is not a serve")
	# expected serve rotation, computed independently of the sim
	var serving: int = evs[0]["team"]
	var server := 0
	var next_server := [0, 0]
	next_server[serving] = 1
	var prev_score := [0, 0]
	for i in evs.size():
		var ev: Dictionary = evs[i]
		var t: String = ev["type"]
		if i + 1 < evs.size():
			var nt: String = evs[i + 1]["type"]
			if not NEXT_ALLOWED.get(t, []).has(nt):
				errs.append("illegal order %s -> %s at #%d" % [t, nt, i])
				return errs
			if nt == "point" and not POINT_RESULTS.has(ev.get("result", "")):
				errs.append("point after non-terminal %s result=%s" % [t, ev.get("result", "")])
			if nt == "point" and ev.get("point_to", -1) != evs[i + 1]["team"]:
				errs.append("point_to mismatch at #%d" % i)
		if t == "serve":
			if ev["team"] != serving or ev["athlete"] != server:
				errs.append("wrong server: got team %d slot %d, expected team %d slot %d (rally %d)"
					% [ev["team"], ev["athlete"], serving, server, ev["rally"]])
				return errs
		if t == "point":
			var w: int = ev["team"]
			var sc: Array = ev["score"]
			if sc[w] != prev_score[w] + 1 or sc[1 - w] != prev_score[1 - w]:
				errs.append("bad score step %s -> %s" % [str(prev_score), str(sc)])
			prev_score = sc.duplicate()
			if w != serving:
				serving = w
				server = next_server[w]
				next_server[w] = 1 - server
	var final: Array = sim.score()
	var w: int = sim.winner
	if w == -1:
		errs.append("no winner")
	elif final[w] != MatchSim.POINTS_TO_WIN or final[1 - w] >= MatchSim.POINTS_TO_WIN:
		errs.append("illegal final score " + str(final))
	if evs[-1]["type"] != "point" or not evs[-1].get("match_over", false):
		errs.append("log does not end with match_over point")
	return errs


# ---------------------------------------------------------------- scene test

func _start_scene_test() -> void:
	var ps = load("res://game/match.tscn")
	if ps == null:
		_failure("5. scene", "res://game/match.tscn missing")
		return
	scene_node = ps.instantiate()
	# Human team 0 with a short decision timer: exercises the decision panel + auto-choice path.
	scene_node.config = {"seed": 777, "human_team": 0, "speed": 60.0, "decision_time": 0.25, "smoke_test": true}
	root.add_child(scene_node)
	scene_started_msec = Time.get_ticks_msec()


# ---------------------------------------------------------------- helpers

func _make_sim(seed_value: int, human: bool):
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919
	var ids: Array = roster.order.duplicate()
	# deterministic shuffle
	for i in range(ids.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	var members := []
	for k in 4:
		var outs: Array = roster.outfits_for(ids[k])
		members.append(roster.make_athlete(ids[k], outs[rng.randi() % outs.size()]))
	var sim = MatchSim.new(Team.new(0, [members[0], members[1]]), Team.new(1, [members[2], members[3]]),
		seed_value, seed_value % 2)
	sim.human_teams = [human, false]
	return sim


func _run(name: String, fn: Callable) -> void:
	var errs: PackedStringArray = fn.call()
	if errs.is_empty():
		_pass(name)
	else:
		_failure(name, "\n      ".join(errs))


func _pass(name: String) -> void:
	passed += 1
	print("  PASS  " + name)


func _failure(name: String, msg: String) -> void:
	failures.append(name)
	print("  FAIL  %s\n      %s" % [name, msg])


func _finish() -> void:
	print("== %d passed, %d failed ==" % [passed, failures.size()])
	quit(0 if failures.is_empty() else 1)
