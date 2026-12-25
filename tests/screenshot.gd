extends SceneTree
## Renders the menu and a few seconds of a CPU-vs-CPU match, saving PNGs (needs a GPU, not headless).
##   godot --path . --script res://tests/screenshot.gd -- <output_dir>

var out_dir := "user://"
var frame := 0
var stage := 0
var node: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	node = load("res://game/main.tscn").instantiate()
	root.add_child(node)


func _process(_delta: float) -> bool:
	frame += 1
	if stage == 0 and frame == 30:
		_shot("menu.png")
		node.queue_free()
		node = load("res://game/match.tscn").instantiate()
		node.config = {"seed": 4242, "human_team": -1, "speed": 1.0}
		root.add_child(node)
		stage = 1
		frame = 0
	elif stage == 1 and frame == 240:
		_shot("match.png")
		stage = 2
		frame = 0
	elif stage == 2 and frame == 300:
		_shot("match2.png")
		quit(0)
	return false


func _shot(name: String) -> void:
	var img := root.get_texture().get_image()
	var path := out_dir.path_join(name)
	img.save_png(path)
	print("saved ", path)
