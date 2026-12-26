extends SceneTree
# godot --headless --path game --fixed-fps 60 --script res://tests/bench.gd -- shadow 4 1 77
var arena
var party
var tick_no=0
var args=OS.get_cmdline_user_args()
var photo=false
var trace=[]
var started
func _initialize():
	call_deferred("start")
func start():
	started=Time.get_ticks_msec()
	var mod=load("res://games/%s/main.gd"%args[0])
	party=preload("res://core/store.gd").new("user://bench.json")
	party.settings.skill=int(args[2]) if args.size()>2 else 1
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	seed(int(args[3]) if args.size()>3 else 77)
	arena=mod.new()
	root.add_child(arena)
	var count=int(args[1]) if args.size()>1 else 4
	arena.setup(party,mod.info(),count,count-1)
	arena.completed.connect(end,CONNECT_DEFERRED)
	arena.active=true
func end(winners,summary):
	party.sound.silence()
	await process_frame
	OS.delay_msec(130)
	print("ROUND   ",JSON.stringify({"id":args[0],"size":arena.n,"skill":arena.difficulty,"limit":arena.meta_info.duration,"seconds":arena.elapsed,"mode":arena.meta_info.mode,"scores":arena.scores,"winners":winners,"trace":trace}))
	print("RESULT ",args," ",arena.elapsed," ",arena.scores," ",winners," ",summary," clock=",Time.get_ticks_msec()-started," ms")
	quit()
func _physics_process(dt):
	if arena==null:
		if Engine.get_physics_frames()>100:
			quit(1)
		return false
	tick_no+=1
	arena.tick(dt)
	if tick_no%30==0 or arena.done:
		trace.append(arena.scores.duplicate())
	if tick_no>6000:
		quit(1)
	if args.size()>4 and tick_no==int(args[4]) and not photo:
		photo=true
		RenderingServer.frame_post_draw.connect(capture,CONNECT_ONE_SHOT)
	return false
func capture():
	party.sound.silence()
	var result=root.get_texture().get_image().save_png(args[5])
	await process_frame
	OS.delay_msec(130)
	quit(0 if result==OK else 1)
