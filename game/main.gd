extends Control
## Main menu: pick 2 characters + outfits per team, choose who you control, start a match.

const Roster = preload("res://sim/roster.gd")
const TEAM_NAMES := ["RED", "BLUE"]
const TEAM_COLORS := [Color(0.95, 0.4, 0.42), Color(0.4, 0.6, 1.0)]

var roster
var pickers: Array = []   # [team][slot] -> {"char": OptionButton, "outfit": OptionButton}
var mode_btn: OptionButton
var error_label: Label


func _ready() -> void:
	roster = Roster.load_default()
	var errs: PackedStringArray = roster.validate()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.42, 0.62)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	center.add_child(v)

	v.add_child(_label("BEACH VOLLEY", 52, Color(1.0, 0.93, 0.7), true))
	v.add_child(_label("Mode A · 2v2 · first to 8 points", 18, Color(0.85, 0.93, 1.0), true))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 60)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	for t in 2:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		col.add_child(_label("TEAM " + TEAM_NAMES[t], 24, TEAM_COLORS[t], true))
		var slots := []
		for s in 2:
			var h := HBoxContainer.new()
			var ch := OptionButton.new()
			ch.custom_minimum_size = Vector2(190, 0)
			for i in roster.order.size():
				var id: String = roster.order[i]
				ch.add_item(roster.characters[id]["name"], i)
				ch.set_item_metadata(i, id)
			var of := OptionButton.new()
			of.custom_minimum_size = Vector2(170, 0)
			ch.item_selected.connect(func(_i): _fill_outfits(ch, of))
			h.add_child(ch)
			h.add_child(of)
			col.add_child(h)
			slots.append({"char": ch, "outfit": of})
		pickers.append(slots)
		row.add_child(col)

	mode_btn = OptionButton.new()
	mode_btn.add_item("You control RED vs CPU", 0)
	mode_btn.add_item("Watch CPU vs CPU", 1)
	v.add_child(mode_btn)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 14)
	var rnd := Button.new()
	rnd.text = "Random teams"
	rnd.pressed.connect(_randomize)
	buttons.add_child(rnd)
	var start := Button.new()
	start.text = "   START MATCH   "
	start.add_theme_font_size_override("font_size", 22)
	start.pressed.connect(_start)
	buttons.add_child(start)
	v.add_child(buttons)

	error_label = _label("", 16, Color(1.0, 0.6, 0.6), true)
	v.add_child(error_label)
	if not errs.is_empty():
		error_label.text = "Data problems: " + "; ".join(errs)
	_randomize()


func _label(text: String, size: int, color: Color, centered: bool) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if centered:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _fill_outfits(ch: OptionButton, of: OptionButton) -> void:
	var id: String = ch.get_item_metadata(ch.selected)
	of.clear()
	var outs: Array = roster.outfits_for(id)
	for i in outs.size():
		of.add_item(roster.outfits[outs[i]]["name"], i)
		of.set_item_metadata(i, outs[i])
	of.select(0)


func _randomize() -> void:
	var idx := range(roster.order.size())
	idx.shuffle()
	var k := 0
	for t in 2:
		for s in 2:
			var p: Dictionary = pickers[t][s]
			p["char"].select(idx[k])
			_fill_outfits(p["char"], p["outfit"])
			p["outfit"].select(randi() % p["outfit"].item_count)
			k += 1
	error_label.text = ""


func _start() -> void:
	var teams := []
	var used := {}
	for t in 2:
		var row := []
		for s in 2:
			var p: Dictionary = pickers[t][s]
			var cid: String = p["char"].get_item_metadata(p["char"].selected)
			if used.has(cid):
				error_label.text = "Each character can only appear once."
				return
			used[cid] = true
			row.append([cid, p["outfit"].get_item_metadata(p["outfit"].selected)])
		teams.append(row)
	var m = load("res://game/match.tscn").instantiate()
	m.config = {"teams": teams, "human_team": 0 if mode_btn.selected == 0 else -1, "seed": randi()}
	var tree := get_tree()
	tree.root.add_child(m)
	tree.current_scene = m
	queue_free()
