extends SceneTree
# Controlled comparison. Commands pass through the same device router as play.
var arena
var party
var frame=0
var args=OS.get_cmdline_user_args()
var driver
var devices=[13,29]
var inputs=[0,0]
var taps=[0,0]
var first=[-1.0,-1.0]
var change=[0,0]
var baseline=[]
func _initialize():
	call_deferred("start")
func start():
	var mod=load("res://games/%s/main.gd"%args[0])
	party=preload("res://core/store.gd").new("user://playtests.json")
	party.settings.skill=int(args[2])
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	party.join(devices[0])
	if args[5]!="single":
		party.join(devices[1])
	var id=args[0]
	var which="platforms" if id in ["glitter","reactor","gravity","chefs","planet","train"] else ("chase" if id in ["office","button","shadow","taxi","kaiju","seated"] else ("physics" if id in ["magnet","pinball"] else "arcade"))
	driver=load("res://tests/drivers/%s.gd"%which).new()
	seed(int(args[3]))
	arena=mod.new()
	root.add_child(arena)
	arena.setup(party,mod.info(),int(args[1]),int(args[4]))
	arena.active=true
	baseline=arena.scores.duplicate()
	arena.completed.connect(end,CONNECT_DEFERRED)
func end(winners,summary):
	party.sound.silence()
	await process_frame
	OS.delay_msec(130)
	var row={"id":args[0],"version":args[5],"size":arena.n,"skill":arena.difficulty,"seed":int(args[3]),"solo":arena.solo,"seconds":snappedf(arena.elapsed,.01),"scores":arena.scores,"winners":winners,"mode":arena.meta_info.mode,"first":first,"events":change,"active":inputs,"presses":taps,"summary":summary}
	print("PLAYED ",JSON.stringify(row))
	quit(0)
func _physics_process(dt):
	if arena==null or driver==null:
		if Engine.get_physics_frames()>100:
			quit(1)
		return false
	if arena.done:
		return false
	party.inputs.clear()
	for i in 2:
		var intent=[Vector2.ZERO,false,false]
		if args[5]!="idle" and not party.is_bot(i):
			intent=driver.drive(arena,i,frame)
		if intent[0].length()>.22 or intent[1] or intent[2]:
			inputs[i]+=1
		for j in 2:
			var motion=InputEventJoypadMotion.new()
			motion.device=devices[i]
			motion.axis=j
			motion.axis_value=intent[0][j]
			party.inputs.feed(motion)
			var e=InputEventJoypadButton.new()
			e.device=devices[i]
			e.button_index=[JOY_BUTTON_A,JOY_BUTTON_X][j]
			e.pressed=intent[j+1]
			party.inputs.feed(e)
		if arena.tap(i) or arena.tap(i,"x"):
			taps[i]+=1
	arena.tick(dt)
	frame+=1
	for i in 2:
		if arena.scores[i]!=baseline[i]:
			change[i]+=1
			baseline[i]=arena.scores[i]
			if first[i]<0:
				first[i]=snappedf(arena.elapsed,.01)
	if frame>5600:
		quit(1)
	return false
