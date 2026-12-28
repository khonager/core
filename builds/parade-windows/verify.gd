extends Node
func _ready():
	call_deferred("check")

func check():
	var target = OS.get_executable_path().get_base_dir().path_join("PocketParade.pck")
	if FileAccess.get_sha256(target) != "22e813fb565cc1cdd021f007204735876fcd26e606fdc348b5d51c718efa39cd" or not ProjectSettings.load_resource_pack(target):
		get_tree().quit(1)
		return
	var scene = load("res://main.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	await get_tree().process_frame
	if scene.ui != "home" or scene.entries.is_empty():
		get_tree().quit(2)
		return
	for button in scene.entries:
		if button[1] == "demo":
			var tap = InputEventScreenTouch.new()
			tap.position = button[0].get_center()
			tap.pressed = true
			scene._input(tap)
			await get_tree().process_frame
			if scene.ui == "play" and scene.g.phase == "stop" and FileAccess.file_exists("user://parade.json"):
				print("Pocket Parade demo and save verified")
				get_tree().quit(0)
				return
	get_tree().quit(3)
