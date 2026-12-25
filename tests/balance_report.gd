extends SceneTree
## Balance report (not a test): plays many random AI-vs-AI matches and prints stats.
##   godot --headless --path . --script res://tests/balance_report.gd
## Edit MATCHES or sim.tuning below to experiment.

const Roster = preload("res://sim/roster.gd")
const Team = preload("res://sim/team.gd")
const MatchSim = preload("res://sim/match_sim.gd")

const MATCHES := 4000


func _initialize() -> void:
	var roster = Roster.load_default()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var played := {}
	var won := {}
	var skill_fires := {}
	for id in roster.order:
		played[id] = 0
		won[id] = 0
		skill_fires[id] = 0
	var reasons := {}
	var styles := {"POW": [0, 0], "TEC": [0, 0]}   # [attacks, kills]
	var total_rallies := 0
	var total_touches := 0
	var total_events := 0
	var margin_sum := 0
	for m in MATCHES:
		var ids: Array = roster.order.duplicate()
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
			rng.randi(), m % 2)
		sim.run_to_end()
		total_events += sim.events.size()
		total_rallies += sim.rally
		margin_sum += absi(sim.teams[0].score - sim.teams[1].score)
		for k in 4:
			played[ids[k]] += 1
			if (k < 2 and sim.winner == 0) or (k >= 2 and sim.winner == 1):
				won[ids[k]] += 1
		var last_attack := {}
		for ev in sim.events:
			match ev["type"]:
				"point":
					reasons[ev["reason"]] = reasons.get(ev["reason"], 0) + 1
					if ev["reason"] == "kill" and not last_attack.is_empty():
						styles[last_attack["style"]][1] += 1
				"attack":
					styles[ev["style"]][0] += 1
					last_attack = ev
			if ev["type"] in ["serve", "receive", "set", "attack"]:
				total_touches += 1
			if ev.get("skill", "") != "":
				var tm = sim.teams[ev["team"]]
				skill_fires[tm.athletes[ev["athlete"]].id] += 1
	print("== Balance report: %d matches ==" % MATCHES)
	print("avg rallies/match %.1f | avg touches/rally %.1f | avg events/match %.0f | avg margin %.2f"
		% [float(total_rallies) / MATCHES, float(total_touches) / total_rallies,
		float(total_events) / MATCHES, float(margin_sum) / MATCHES])
	print("\nwin rate by character:")
	for id in roster.order:
		print("  %-16s %5.1f%%   skill fires/match %.2f" % [roster.characters[id]["name"],
			100.0 * won[id] / maxi(played[id], 1), float(skill_fires[id]) / maxi(played[id], 1)])
	print("\npoint reasons:")
	var total_points := 0
	for r in reasons:
		total_points += reasons[r]
	for r in reasons:
		print("  %-14s %5.1f%%" % [r, 100.0 * reasons[r] / total_points])
	print("\nattack styles (share of attacks, kill rate):")
	var total_attacks: int = styles["POW"][0] + styles["TEC"][0]
	for s in styles:
		print("  %s  %5.1f%% of attacks, kill rate %5.1f%%" % [s, 100.0 * styles[s][0] / maxi(total_attacks, 1),
			100.0 * styles[s][1] / maxi(styles[s][0], 1)])
	quit(0)
