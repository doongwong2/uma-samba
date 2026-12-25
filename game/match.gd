extends Node3D
## Mode A match scene: plays back MatchSim events on a placeholder 3D court (capsules) + HUD.
## The sim decides everything; this scene only animates and asks the player for decisions.

signal decision_made(d: Dictionary)

const Roster = preload("res://sim/roster.gd")
const Team = preload("res://sim/team.gd")
const MatchSim = preload("res://sim/match_sim.gd")
const AiPolicy = preload("res://sim/ai_policy.gd")
const Hud = preload("res://game/hud.gd")

const HALF_LEN := 8.0
const HALF_WID := 4.0
const NET_H := 2.24
const TEAM_NAMES := ["RED", "BLUE"]
const TEAM_COLORS := [Color(0.92, 0.32, 0.35), Color(0.28, 0.52, 0.96)]
const DECISION_TIME := 8.0
const REASON_TEXT := {
	"serve_fault": "serve fault", "ace": "ace", "kill": "kill", "set_error": "set error",
	"attack_error": "attack out", "block": "stuff block",
}

## Set before adding to the tree. All keys optional:
## { "teams": [[[char_id, outfit_id], [char_id, outfit_id]], [[..], [..]]],
##   "human_team": 0 or -1 (CPU vs CPU), "seed": int, "speed": float, "smoke_test": bool }
var config: Dictionary = {}
var sim
var roster
var speed: float = 1.0
var human_team: int = 0
var bodies := [[null, null], [null, null]]
var ball: MeshInstance3D
var hud
var decision_time: float = DECISION_TIME
var played_events: int = 0     # events animated (smoke test compares with the sim log)
var decisions_asked: int = 0
var _finished := false
var _decision_left := -1.0


func is_finished() -> bool:
	return _finished


func _ready() -> void:
	roster = Roster.load_default()
	speed = float(config.get("speed", 1.0))
	human_team = int(config.get("human_team", 0))
	decision_time = float(config.get("decision_time", DECISION_TIME))
	_setup_sim()
	_build_world()
	hud = Hud.new()
	add_child(hud)
	hud.setup(sim, human_team, TEAM_NAMES, TEAM_COLORS)
	hud.decision_chosen.connect(_on_decision_chosen)
	hud.boost_pressed.connect(_on_boost)
	hud.speed_changed.connect(func(v: float): speed = v)
	hud.menu_pressed.connect(func(): get_tree().change_scene_to_file("res://game/main.tscn"))
	hud.rematch_pressed.connect(_rematch)
	hud.refresh(sim)
	_run()


func _process(delta: float) -> void:
	if _decision_left > 0.0:
		_decision_left -= delta
		hud.set_countdown(_decision_left)
		if _decision_left <= 0.0:
			var d: Dictionary = AiPolicy.decide(sim, sim.ball_team)
			d["boost"] = false
			hud.say("Time's up — auto choice.")
			decision_made.emit(d)


# ---------------------------------------------------------------- setup

func _setup_sim() -> void:
	var seed_value := int(config.get("seed", randi()))
	var picks: Array = config.get("teams", [])
	if picks.size() != 2:
		picks = _random_picks(seed_value)
	var teams := []
	for t in 2:
		var members := []
		for s in 2:
			members.append(roster.make_athlete(picks[t][s][0], picks[t][s][1]))
		teams.append(Team.new(t, members))
	sim = MatchSim.new(teams[0], teams[1], seed_value, seed_value % 2)
	sim.human_teams = [human_team == 0, human_team == 1]


func _random_picks(seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var ids: Array = roster.order.duplicate()
	for i in range(ids.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	var picks := [[], []]
	for k in 4:
		var outs: Array = roster.outfits_for(ids[k])
		picks[k / 2].append([ids[k], outs[rng.randi() % outs.size()]])
	return picks


func _rematch() -> void:
	var m = load("res://game/match.tscn").instantiate()
	var cfg := config.duplicate(true)
	cfg["seed"] = randi()
	cfg["teams"] = []
	for t in 2:
		var row := []
		for a in sim.teams[t].athletes:
			row.append([a.id, a.outfit_id])
		cfg["teams"].append(row)
	m.config = cfg
	var tree := get_tree()
	tree.root.add_child(m)
	tree.current_scene = m
	queue_free()


# ---------------------------------------------------------------- main loop

func _run() -> void:
	await get_tree().process_frame
	hud.say("First to %d points wins!" % MatchSim.POINTS_TO_WIN)
	await _wait(1.2)
	while not sim.is_over():
		var ev: Dictionary = sim.step()
		if ev.is_empty():
			break
		if ev["type"] == "decision_needed":
			var d: Dictionary = await _ask_decision()
			sim.submit_decision(d)
			hud.refresh(sim)
			continue
		await _play(ev)
		if not is_inside_tree():
			return
		hud.refresh(sim)
	_finished = true
	if not sim.errors.is_empty():
		push_error("Match sim errors: %s" % str(sim.errors))
	var w: int = sim.winner
	var sc: Array = sim.score()
	hud.show_end("%s WINS  %d – %d" % [TEAM_NAMES[w], sc[w], sc[1 - w]] if w != -1 else "Match aborted",
		TEAM_COLORS[w] if w != -1 else Color.WHITE)


func _ask_decision() -> Dictionary:
	hud.show_decision(sim, sim.ball_team)
	decisions_asked += 1
	_decision_left = decision_time
	var d: Dictionary = await decision_made
	_decision_left = -1.0
	hud.hide_decision()
	return d


func _on_decision_chosen(d: Dictionary) -> void:
	if _decision_left > 0.0:
		_decision_left = -1.0
		decision_made.emit(d)


func _on_boost() -> void:
	if sim.request_boost(human_team):
		hud.show_banner("TENSION BOOST!", Color(1.0, 0.8, 0.2))
		hud.refresh(sim)


# ---------------------------------------------------------------- event playback

func _play(ev: Dictionary) -> void:
	played_events += 1
	match ev["type"]:
		"serve":
			await _play_serve(ev)
		"receive":
			await _play_receive(ev)
		"decision":
			await _play_decision(ev)
		"set":
			await _play_set(ev)
		"attack":
			await _play_attack(ev)
		"point":
			await _play_point(ev)


func _play_serve(ev: Dictionary) -> void:
	var t: int = ev["team"]
	var s: int = ev["athlete"]
	_reset_positions(0.3)
	var serve_pos := Vector3(_side(t) * (HALF_LEN + 0.8), 0, _home(t, s).z)
	await _move(t, s, serve_pos, 0.4)
	ball.visible = true
	ball.position = serve_pos + Vector3(0, 2.3, 0)
	hud.say("%s serves." % _nm(t, s))
	_skill_banner(t, s, ev)
	await _wait(0.3)
	if ev["result"] == "fault":
		await _arc(ball.position, Vector3(0, 1.0, serve_pos.z * 0.5), 1.5, 0.7)
		hud.say("Into the net — serve fault!")
		return
	var tgt: int = ev["target"]
	await _arc(ball.position, _chest(1 - t, tgt), 3.5, 1.1)


func _play_receive(ev: Dictionary) -> void:
	var t: int = ev["team"]
	var s: int = ev["athlete"]
	_skill_banner(t, s, ev)
	if ev["result"] == "fail":
		_hop(t, s, 0.15)
		var spot := _pos(t, s) + Vector3(_side(t) * 0.6, 0.12, 0.9)
		await _arc(ball.position, spot, 0.6, 0.45)
		hud.say("%s can't dig it!" % _nm(t, s))
		return
	_hop(t, s, 0.2)
	var set_spot := Vector3(_side(t) * 1.8, 0, 0)
	_move(t, 1 - s, set_spot, 0.8)
	var q: float = ev["quality"]
	hud.say("%s — %s pass." % [_nm(t, s), _quality_word(q)])
	await _arc(ball.position, set_spot + Vector3(0, 2.6, 0), 2.5, 0.9)


func _play_decision(ev: Dictionary) -> void:
	var t: int = ev["team"]
	if ev.get("boost", false):
		hud.show_banner("%s TENSION BOOST!" % TEAM_NAMES[t], Color(1.0, 0.8, 0.2))
	if ev.get("human", false):
		return
	hud.say("%s: %s → %s at %s" % [TEAM_NAMES[t], _nm(t, ev["attacker"]),
		"power spike" if ev["style"] == "POW" else "technique shot", _nm(1 - t, ev["target"])])
	await _wait(0.5)


func _play_set(ev: Dictionary) -> void:
	var t: int = ev["team"]
	var s: int = ev["athlete"]
	var a: int = ev["attacker"]
	var attack_spot := Vector3(_side(t) * 1.4, 0, _home(t, a).z * 0.6)
	_move(t, a, attack_spot, 0.7)
	if ev["result"] == "error":
		await _arc(ball.position, _pos(t, s) + Vector3(0.5, 0.12, 0.5), 1.0, 0.6)
		hud.say("%s mishandles the set!" % _nm(t, s))
		return
	hud.say("%s sets — %s." % [_nm(t, s), _quality_word(ev["quality"])])
	await _arc(ball.position, attack_spot + Vector3(-_side(t) * 0.4, 3.1, 0), 1.6, 0.8)


func _play_attack(ev: Dictionary) -> void:
	var t: int = ev["team"]
	var s: int = ev["athlete"]
	var opp := 1 - t
	var tgt: int = ev["target"]
	var pow_style: bool = ev["style"] == "POW"
	if ev.get("on_two", false):
		hud.say("%s attacks on two!" % _nm(t, s))
		await _move(t, s, Vector3(_side(t) * 1.4, 0, ball.position.z), 0.3)
	_skill_banner(t, s, ev)
	_hop(t, s, 0.9)
	await _wait(0.2)
	var from := ball.position
	match ev["result"]:
		"error":
			await _arc(from, Vector3(-_side(t) * (HALF_LEN + 2.5), 0.1, from.z * 1.6 + 1.0), 1.0, 0.6)
			hud.say("Out! %s's %s misses." % [_nm(t, s), "spike" if pow_style else "shot"])
		"stuffed":
			var b: int = ev["blocker"]
			await _move(opp, b, Vector3(-_side(t) * 0.5, 0, from.z), 0.15)
			_hop(opp, b, 0.8)
			await _arc(from, Vector3(_side(t) * 2.5, 0.1, from.z), 0.8, 0.5)
			hud.say("Stuff block by %s!" % _nm(opp, b))
		"soft_block":
			var b: int = ev["blocker"]
			await _move(opp, b, Vector3(-_side(t) * 0.5, 0, from.z), 0.15)
			_hop(opp, b, 0.8)
			await _arc(from, Vector3(0, NET_H + 0.4, from.z), 0.2, 0.25)
			hud.say("Touched by %s's block!" % _nm(opp, b))
			await _arc(ball.position, _chest(opp, tgt), 1.5, 0.7)
		_:
			hud.say("%s %s at %s!" % [_nm(t, s), "spikes" if pow_style else "places it", _nm(opp, tgt)])
			if pow_style:
				await _arc(from, _chest(opp, tgt), 0.3, 0.4)
			else:
				await _arc(from, _chest(opp, tgt), 2.0, 0.9)


func _play_point(ev: Dictionary) -> void:
	var w: int = ev["team"]
	var reason: String = REASON_TEXT.get(ev["reason"], ev["reason"])
	hud.show_banner("+1 %s  (%s)" % [TEAM_NAMES[w], reason], TEAM_COLORS[w])
	await _wait(1.0)
	ball.visible = false
	if ev.get("match_over", false):
		hud.say("Match point converted!")
		return
	_reset_positions(0.5)
	await _wait(0.5)


func _skill_banner(t: int, s: int, ev: Dictionary) -> void:
	var sk: String = ev.get("skill", "")
	if sk != "":
		hud.show_banner("%s — %s!" % [_nm(t, s), sk], sim.teams[t].athletes[s].color.lightened(0.2))


# ---------------------------------------------------------------- animation helpers

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds / speed).timeout


func _arc(from: Vector3, to: Vector3, peak: float, dur: float) -> void:
	var tw := create_tween()
	tw.tween_method(func(k: float): ball.position = from.lerp(to, k) + Vector3(0, sin(k * PI) * peak, 0),
		0.0, 1.0, dur / speed)
	await tw.finished


func _move(t: int, s: int, to: Vector3, dur: float) -> void:
	var tw := create_tween()
	tw.tween_property(bodies[t][s], "position", to, dur / speed)
	await tw.finished


func _hop(t: int, s: int, height: float) -> void:
	var body: Node3D = bodies[t][s].get_child(0)
	var tw := create_tween()
	tw.tween_property(body, "position:y", 0.83 + height, 0.18 / speed).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "position:y", 0.83, 0.22 / speed).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _reset_positions(dur: float) -> void:
	for t in 2:
		for s in 2:
			_move(t, s, _home(t, s), dur)


func _side(t: int) -> float:
	return -1.0 if t == 0 else 1.0


func _home(t: int, s: int) -> Vector3:
	return Vector3(_side(t) * 5.0, 0, -2.0 if s == 0 else 2.0)


func _pos(t: int, s: int) -> Vector3:
	return bodies[t][s].position


func _chest(t: int, s: int) -> Vector3:
	return _pos(t, s) + Vector3(0, 0.95, 0)


func _nm(t: int, s: int) -> String:
	return sim.teams[t].athletes[s].display_name


func _quality_word(q: float) -> String:
	if q >= 1.0:
		return "perfect"
	if q >= 0.8:
		return "good"
	if q >= 0.6:
		return "shaky"
	return "desperate"


# ---------------------------------------------------------------- world building

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.25, 0.5, 0.9)
	sky_mat.sky_horizon_color = Color(0.7, 0.85, 1.0)
	sky_mat.ground_horizon_color = Color(0.2, 0.5, 0.7)
	sky_mat.ground_bottom_color = Color(0.08, 0.3, 0.5)
	sky.sky_material = sky_mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.shadow_enabled = true
	sun.light_energy = 0.85
	add_child(sun)

	_box(Vector3(400, 0.2, 40), Vector3(0, -0.1, 5), Color(0.86, 0.76, 0.55))      # sand
	_box(Vector3(400, 0.1, 300), Vector3(0, -0.35, -165), Color(0.1, 0.4, 0.65))   # sea
	var line_c := Color(0.15, 0.3, 0.85)
	for z in [-HALF_WID, HALF_WID]:
		_box(Vector3(HALF_LEN * 2.0, 0.02, 0.08), Vector3(0, 0.01, z), line_c)
	for x in [-HALF_LEN, HALF_LEN]:
		_box(Vector3(0.08, 0.02, HALF_WID * 2.0), Vector3(x, 0.01, 0), line_c)
	for z in [-HALF_WID - 0.6, HALF_WID + 0.6]:
		_box(Vector3(0.1, NET_H + 0.1, 0.1), Vector3(0, (NET_H + 0.1) / 2.0, z), Color(0.35, 0.35, 0.38))
	_box(Vector3(0.03, 1.0, HALF_WID * 2.0 + 1.2), Vector3(0, NET_H - 0.5, 0), Color(0.08, 0.08, 0.1, 0.55))
	_box(Vector3(0.05, 0.07, HALF_WID * 2.0 + 1.2), Vector3(0, NET_H, 0), Color.WHITE)

	for t in 2:
		for s in 2:
			bodies[t][s] = _make_body(t, s)

	ball = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.12
	sphere.height = 0.24
	ball.mesh = sphere
	ball.material_override = _mat(Color(1.0, 0.85, 0.2))
	ball.visible = false
	add_child(ball)

	var cam := Camera3D.new()
	cam.fov = 48.0
	add_child(cam)
	# Broadcast view, slightly off-centre so the net reads as a band rather than a line.
	cam.look_at_from_position(Vector3(-3.5, 8.5, 16.5), Vector3(0, 0.6, 0.0))
	cam.current = true


## Placeholder athlete: capsule in the character's colour + team-coloured ring + name tag.
## Swap this for the real character model later (M3).
func _make_body(t: int, s: int) -> Node3D:
	var a = sim.teams[t].athletes[s]
	var root := Node3D.new()
	root.position = _home(t, s)
	add_child(root)
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.28
	cap.height = 1.66
	body.mesh = cap
	body.position.y = 0.83
	body.material_override = _mat(a.color)
	root.add_child(body)   # child 0 is the hop target
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.38
	torus.outer_radius = 0.5
	ring.mesh = torus
	ring.position.y = 0.03
	ring.material_override = _mat(TEAM_COLORS[t])
	root.add_child(ring)
	var tag := Label3D.new()
	tag.text = a.display_name
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 2.05
	tag.font_size = 64
	tag.pixel_size = 0.006
	tag.outline_size = 14
	tag.modulate = TEAM_COLORS[t].lightened(0.35)
	tag.no_depth_test = true
	root.add_child(tag)
	return root


func _box(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.position = pos
	m.material_override = _mat(color)
	add_child(m)
	return m


func _mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat
