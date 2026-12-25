extends CanvasLayer
## Match HUD built in code: score, stamina/tension bars, commentary, banner,
## Mode A decision panel (spiker / style / target), speed buttons, end panel.
## All player-facing strings are English for now (kept in this file + match.gd).

signal decision_chosen(d: Dictionary)
signal boost_pressed
signal speed_changed(v: float)
signal menu_pressed
signal rematch_pressed

const AiPolicy = preload("res://sim/ai_policy.gd")

var sim
var human_team: int = -1
var team_names: Array = []
var team_colors: Array = []

var _root: Control
var _score_labels: Array = []
var _panels: Array = []          # per team: {names:[Label,Label], stamina:[Bar,Bar], tension:Bar, boost:Button}
var _commentary: Label
var _banner: Label
var _banner_tween: Tween
var _decision_panel: PanelContainer
var _spiker_btns: Array = []
var _style_btns: Array = []
var _target_btns: Array = []
var _countdown: Label
var _edge: Label
var _end_panel: PanelContainer
var _end_label: Label
var _sel := {"attacker": 0, "style": "POW", "target": 0}
var _decision_team: int = -1


func setup(p_sim, p_human_team: int, names: Array, colors: Array) -> void:
	sim = p_sim
	human_team = p_human_team
	team_names = names
	team_colors = colors
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_score()
	for t in 2:
		_build_team_panel(t)
	_build_commentary()
	_build_banner()
	_build_decision_panel()
	_build_speed_buttons()
	_build_end_panel()


# ---------------------------------------------------------------- public

func refresh(p_sim) -> void:
	sim = p_sim
	var sc: Array = sim.score()
	for t in 2:
		_score_labels[t].text = str(sc[t])
		var team = sim.teams[t]
		var p: Dictionary = _panels[t]
		for s in 2:
			var a = team.athletes[s]
			p["stamina"][s].value = a.stamina_ratio() * 100.0
			var ready := " ★" if a.skill_cooldown == 0 else ""
			p["names"][s].text = "%s%s" % [a.display_name, ready]
			p["names"][s].tooltip_text = "%s: %s" % [a.skill.get("name", ""), _skill_desc(a.skill)]
		p["tension"].value = team.tension
		var tl: Label = p["tension_label"]
		tl.text = "BOOST ×%d rallies" % team.boost_rallies if team.boost_rallies > 0 else "Tension"
		var b: Button = p["boost"]
		if b:
			b.disabled = not team.can_boost()


func say(text: String) -> void:
	_commentary.text = text


func show_banner(text: String, color: Color = Color.WHITE) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner.modulate.a = 1.0
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_interval(1.1)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.4)


func set_countdown(seconds: float) -> void:
	_countdown.text = "%ds" % int(ceil(maxf(seconds, 0.0)))


func show_decision(p_sim, team: int) -> void:
	sim = p_sim
	_decision_team = team
	var mine = sim.teams[team]
	var opp = sim.teams[1 - team]
	var r: int = sim.receiver_slot
	for s in 2:
		var tag := "  (3-touch)" if s == r else "  (on two)"
		_spiker_btns[s].text = mine.athletes[s].display_name + tag
		_target_btns[s].text = opp.athletes[s].display_name
	# Pre-select the best-looking option (no randomness — keeps the sim deterministic).
	var best := {}
	var best_score := -INF
	for a in [0, 1]:
		for st in ["POW", "TEC"]:
			for tg in [0, 1]:
				var sc := AiPolicy.option_score(sim, team, a, st, tg)
				if sc > best_score:
					best_score = sc
					best = {"attacker": a, "style": st, "target": tg}
	_spiker_btns[best["attacker"]].button_pressed = true
	_style_btns[0 if best["style"] == "POW" else 1].button_pressed = true
	_target_btns[best["target"]].button_pressed = true
	_sel = best.duplicate()
	_update_edge()
	_decision_panel.visible = true


func hide_decision() -> void:
	_decision_panel.visible = false


func show_end(text: String, color: Color) -> void:
	_end_label.text = text
	_end_label.add_theme_color_override("font_color", color)
	_end_panel.visible = true
	hide_decision()


# ---------------------------------------------------------------- building

func _label(text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	return l


func _bar(color: Color, width: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(width, 10)
	b.max_value = 100.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _build_score() -> void:
	var box := HBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	box.position.y = 8
	box.add_theme_constant_override("separation", 18)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	for t in 2:
		if t == 1:
			box.add_child(_label("–", 44))
		var name_l := _label(team_names[t], 26, team_colors[t].lightened(0.2))
		var score_l := _label("0", 48)
		if t == 0:
			box.add_child(name_l)
			box.add_child(score_l)
		else:
			box.add_child(score_l)
			box.add_child(name_l)
		_score_labels.append(score_l)


func _build_team_panel(t: int) -> void:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.35)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT if t == 0 else Control.PRESET_TOP_RIGHT)
	panel.position = Vector2(10, 10) if t == 0 else Vector2(_root.size.x - 230, 10)
	panel.grow_horizontal = Control.GROW_DIRECTION_END if t == 0 else Control.GROW_DIRECTION_BEGIN
	panel.custom_minimum_size = Vector2(220, 0)
	_root.add_child(panel)
	if t == 1:
		panel.anchor_left = 1.0
		panel.anchor_right = 1.0
		panel.offset_left = -230
		panel.offset_right = -10
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	panel.add_child(v)
	var title: String = str(team_names[t]) + ("  (YOU)" if t == human_team else "  (CPU)")
	v.add_child(_label(title, 18, team_colors[t].lightened(0.3)))
	var names := []
	var bars := []
	for s in 2:
		var nl := _label("", 16)
		nl.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(nl)
		var sb := _bar(Color(0.35, 0.85, 0.45), 200)
		v.add_child(sb)
		names.append(nl)
		bars.append(sb)
	var tl := _label("Tension", 14, Color(1.0, 0.85, 0.4))
	v.add_child(tl)
	var tb := _bar(Color(1.0, 0.75, 0.2), 200)
	v.add_child(tb)
	var boost: Button = null
	if t == human_team:
		boost = Button.new()
		boost.text = "TENSION BOOST"
		boost.disabled = true
		boost.pressed.connect(func(): boost_pressed.emit())
		v.add_child(boost)
	_panels.append({"names": names, "stamina": bars, "tension": tb, "tension_label": tl, "boost": boost})


func _build_commentary() -> void:
	_commentary = _label("", 22)
	_commentary.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_commentary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_commentary.anchor_left = 0.0
	_commentary.anchor_right = 1.0
	_commentary.offset_left = 0
	_commentary.offset_right = 0
	_commentary.offset_top = -250
	_commentary.offset_bottom = -215
	_commentary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_commentary)


func _build_banner() -> void:
	_banner = _label("", 44)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner.anchor_left = 0.0
	_banner.anchor_right = 1.0
	_banner.offset_left = 0
	_banner.offset_right = 0
	_banner.offset_top = -170
	_banner.offset_bottom = -110
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_banner)


func _build_decision_panel() -> void:
	_decision_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.15, 0.85)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	_decision_panel.add_theme_stylebox_override("panel", style)
	_decision_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_decision_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_decision_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_decision_panel.offset_bottom = -12
	_decision_panel.visible = false
	_root.add_child(_decision_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_decision_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(_label("YOUR ATTACK", 20, Color(1.0, 0.85, 0.4)))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_countdown = _label("8s", 20)
	head.add_child(_countdown)
	v.add_child(head)
	_spiker_btns = _toggle_row(v, "Spiker", ["A", "B"], func(i): _sel["attacker"] = i; _update_edge())
	_style_btns = _toggle_row(v, "Style", ["POW  (power spike)", "TEC  (placed shot, unblockable)"],
		func(i): _sel["style"] = "POW" if i == 0 else "TEC"; _update_edge())
	_target_btns = _toggle_row(v, "Target", ["A", "B"], func(i): _sel["target"] = i; _update_edge())
	var foot := HBoxContainer.new()
	_edge = _label("", 15, Color(0.8, 0.9, 1.0))
	_edge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_edge)
	var go := Button.new()
	go.text = "  GO!  "
	go.add_theme_font_size_override("font_size", 20)
	go.pressed.connect(func(): decision_chosen.emit(_sel.duplicate()))
	foot.add_child(go)
	v.add_child(foot)


func _toggle_row(parent: Control, title: String, labels: Array, on_pick: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var tl := _label(title, 16)
	tl.custom_minimum_size = Vector2(70, 0)
	row.add_child(tl)
	var group := ButtonGroup.new()
	var btns := []
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(200, 0)
		b.toggled.connect(func(on: bool):
			if on:
				on_pick.call(i))
		row.add_child(b)
		btns.append(b)
	parent.add_child(row)
	return btns


func _update_edge() -> void:
	if _decision_team < 0:
		return
	var sc := AiPolicy.option_score(sim, _decision_team, _sel["attacker"], _sel["style"], _sel["target"])
	var word := "strong" if sc >= 1.1 else ("even" if sc >= 0.9 else "risky")
	_edge.text = "Matchup edge %.2f — %s" % [sc, word]


func _build_speed_buttons() -> void:
	var box := HBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_right = -10
	box.offset_bottom = -10
	_root.add_child(box)
	var group := ButtonGroup.new()
	for v in [1.0, 2.0, 4.0]:
		var b := Button.new()
		b.text = "%dx" % int(v)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = v == 1.0
		b.pressed.connect(func(): speed_changed.emit(v))
		box.add_child(b)


func _build_end_panel() -> void:
	_end_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.15, 0.9)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(24)
	_end_panel.add_theme_stylebox_override("panel", style)
	_end_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_end_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_end_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_end_panel.visible = false
	_root.add_child(_end_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_end_panel.add_child(v)
	_end_label = _label("", 40)
	_end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_end_label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	var rematch := Button.new()
	rematch.text = "Rematch"
	rematch.pressed.connect(func(): rematch_pressed.emit())
	row.add_child(rematch)
	var menu := Button.new()
	menu.text = "Back to menu"
	menu.pressed.connect(func(): menu_pressed.emit())
	row.add_child(menu)
	v.add_child(row)


func _skill_desc(s: Dictionary) -> String:
	if s.is_empty():
		return "-"
	var parts := []
	var e: Dictionary = s.get("effect", {})
	if e.has("strength_mult"):
		parts.append("strength ×%.2f" % float(e["strength_mult"]))
	if e.has("quality_mult"):
		parts.append("receive ×%.2f" % float(e["quality_mult"]))
	if e.get("ignore_block", false):
		parts.append("ignores block")
	if e.has("stamina_restore"):
		parts.append("+%d stamina" % int(e["stamina_restore"]))
	if e.has("random_mult"):
		parts.append("strength ×%.1f–%.1f" % [float(e["random_mult"][0]), float(e["random_mult"][1])])
	var cond: String = s.get("condition", "")
	return "on %s%s, %d%%: %s" % [s.get("trigger", ""), (" (" + cond + ")") if cond != "" else "",
		int(float(s.get("chance", 0)) * 100.0), ", ".join(parts)]
