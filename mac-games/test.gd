extends SceneTree

func _initialize():
    call_deferred("check_game")

func key(code: Key, press: bool):
    var event:=InputEventKey.new()
    event.keycode = code
    event.physical_keycode = code
    event.pressed = press
    Input.parse_input_event(event)
    await process_frame
    await process_frame

func check_game():
    if OS.get_user_data_dir().get_file() != "org.khonager.gramwitness":
        quit(10)
        return
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    for i in 90: await process_frame
    if root.gui_get_focus_owner() == null or root.gui_get_focus_owner().name != "TollButton":
        quit(11)
        return
    for i in 2:
        await key(KEY_DOWN,true)
        await key(KEY_DOWN,false)
    if root.gui_get_focus_owner() == null or root.gui_get_focus_owner().name != "PracticeButton":
        quit(12)
        return
    for i in 2:
        await key(KEY_ENTER,true)
        await key(KEY_ENTER,false)
        for frame in 90: await process_frame
    var player = current_scene.get_node("Player")
    var start: Vector3 = player.global_position
    await key(KEY_W, true)
    for i in 45: await process_frame
    await key(KEY_W, false)
    var distance: float = start.distance_to(player.global_position)
    if distance < 2:
        quit(13)
        return
    print("WITNESS PASS: isolated profile, title, keyboard, practice and movement ",distance)
    unload_current_scene()
    for i in 10: await process_frame
    quit()
