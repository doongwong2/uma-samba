extends RefCounted
## Loads and validates data/characters.json and data/outfits.json.

const Athlete = preload("res://sim/athlete.gd")

const CHARACTERS_PATH := "res://data/characters.json"
const OUTFITS_PATH := "res://data/outfits.json"
const KNOWN_TRIGGERS := ["serve", "receive", "attack_pow", "attack_tec", "attack_any"]
const KNOWN_CONDITIONS := ["", "not_ahead", "ahead", "low_stamina"]
const KNOWN_EFFECTS := ["strength_mult", "quality_mult", "ignore_block", "stamina_restore", "random_mult"]

var characters: Dictionary = {}   # id -> dict
var outfits: Dictionary = {}      # id -> dict
var order: Array = []             # character ids in file order
var load_errors: PackedStringArray = []


static func load_default():
	var r = new()
	r.load_files(CHARACTERS_PATH, OUTFITS_PATH)
	return r


func load_files(characters_path: String, outfits_path: String) -> void:
	var c = _read_json(characters_path)
	var o = _read_json(outfits_path)
	if c is Dictionary:
		for ch in c.get("characters", []):
			characters[ch["id"]] = ch
			order.append(ch["id"])
	if o is Dictionary:
		for of in o.get("outfits", []):
			outfits[of["id"]] = of


func _read_json(path: String):
	if not FileAccess.file_exists(path):
		load_errors.append("missing file: " + path)
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		load_errors.append("invalid JSON: " + path)
	return parsed


func make_athlete(character_id: String, outfit_id: String):
	return Athlete.new(characters[character_id], outfits[outfit_id])


func outfits_for(character_id: String) -> Array:
	return characters[character_id].get("outfits", [])


## Returns a list of human-readable problems; empty means valid.
func validate() -> PackedStringArray:
	var errs: PackedStringArray = load_errors.duplicate()
	if characters.size() != 8:
		errs.append("expected 8 characters, found %d" % characters.size())
	for id in order:
		var ch: Dictionary = characters[id]
		for key in ["id", "name", "stats", "outfits", "skill"]:
			if not ch.has(key):
				errs.append("%s: missing '%s'" % [id, key])
		if ch.has("stats"):
			for s in Athlete.STATS:
				var v = ch["stats"].get(s)
				if v == null or float(v) <= 0.0 or float(v) > 150.0:
					errs.append("%s: stat %s invalid (%s)" % [id, s, str(v)])
		for of in ch.get("outfits", []):
			if not outfits.has(of):
				errs.append("%s: unknown outfit '%s'" % [id, of])
		if ch.get("outfits", []).is_empty():
			errs.append("%s: no outfits" % id)
		var sk: Dictionary = ch.get("skill", {})
		if not sk.is_empty():
			if not KNOWN_TRIGGERS.has(sk.get("trigger", "")):
				errs.append("%s: unknown skill trigger '%s'" % [id, sk.get("trigger", "")])
			if not KNOWN_CONDITIONS.has(sk.get("condition", "")):
				errs.append("%s: unknown skill condition '%s'" % [id, sk.get("condition", "")])
			var chance := float(sk.get("chance", -1.0))
			if chance <= 0.0 or chance > 1.0:
				errs.append("%s: skill chance out of range" % id)
			for e in sk.get("effect", {}).keys():
				if not KNOWN_EFFECTS.has(e):
					errs.append("%s: unknown skill effect '%s'" % [id, e])
	for of_id in outfits:
		for s in outfits[of_id].get("bonus", {}).keys():
			if not Athlete.STATS.has(s):
				errs.append("outfit %s: unknown stat '%s'" % [of_id, s])
	return errs
