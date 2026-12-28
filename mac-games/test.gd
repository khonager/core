extends Node

func _ready():
    call_deferred("check_game")

func key(code: Key, press: bool):
    var event:=InputEventKey.new()
    event.keycode = code
    event.physical_keycode = code
    event.pressed = press
    Input.parse_input_event(event)
    await get_tree().process_frame
    await get_tree().process_frame

func check_game():
    if OS.get_user_data_dir().get_file() != "org.khonager.gramwitness":
        get_tree().quit(10)
        return
    for i in 90: await get_tree().process_frame
    if get_tree().root.gui_get_focus_owner() == null or get_tree().root.gui_get_focus_owner().name != "TollButton":
        get_tree().quit(11)
        return
    for i in 2:
        await key(KEY_DOWN,true)
        await key(KEY_DOWN,false)
    if get_tree().root.gui_get_focus_owner() == null or get_tree().root.gui_get_focus_owner().name != "PracticeButton":
        get_tree().quit(12)
        return
    for i in 2:
        await key(KEY_ENTER,true)
        await key(KEY_ENTER,false)
        for frame in 90: await get_tree().process_frame
    var player = get_tree().current_scene.get_node("Player")
    var start: Vector3 = player.global_position
    await key(KEY_W, true)
    for i in 45: await get_tree().process_frame
    await key(KEY_W, false)
    var distance: float = start.distance_to(player.global_position)
    if distance < 2:
        get_tree().quit(13)
        return
    print("WITNESS PASS: isolated profile, title, keyboard, practice and movement ",distance)
    # Fixed-step frames run faster than the real-time audio thread. Let
    # that thread release playback objects before terminating the test.
    get_tree().unload_current_scene()
    for i in 60:
        OS.delay_msec(10)
        await get_tree().process_frame
    get_tree().quit()
