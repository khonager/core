extends SceneTree

func _initialize():
	call_deferred("check")

func check():
	if ProjectSettings.get_setting("application/config/name") != "Pocket Parade" or ProjectSettings.get_setting("application/config/version") != "0.1.0":
		quit(1)
		return
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	if scene.ui != "home" or scene.entries.is_empty():
		quit(2)
		return
	for button in scene.entries:
		if button[1] == "demo":
			var tap = InputEventScreenTouch.new()
			tap.position = button[0].get_center()
			tap.pressed = true
			scene._input(tap)
			await process_frame
			if scene.ui == "play" and scene.g.phase == "stop" and FileAccess.file_exists("user://parade.json"):
				print("Pocket Parade demo and save verified")
				quit(0)
				return
	quit(3)
