extends Node
## Installed with the game. Scripted pad edges, no actor or physics overrides.
var game
var args=OS.get_cmdline_user_args()
var clip=""
var cases=[]
var count=0
var which=""
var frame=0
var pending=false
var samples=[]
var arrivals=[]
var response=[]
var last_post=0
var director
var armed=false
var directed=false
var demo_ticks=0
var last_shot=-1
var waiting=[]
var action_queue=[]
var missed=0
var verify=false
var inspected=0
var fatal=false
var period=192
func value(flag:String,default_value:String):
	var idx=args.find(flag)
	return args[idx+1] if idx>=0 and args.size()>idx+1 else default_value

func setup(main):
	game=main
	directed="--showplay" in args
	if directed:
		director=load("res://tests/tour.gd").new()
		director.game=game
		add_child(director)
	process_mode=Node.PROCESS_MODE_ALWAYS
	clip=value("--clipdir","")
	period=clampi(int(value("--ticks","192")),90,600)
	for name in value("--scenes","office,glitter").split(","):
		for n in value("--seats","2,4,8").split(","):
			cases.append([name,clampi(int(n),2,8)])
	game.party.join(27)
	game.party.join(43)
	game.host=27
	RenderingServer.frame_post_draw.connect(after_draw)
	pending=true

func begin():
	if cases.is_empty():
		game.party.sound.silence()
		OS.delay_msec(130)
		print("MOTION ",("FAILED" if fatal else "PASS")," scenes=",inspected)
		game.get_tree().quit(2 if fatal else 0)
		return
	var spec=cases.pop_front()
	which=spec[0]
	count=spec[1]
	var data=game.games.filter(func(d):return d.id==which)
	if data.is_empty():
		print("Invalid scene ",which)
		get_tree().quit(2)
		return
	seed(774+count)
	game.party.inputs.reset()
	game.party.settings.slots=count
	game.playlist=data
	game.start_series()
	count=game.count
	if directed and "--lesson-first" in args:
		demo_ticks=360
	else:
		game.launch()
		game.countdown=0
	if directed:
		director.set_driver()
	frame=0
	last_shot=-1
	waiting=[]
	action_queue=[]
	samples=[]
	arrivals=[]
	response=[]
	last_post=0
	missed=0
	verify=false
	armed=true

func subject():
	var w=game.world
	match which:
		"office": return w.staff[0]
		"glitter": return w.riders[0]
		"reactor","chefs": return w.crew[0]
		"shadow": return w.bodies[0]
		"slice": return w.skaters[0].b
		"taxi": return w.cabs[0]
	return null

func axis(d:int,x:float):
	var e=InputEventJoypadMotion.new()
	e.device=d
	e.axis=JOY_AXIS_LEFT_X
	e.axis_value=x
	Input.parse_input_event(e)
func press(d:int,k:int,down:bool):
	var e=InputEventJoypadButton.new()
	e.device=d
	e.button_index=k
	e.pressed=down
	Input.parse_input_event(e)

func before():
	if pending:
		pending=false
		begin()
	if armed and demo_ticks>0:
		demo_ticks-=1
		if demo_ticks==0:
			press(27,JOY_BUTTON_A,true)
			press(27,JOY_BUTTON_A,false)
		return
	if not armed or game.page!="play" or frame>=period:
		return
	if directed:
		director.scripted_input(frame)
		verify=true
		return
	var target=subject()
	var sign_x=0
	var slot=frame%120
	match slot:
		3: sign_x=1
		30: sign_x=-1
		48: sign_x=1
		69: sign_x=-1
		89: sign_x=1
		108: sign_x=-1
	if sign_x!=0:
		waiting.append([frame,sign_x,target.velocity.x if target else 0.0,false])
		axis(27,sign_x)
		axis(43,-sign_x)
	if slot in [17,84]:
		var possible=target and which in ["office","glitter","reactor"] and target.is_on_floor()
		action_queue.append([frame,possible,false])
		press(27,JOY_BUTTON_A,true)
		press(43,JOY_BUTTON_X,true)
	if slot in [18,85]:
		press(27,JOY_BUTTON_A,false)
		press(43,JOY_BUTTON_X,false)
	if slot in [33,101]:
		press(27,JOY_BUTTON_X,true)
		press(43,JOY_BUTTON_A,true)
	if slot in [34,102]:
		press(27,JOY_BUTTON_X,false)
		press(43,JOY_BUTTON_A,false)
	verify=true

func after():
	if not armed or not verify or frame>=period:
		return
	var target=subject()
	var w=game.world
	if directed:
		if which=="glitter":
			for i in w.n:
				var r=w.riders[i]
				if is_equal_approx(w.elapsed,r.last_gate):
					print("LAP ",frame," P",i+1," lap=",r.laps," stars=",w.scores[i])
		frame+=1
		verify=false
		if frame==period and DisplayServer.get_name()=="headless":
			after_draw()
		return
	if not w:
		fatal=true
		end()
		return
	for req in waiting.duplicate():
		var age=frame-req[0]
		if not req[3] and w.stick(0).x==req[1] and w.stick(1).x==-req[1]:
			arrivals.append(age)
			req[3]=true
		if req[3] and (not target or signf(target.velocity.x)==req[1]):
			if target:
				response.append(["x",req[0],age,roundi(req[2]),roundi(target.velocity.x)])
			waiting.erase(req)
		elif age>=16:
			if not req[3]:
				missed+=1
			response.append(["blocked",req[0],age,roundi(req[2])])
			waiting.erase(req)
	for req in action_queue.duplicate():
		var age=frame-req[0]
		if not req[2] and w.tap(0) and not w.tap(1) and w.tap(1,"x") and not w.tap(0,"x"):
			req[2]=true
			arrivals.append(age)
		if req[2] and (not req[1] or target.velocity.y < -300):
			if req[1]:
				response.append(["jump",req[0],age])
			action_queue.erase(req)
		elif age>=3:
			if not req[2]:
				missed+=1
			response.append(["unavailable",req[0],age])
			action_queue.erase(req)
	frame+=1
	verify=false
	if frame==period and clip=="":
		end()

func after_draw():
	if not armed or not game.world or frame==0:
		return
	var now=Time.get_ticks_usec()
	if frame>=24 and last_post>0:
		samples.append((now-last_post)/1000.0)
	last_post=now
	if directed and frame==period:
		print("EXCERPT ",which," active ticks ",director.driven_ticks," points ",game.world.scores)
		if director.driven_ticks.min()==0:
			fatal=true
		director.release_pads()
		end()
		return
	if clip!="" and frame!=last_shot:
		if frame!=last_shot+1 and last_shot>=0:
			fatal=true
		last_shot=frame
		var image=get_viewport().get_texture().get_image()
		if image.save_png(clip+"/%s-%d-%04d.png"%[which,count,frame])!=OK:
			fatal=true
		if frame==period:
			end()

func end():
	armed=false
	var viewport=DisplayServer.window_get_size()
	var results={"id":which,"slots":count,"width":viewport.x,"height":viewport.y,"ticks":frame,
		"events":arrivals,"missed":missed,"response":response,"intervals_ms":samples,
		"scaled_canvas":game.get_window().content_scale_mode==Window.CONTENT_SCALE_MODE_VIEWPORT,
		"last_png":last_shot,"renderer":RenderingServer.get_video_adapter_name()}
	print("MOTION_ROW ",JSON.stringify(results))
	inspected+=1
	if missed>0 or (not directed and arrivals.is_empty()):
		fatal=true
	game.cleanup()
	game.change("lobby")
	pending=true
