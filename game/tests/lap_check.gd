extends SceneTree
## Whole round with two simulated riders. No body teleports or score injection.
const Race=preload("res://games/glitter/main.gd")
const Driver=preload("res://tests/drivers/platforms.gd")
var party
var race
var driver=Driver.new()
var seen=[0,0]
var loops=[0,0]
var waiting=[false,false]
var banking=[0,0]
var frame=0
var errors=0
var successful=0

func _initialize():
	call_deferred("_start")

func _start():
	party=preload("res://core/store.gd").new("user://checks-laps.json")
	party.settings.reduced="--reduced" in OS.get_cmdline_user_args()
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	party.join(13)
	party.join(29)
	seed(77)
	race=Race.new()
	root.add_child(race)
	race.setup(party,Race.info(),2,1)
	race.active=true
	race.completed.connect(_finish,CONNECT_DEFERRED)

func expect(ok:bool,msg:String):
	if not ok:
		errors+=1
		printerr("CHECK FAILED: ",msg)
	else:
		successful+=1

func _physics_process(dt):
	if not race or race.done:
		return false
	party.inputs.clear()
	for i in 2:
		var d=party.devices[i]
		var cmd=driver.drive(race,i,frame)
		var axis=InputEventJoypadMotion.new()
		axis.axis=JOY_AXIS_LEFT_X
		axis.axis_value=cmd[0].x
		axis.device=d
		party.inputs.feed(axis)
		party.inputs.button(d,"a",cmd[1])
		party.inputs.button(d,"x",cmd[2])
	var prior=race.scores.duplicate()
	race.tick(dt)
	for i in 2:
		var r=race.riders[i]
		if r.laps>seen[i]:
			seen[i]=r.laps
			waiting[i]=true
			banking[i]=race.scores[i]
			expect(banking[i]-prior[i]==4,"gate pays exactly four")
			expect(is_equal_approx(r.last_gate,race.elapsed),"lap timestamp")
			expect(not r.visible and is_equal_approx(r.rest,.4),"brief gate warp")
			expect(race.left<=0 or not race.done,"gate does not end a timed match")
		elif waiting[i] and r.visible:
			loops[i]+=1
			waiting[i]=false
			expect(r.position.x<160 and r.position.y>490,"returns to starting cloud")
			expect(race.scores[i]==banking[i],"return retains stars")
			expect(absf(race.elapsed-r.last_gate-.4)<.025,"return has no added delay")
	frame+=1
	if frame>2300:
		quit(2)
	return false

func _finish(winners,summary):
	expect(race.left<=0 and absf(race.elapsed-38)<.025,"timer still ends match")
	expect(loops.min()>=2,"both riders complete multiple returns")
	expect(winners==race.leaders(),"most stars wins")
	expect(party.sound.bank.has("lap"),"lap sound installed")
	print("LAPS ",("PASS" if errors==0 else "FAIL")," checks=",successful," reduced=",race.reduced," gates=",seen," returns=",loops," scores=",race.scores," winners=",winners," ",summary)
	party.sound.silence()
	await process_frame
	OS.delay_msec(130)
	quit(1 if errors else 0)
