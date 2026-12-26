extends SceneTree
# From the project root:
# godot --headless --path game --fixed-fps 60 --script res://games/office/impact_check.gd
const Office=preload("res://games/office/main.gd")
const Store=preload("res://core/store.gd")
const SfxRig=preload("res://core/noise.gd")
var arena
var party
var tick_no:=0
var peak:=0.0
var peak_elbow:=0.0
var second_run:=false
var over:=false
var errors:Array=[]

func _initialize():
	call_deferred("_start")

func _start():
	party=Store.new("user://bench.json")
	party.settings.skill=1
	party.settings.reduced=second_run
	party.sound=SfxRig.new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	party.join(3)
	party.join(9)
	seed(2048)
	arena=Office.new()
	root.add_child(arena)
	arena.setup(party,Office.info(),4,3)
	arena.active=true
	arena.completed.connect(_done)
	# Place player two just inside player one's swat radius.
	arena.staff[1].position.x=arena.staff[0].position.x+99
	tick_no=0
	peak=0.0
	peak_elbow=0.0
	over=false

func _pad(device:int,key:JoyButton,pressed:bool):
	var event=InputEventJoypadButton.new()
	event.device=device
	event.pressed=pressed
	event.button_index=key
	party.inputs.feed(event)

func _done(winners:Array,details:String):
	if winners!=arena.leaders() or arena.scores.max()<=0:
		errors.append("incorrect office result")
	if second_run and (peak>0 or peak_elbow>0):
		errors.append("reduced motion left the simulation active")
	if not second_run and (peak<.5 or peak_elbow<.5):
		errors.append("body and elbow must react to a hit")
	print("OFFICE reduced=",second_run," peak roll=",peak," peak elbow spin=",peak_elbow,
		" scores=",arena.scores," winners=",winners," ",details)
	over=true
	call_deferred("_next")

func _next():
	party.sound.silence()
	OS.delay_msec(100)
	arena.free()
	party.sound.free()
	if not second_run:
		second_run=true
		_start()
	else:
		for issue in errors:
			push_error(issue)
		quit(0 if errors.is_empty() else 1)

func _physics_process(dt):
	if over or not is_instance_valid(arena):
		return false
	_pad(3,JOY_BUTTON_X,tick_no%88==0)
	_pad(9,JOY_BUTTON_A,tick_no%131==3)
	_pad(3,JOY_BUTTON_DPAD_RIGHT,tick_no%336<168)
	_pad(3,JOY_BUTTON_DPAD_LEFT,tick_no%336>=168)
	_pad(9,JOY_BUTTON_DPAD_RIGHT,tick_no%368>=184)
	_pad(9,JOY_BUTTON_DPAD_LEFT,tick_no%368<184)
	arena.tick(dt)
	if tick_no==0 and (arena.employees[1].stun<=0 or arena.employees[0].swing<=0 or arena.employees[1].swing!=0):
		errors.append("swat did not pass from pad 3 to player two")
	for e in arena.employees:
		for j in e.impact.joints:
			if j.angle<j.low or j.angle>j.high or not is_finite(j.angle):
				errors.append("unbounded joint")
		peak=maxf(peak,absf(e.pivot.rotation))
		peak_elbow=maxf(peak_elbow,absf(e.impact.joints[4].spin))
	party.inputs.clear()
	tick_no+=1
	if tick_no>2450:
		quit(2)
	return false
