extends SceneTree
## godot --headless --path game --script res://tests/gamepads.gd
## Synthetic device events enter the same router and arena as couch play.
const Store = preload("res://core/store.gd")
const Controls = preload("res://core/controls.gd")
const Arena = preload("res://core/arena.gd")
const PAD1 := 13
const PAD2 := 29
const DEFAULT := {"deadzone":16,"bumpers":false}
var path := "user://gamepads-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
var checks := 0
var failures := []

func check(ok: bool, message: String):
	checks += 1
	if not ok:
		failures.append(message)

func stick(router: Controls, device: int, value: Vector2):
	for axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]:
		var event := InputEventJoypadMotion.new()
		event.axis = axis
		event.device = device
		event.axis_value = value[axis]
		router.feed(event)

func pad(router: Controls, device: int, code: JoyButton, pressed: bool):
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = code
	event.pressed = pressed
	router.feed(event)

func keyboard(router: Controls, code: Key):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	router.feed(event)

func write_fixture(payload: String):
	var file := FileAccess.open(path,FileAccess.WRITE)
	if not file:
		failures.append("Could not write temporary fixture")
		return
	file.store_string(payload)
	file.close()

func persistence():
	var old := {"version":1,"profiles":[{"eyes":11}],"settings":{"voices":4,"pack":1,"menu":6}}
	write_fixture(JSON.stringify(old))
	var s := Store.new(path)
	check(s.profiles[0].eyes==11 and s.settings.voices==4 and s.settings.pack==1,"legacy look and audio")
	check(s.settings.ambient==5 and s.pads.size()==8 and s.pads.all(func(p):return p==DEFAULT),"legacy defaults")
	s.set_pad(0,32,true)
	s.set_pad(7,5,false)
	s.settings.ambient = 8
	check(s.save(),"save optional seat settings")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(saved.version==1 and not saved.has("devices"),"persistent schema excludes runtime IDs")
	var restored := Store.new(path)
	check(restored.settings==s.settings and restored.profiles==s.profiles,"preserve settings and profiles")
	check(restored.pads==s.pads and restored.pads[1]==DEFAULT,"first and eighth seat round trip")
	s.set_pad(0,0,false)
	check(s.save(),"write backup")
	write_fixture("{")
	check(Store.new(path).pads==restored.pads,"calibration restores from backup")
	write_fixture(JSON.stringify({"settings":{"ambient":17},"pads":[{"deadzone":-3,"bumpers":1},
		{"deadzone":92,"bumpers":true},42,{"deadzone":"bad"},null,{},[],DEFAULT,{"deadzone":8}]}))
	var bad := Store.new(path)
	check(bad.pads.size()==8 and bad.pads[0]=={"deadzone":0,"bumpers":false},"lower limit and strict boolean")
	check(bad.pads[1]=={"deadzone":40,"bumpers":true} and bad.settings.ambient==10,"upper limits")
	check(bad.pads.slice(2).all(func(p):return p==DEFAULT),"ignore malformed and extra entries")
	write_fixture("{}")

func calibration():
	var s := Store.new(path)
	s.join(PAD1)
	s.join(PAD2)
	var r: Controls = s.inputs
	for x in [0.0,0.12,0.16,0.34,0.555,0.89,0.95,1.0]:
		stick(r,PAD1,Vector2(x,0))
		check(is_equal_approx(r.move(PAD1).x,clampf((x-.16)/.79,0,1)),"default response at %.3f"%x)
	s.set_pad(0,32,true)
	s.set_pad(1,0,false)
	var sample := Vector2(0.18,-0.24)
	stick(r,PAD1,sample)
	stick(r,PAD2,sample)
	check(r.raw_stick(PAD1)==sample and r.move(PAD1)==Vector2.ZERO,"raw sample survives radial filtering")
	check(r.move(PAD2).is_equal_approx(sample/.95),"same sample on unfiltered pad")
	s.set_pad(0,20,true)
	check(r.move(PAD1).is_equal_approx(sample.normalized()*(.1/.75)),"live calibration keeps the same direction")
	pad(r,PAD1,JOY_BUTTON_DPAD_RIGHT,true)
	pad(r,PAD1,JOY_BUTTON_DPAD_DOWN,true)
	check(r.move(PAD1).is_equal_approx(Vector2.ONE.normalized()) and r.raw_stick(PAD1)==sample,"D-pad priority leaves raw axes alone")
	pad(r,PAD1,JOY_BUTTON_DPAD_DOWN,false)
	pad(r,PAD1,JOY_BUTTON_DPAD_RIGHT,false)
	stick(r,PAD1,Vector2(.6,-.8))
	check(is_equal_approx(r.move(PAD1).length(),1.0),"outer saturation after calibration")
	r.reset()
	s.set_pad(0,40,true)
	stick(r,PAD1,Vector2(.8,0))
	check(r.fresh==[[PAD1,"right"]],"normal menu activation")
	r.clear()
	stick(r,PAD1,Vector2(.4,0))
	check(r.move(PAD1)==Vector2.ZERO,"calibrated boundary is neutral")
	r.repeat_menu(.6,true)
	check(r.fresh.is_empty() and not r.repeats.has(PAD1),"calibrated rest cancels a held menu direction")

func buttons():
	var s := Store.new(path)
	s.set_pad(0,22,true)
	s.join(PAD1)
	s.join(PAD2)
	var r: Controls = s.inputs
	var arena := Arena.new()
	arena.setup(s,{"duration":10},2,1)
	for pair in [[JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_A,"rb","a"],[JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_X,"lb","x"]]:
		var action: String = pair[3]
		r.reset()
		pad(r,PAD1,pair[0],true)
		pad(r,PAD2,pair[0],true)
		check(r.fresh==[[PAD1,pair[2]],[PAD2,pair[2]]],"menus receive physical %s only"%pair[2])
		check(r.raw_down(PAD1,pair[2]) and not r.raw_down(PAD1,action),"raw %s distinction"%action)
		check(arena.tap(0,action) and arena.held(0,action) and not arena.tap(1,action) and not arena.held(1,action),"isolated %s action"%action)
		r.clear()
		pad(r,PAD1,pair[1],true)
		pad(r,PAD1,pair[0],false)
		check(not arena.tap(0,action) and arena.held(0,action),"no second %s tap on overlap"%action)
		pad(r,PAD1,pair[1],false)
		check(not arena.held(0,action),"last source released for %s"%action)
		pad(r,PAD1,pair[1],true)
		check(arena.tap(0,action),"native %s still works"%action)
		r.clear()
		pad(r,PAD1,pair[0],true)
		pad(r,PAD1,pair[1],false)
		check(not arena.tap(0,action) and arena.held(0,action),"reverse overlap for %s"%action)
		pad(r,PAD1,pair[0],false)
		pad(r,PAD1,pair[0],true)
		pad(r,PAD1,pair[0],false)
		check(arena.tap(0,action) and not arena.held(0,action),"short %s tap between ticks"%action)
	r.reset()
	pad(r,PAD1,JOY_BUTTON_RIGHT_SHOULDER,true)
	pad(r,PAD1,JOY_BUTTON_LEFT_SHOULDER,true)
	check(arena.tap(0) and arena.tap(0,"x"),"simultaneous actions")
	r.clear()
	s.set_pad(0,22,false)
	check(not arena.held(0) and r.raw_down(PAD1,"rb"),"disabling aliases preserves physical state")
	arena.free()

func reassignment():
	var s := Store.new(path)
	s.set_pad(0,34,true)
	s.join(PAD1)
	s.join(PAD2)
	var r: Controls = s.inputs
	stick(r,PAD1,Vector2.RIGHT)
	pad(r,PAD1,JOY_BUTTON_RIGHT_SHOULDER,true)
	pad(r,PAD2,JOY_BUTTON_X,true)
	s.drop(PAD1,true)
	check(s.devices[0]==Store.LOST and r.fresh==[[PAD2,"x"]] and r.just(PAD2,"x"),"hotplug retains only other pad edge")
	check(not r.down(PAD1,"rb") and not r.just(PAD1,"a") and not r.repeats.has(PAD1) and r.raw_stick(PAD1)==Vector2.ZERO,"lost pad releases all input")
	check(s.join(71)==0 and s.join(PAD1)==2,"new ID reclaims lost seat and previous ID joins empty seat")
	for d in [71,PAD1]:
		stick(r,d,Vector2(.26,0))
		pad(r,d,JOY_BUTTON_RIGHT_SHOULDER,true)
	check(r.just(71,"a") and not r.just(PAD1,"a") and r.move(71)==Vector2.ZERO and r.move(PAD1).x>0,"seat assignment follows reclaim")
	r.reset()
	check(not r.down(71,"a") and r.raw_stick(71)==Vector2.ZERO,"focus loss releases held controls")
	pad(r,71,JOY_BUTTON_RIGHT_SHOULDER,true)
	check(r.just(71,"a"),"focus reset preserves assignment")
	s.drop(71)
	s.drop(PAD2)
	s.set_pad(1,40,true)
	s.join(-1)
	s.join(-2)
	keyboard(r,KEY_BRACKETRIGHT)
	keyboard(r,KEY_E)
	check(r.down(-1,"rb") and r.down(-2,"rb") and not r.down(-1,"a") and not r.down(-2,"a"),"both keyboards ignore gamepad aliases")
	keyboard(r,KEY_SPACE)
	check(r.just(-1,"a") and not r.just(-2,"a"),"keyboard players stay separate")

func eight_seats():
	var s := Store.new(path)
	for i in 8:
		s.set_pad(i,5*i,i%2==0)
		var d := i*7
		s.join(d)
		stick(s.inputs,d,Vector2(.22,0))
		pad(s.inputs,d,JOY_BUTTON_RIGHT_SHOULDER,true)
	for i in 8:
		var d := i*7
		check(s.inputs.just(d,"a")==(i%2==0) and (s.inputs.move(d).x>0)==(i<=4),"seat %d including device ID zero"%(i+1))

func _initialize():
	persistence()
	calibration()
	buttons()
	reassignment()
	eight_seats()
	for suffix in ["",".tmp",".bak"]:
		if FileAccess.file_exists(path+suffix):
			DirAccess.remove_absolute(path+suffix)
	if not failures.is_empty():
		printerr("GAMEPADS FAILED ",failures)
		quit(1)
	else:
		print("GAMEPADS PASS checks=",checks," seats=8")
		quit()
