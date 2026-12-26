extends Node2D
const Store=preload("res://core/store.gd")
const Rig=preload("res://actors/rig.gd")
const Registry=preload("res://core/registry.gd")
const SoundKit=preload("res://core/noise.gd")
const Shell=preload("res://core/shell.gd")
const SKILLS=["Mellow","Feisty","Ruthless"]
const SETTINGS=["effects","voices","menu","ambient","large","reduced","flashes","fullscreen","pack"]
const LABELS=["Game effects","Character voices","Menu & cues","Room ambience","Larger type","Reduce motion","Flash effects","Full screen","Sound style"]
const GROUPS=[["hair","hair_tint"],["eyes","mouth","skin"],["outfit","color"],["ears","hat","glasses","jewelry"],["emote"]]
const GROUP_NAMES=["Hair","Face","Outfit","Extras","Emote"]
var party
var games:Array=[]
var ui
var page:="lobby"
var previous:="lobby"
var host:=Store.BOT
var cursor:=0
var category:=0
var profile_index:=0
var pad_index:=0
var draft:Dictionary
var choices=Rig.options()
# A curated set contains stable ids. Custom and shuffle still discover all modules.
const SETS=[
	["Shuffle   /   Party tournament",[]],
	["Weekend specials",Registry.WEEKEND],
	["First night",["glitter","fishing","office"]],
	["All together",["reactor","train","chefs","planet","kittens","raft"]],
	["One against the crew",["custard","shadow","button","kaiju","vacuum"]],
	["Hot seats",["taxi","slice","taxes","gravity"]],
	["After dark",["seated","shadow","pinball","dating"]],
	["Night school",["exam","disco","magnet","dating"]],
	["Second shift",Registry.EXPANSION],
	["Overtime",Registry.OVERTIME]
]
var quick:=false
var quick_size:=2
var trio:=true
var moving:=Store.BOT
var reclaim:=-1
var preset:=0
var playlist:Array=[]
var queue_ids:Array=[]
var stage:=0
var points:Array=[]
var selection:=0
var lengths:Array=[]
var current:Dictionary
var world
var countdown:=0.0
var champion:=[]
var summary:=""
var metrics:=[]
var solo:=0
var count:=4
var training:=false
var message:=""
var notify_time:=0.0
var clock:=0.0
var age:=0.0
var testing:=false
var motion

func _ready():
	process_mode=Node.PROCESS_MODE_ALWAYS
	Input.use_accumulated_input=false
	# GPU-less hosts benefit from compositing the designed 720p canvas
	# before enlarging it. Hardware adapters keep full output resolution.
	var adapter=RenderingServer.get_video_adapter_name().to_lower()
	var software="llvmpipe" in adapter or "softpipe" in adapter or "swiftshader" in adapter
	if software and not "--native-resolution" in OS.get_cmdline_user_args():
		get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
	testing="--motion" in OS.get_cmdline_user_args() or "--verify" in OS.get_cmdline_user_args() or "--shots" in OS.get_cmdline_user_args()
	party=Store.new("user://verification.json" if testing else Store.SAVE)
	if testing:
		party.settings=Store.new("user://defaults.test").settings
		party.pads=Store.new("user://defaults.test").pads
		party.profiles=Store.new("user://defaults.test").profiles
		seed(75)
	party.sound=SoundKit.new()
	party.sound.settings=party.settings
	add_child(party.sound)
	Input.joy_connection_changed.connect(connection)
	Input.mouse_mode=Input.MOUSE_MODE_HIDDEN
	if party.settings.fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	games=Registry.catalogue()
	lengths=[1,mini(3,games.size()),games.size(),mini(6,games.size())]
	ui=Shell.new()
	ui.z_index=1600
	ui.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	ui.game=self
	add_child(ui)
	get_viewport().size_changed.connect(fit)
	fit()
	change("lobby")
	if "--motion" in OS.get_cmdline_user_args():
		motion=load("res://tests/motion.gd").new()
		add_child(motion)
		motion.setup(self)
	elif testing:
		var runner=load("res://tests/quick.gd" if "--quick" in OS.get_cmdline_user_args() else "res://tests/tour.gd").new()
		add_child(runner)
		runner.call_deferred("run",self)

func fit():
	position=((get_viewport_rect().size-Vector2(1280,720))*.5).round()

func _input(e):
	if party:
		party.inputs.feed(e)

func toast(s:String):
	message=s
	notify_time=2.6
func connection(d:int,connected:bool):
	if connected:
		if Store.LOST in party.devices:
			toast(reclaim_hint())
		elif page=="lobby":
			toast("Controller connected   •   Press A to join")
	elif d in party.devices:
		var seat=party.devices.find(d)
		party.drop(d,true)
		reclaim=party.devices.find(Store.LOST)
		if host==d:
			host=Store.BOT
		if page in ["play","countdown"]:
			pause_round()
		elif (page=="creator" and seat==profile_index) or page=="seats":
			change("lobby")
		toast(reclaim_hint())
		ui.refresh()
	else:
		# An unjoined pad can still send a held stick before disconnecting.
		party.inputs.release(d)
func _notification(what):
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and party and not testing:
		party.inputs.reset()
		party.inputs.clear()
		if page in ["play","countdown"]:
			pause_round()

func reclaim_hint()->String:
	var missing=party.devices.count(Store.LOST)
	return ("New pad   /   Left or Right to choose    •    " if missing>1 else "Replacement pad   /   ")+"A to reclaim P%d"%(reclaim+1)
func change(to:String,at:int=0):
	if to in ["lobby","select"]:
		quick=false
	page=to
	party.sound.set_round(current.get("id","") if to in ["play","countdown"] else "",to=="play")
	age=0.0
	if to=="guide":
		party.sound.play("intro",.75)
	elif to=="final":
		party.sound.play("reveal")
		party.sound.play("crowd",.78)
	party.inputs.cancel_repeats()
	cursor=at
	notify_time=0
	ui.refresh()

func shift(k:String)->int:
	return 1 if k in ["right","down","rb"] else (-1 if k in ["left","up","lb"] else 0)

func _physics_process(dt):
	if motion:
		motion.before()
	# Drain pad edges before the fixed step even if a render frame was late.
	Input.flush_buffered_events()
	clock+=dt
	age+=dt
	notify_time=maxf(0,notify_time-dt)
	var initial=page
	party.inputs.repeat_menu(dt,page in ["select","creator","settings","lobby","pause","guide","quick","seats"])
	for e in party.inputs.fresh.duplicate():
		command(e[0],e[1])
		if page!=initial:
			break
	if initial==page:
		match page:
			"guide": ui.lesson.advance(dt)
			"countdown":
				var prev=ceili(countdown)
				countdown-=dt
				if countdown<=0:
					party.sound.play("go")
					world.active=true
					get_tree().paused=false
					change("play")
				elif prev!=ceili(countdown):
					party.sound.play("tick")
			"play":
				world.tick(dt)
	if motion:
		motion.after()
	party.inputs.clear()
	ui.animate(clock)

func command(d:int,k:String):
	# Reservations survive a CPU substitution. An unassigned device can cycle
	# through simultaneous vacancies without redirecting an active controller.
	if d not in party.devices and Store.LOST in party.devices:
		var missing=range(8).filter(func(i):return party.devices[i]==Store.LOST)
		if k in ["left","right"]:
			reclaim=missing[posmod(missing.find(reclaim)+shift(k),missing.size())]
			toast(reclaim_hint())
			return
		if k=="a":
			var seat=party.join(d,reclaim)
			reclaim=party.devices.find(Store.LOST)
			if host==Store.BOT:
				host=d
			if page in ["play","countdown"]:
				pause_round()
			party.sound.play("ready")
			toast("P%d back in business"%(seat+1))
			ui.refresh()
		return
	if page=="lobby":
		lobby(d,k)
		return
	if page=="seats":
		if d!=moving:
			return
		if k in ["left","right","up","down"]:
			cursor=posmod(cursor+shift(k),party.settings.slots)
			party.sound.play("click")
		elif k=="b":
			change("lobby")
		elif k in ["a","start"]:
			if party.exchange(party.devices.find(d),cursor):
				party.sound.play("ready")
				change("lobby")
			else:
				toast("Seat reserved for a disconnected player")
		return
	if host==Store.BOT and d in party.devices:
		host=d
	if page in ["play","countdown"]:
		if page=="countdown" and d==host and k in ["a","start"]:
			countdown=0
			return
		if d in party.devices and (k=="start" or (k=="b" and d<0)):
			pause_round()
		return
	if page=="pads":
		if d!=host and d!=party.devices[pad_index]:
			return
		var options=party.pads[pad_index]
		match k:
			"lb","rb":
				pad_index=posmod(pad_index+shift(k),8)
			"left","right":
				# Let the user sweep the stick without changing its own setting.
				if not party.inputs.raw_down(d,k) and not party.inputs.just(d,k):
					return
				party.set_pad(pad_index,options.deadzone+shift(k),options.bumpers)
			"y": party.set_pad(pad_index,options.deadzone,not options.bumpers)
			"x": party.set_pad(pad_index,16,false)
			"b","start":
				party.save()
				change("settings")
				return
			_: return
		party.sound.play("click")
		return
	if page=="creator" and party.devices[profile_index]!=d:
		return
	if d!=host and page!="pause" and not (page=="creator" and party.devices[profile_index]==d):
		return
	if page=="pause" and not d in party.devices:
		return
	var dir=shift(k)
	if dir!=0:
		party.sound.play("click")
	match page:
		"quick":
			if k=="b":
				change("lobby")
			elif k=="y":
				trio=not trio
				party.sound.play("click")
			elif k in ["left","right"]:
				quick_size=clampi(quick_size+dir,party.minimum(),8)
			elif k in ["up","down"]:
				party.settings.skill=posmod(party.settings.skill+dir,3)
			elif k in ["a","start"]:
				if Store.LOST in party.devices:
					release_lost()
				if party.all_ready():
					playlist=quick_games()
					quick=true
					party.save()
					party.sound.play("go")
					start_series()
		"creator":
			if k in ["rb","lb"]:
				category=posmod(category+dir,GROUPS.size())
				cursor=0
			elif k in ["up","down"]:
				cursor=posmod(cursor+dir,GROUPS[category].size())
			elif k in ["left","right"]:
				var key=GROUPS[category][cursor]
				draft[key]=posmod(draft[key]+dir,choices[key].size())
			elif k=="x":
				for key in choices:
					draft[key]=randi_range(0,choices[key].size()-1)
				party.sound.play("squawk")
			elif k=="y":
				draft=Rig.preset(profile_index)
			elif k in ["a","start"]:
				party.profiles[profile_index]=draft.duplicate()
				party.save()
				party.sound.play("ready")
				change("lobby")
				toast("Saved P%d's look"%(profile_index+1) if party.save_ok else "Couldn't save to disk")
				return
			elif k=="b":
				change("lobby")
				return
			ui.refresh()
		"settings":
			if k=="y":
				pad_index=maxi(0,party.devices.find(host))
				change("pads")
			elif k in ["up","down"]:
				cursor=posmod(cursor+dir,SETTINGS.size())
			elif k in ["left","right","a"]:
				var key=SETTINGS[cursor]
				if key=="pack":
					party.settings.pack=1-party.settings.pack
					party.sound.play("bounce")
				elif cursor<4:
					party.settings[key]=clampi(party.settings[key]+(1 if k=="a" else dir),0,10)
					if key=="ambient":
						party.sound.preview_room()
					else:
						party.sound.play(["pickup","squawk","ready"][cursor])
				else:
					party.settings[key]=not party.settings[key]
					if key=="fullscreen":
						DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if party.settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
			elif k in ["b","start"]:
				party.save()
				if is_instance_valid(world):
					world.reduced=party.settings.reduced
					world.fx.reduced=world.reduced
					for entry in world.actors:
						entry[0].reduced=world.reduced
					world.flashes=party.settings.flashes
				change(previous)
		"select":
			if k in ["up","down","left","right","lb","rb"]:
				var jump=3 if k in ["up","down"] else 1
				if selection==0 and k=="down":
					jump=1
				elif selection in [1,2,3] and k=="up":
					selection=0
					jump=0
				if k in ["lb","rb"]:
					jump=6
					if selection==0:
						selection=1
					if selection+dir*6>games.size() or selection+dir*6<1:
						selection=1+(selection-1)%6 if dir>0 else mini(games.size(),(games.size()-1)/6*6+(selection-1)%6+1)
						jump=0
				selection=posmod(selection+dir*jump,games.size()+1)
				ui.refresh()
			elif k=="x":
				selection=0
				preset=0
				cursor=posmod(cursor+1,lengths.size())
			elif k=="y":
				if selection==0:
					if queue_ids.is_empty():
						preset=posmod(preset+1,SETS.size())
					else:
						queue_ids.clear()
				elif selection in queue_ids:
					queue_ids.erase(selection)
				else:
					queue_ids.append(selection)
				party.sound.play("ready" if selection in queue_ids else "click")
			elif k=="start" and not queue_ids.is_empty():
				playlist=[]
				for id in queue_ids:
					playlist.append(games[id-1])
				start_series()
			elif k=="b":
				change("lobby")
			elif k in ["a","start"]:
				if games.is_empty():
					return
				playlist=[]
				if selection==0 and preset>0:
					playlist=curated()
				elif selection==0:
					playlist=games.duplicate()
					playlist.shuffle()
					playlist.resize(lengths[cursor])
				else:
					playlist=[games[selection-1]]
				start_series()
		"guide":
			if k=="b":
				change("quick" if quick else "select",1)
			elif k in ["left","right"] and current.mode=="Solo":
				solo=posmod(solo+dir,count)
			elif k=="y":
				ui.lesson.skip()
				party.sound.play("click")
			elif k in ["a","start","x"]:
				training=k=="x"
				launch()
		"pause":
			if k in ["up","down"]:
				cursor=posmod(cursor+dir,5 if training else 4)
			elif k=="y" and training:
				end_practice()
			elif k=="b" or k=="start" or k=="a" and cursor==0:
				resume()
			elif k=="a":
				match cursor:
					1: launch()
					2:
						previous="pause"
						change("settings")
					3: home()
					4: end_practice()
		"report":
			if k in ["a","start"]:
				if training:
					training=false
					change("guide")
				elif stage+1<playlist.size():
					stage+=1
					prepare()
				else:
					champion=range(count).filter(func(i): return points[i]==points.slice(0,count).max() and points[i]>0)
					change("final")
			elif k=="y" and (training or playlist.size()==1):
				training=false
				change("select",1)
			elif k=="y" and stage+1<playlist.size():
				stage+=1
				prepare()
				launch()
			elif k=="x" and (training or playlist.size()==1):
				if not training:
					points.fill(0)
				launch()
			elif k=="b":
				home()
		"final":
			if k in ["a","start","y"]:
				start_series()
				if k=="y":
					launch()
			elif k=="x":
				change("select",1)
			elif k=="b":
				home()
		"quit":
			if k=="b":
				host=Store.BOT
				change("lobby")
			elif k=="a":
				get_tree().quit()

func lobby(d:int,k:String):
	var i=party.devices.find(d)
	if i<0 and k in ["a","start","x","y"]:
		i=party.join(d)
		if i<0:
			return
		party.sound.play("ready")
		if host==Store.BOT:
			host=d
		if k=="a":
			ui.refresh()
			return
	elif i<0:
		if k=="b" and host==Store.BOT:
			host=d
			change("quit")
		return
	if host==Store.BOT or not host in party.devices:
		host=d
	if k=="a":
		party.ready[i]=not party.ready[i]
		party.sound.play("ready")
	elif k=="lb":
		moving=d
		change("seats",i)
		return
	elif k=="y":
		profile_index=i
		category=0
		draft=party.profiles[i].duplicate()
		change("creator")
		return
	elif k=="b":
		party.drop(d)
		if d==host:
			host=Store.BOT
			for pad in party.devices:
				if not pad in [Store.BOT,Store.LOST]:
					host=pad
					break
	elif d==host:
		if k in ["left","right"]:
			party.settings.slots=clampi(party.settings.slots+shift(k),party.minimum(),8)
		elif k=="rb":
			if not party.all_ready():
				toast("Press A to ready up or reclaim a missing seat")
				return
			quick_size=party.minimum()
			change("quick")
			return
		elif k in ["up","down"]:
			party.settings.skill=posmod(party.settings.skill+shift(k),3)
		elif k=="x":
			previous="lobby"
			change("settings")
			return
		elif k=="back":
			change("quit")
			return
		elif k=="start":
			if Store.LOST in party.devices:
				release_lost()
			if party.all_ready():
				party.save()
				party.sound.play("go")
				change("select",1)
				return
			toast("Each joined player must press A to get ready")
	ui.refresh()

func quick_games()->Array:
	return resolve_ids(["glitter","kittens","office"] if trio else ["glitter","office"])

func release_lost():
	reclaim=-1
	for i in 8:
		if party.devices[i]==Store.LOST:
			party.devices[i]=Store.BOT

func curated()->Array:
	return resolve_ids(SETS[preset][1])

func resolve_ids(ids:Array)->Array:
	var result=[]
	for id in ids:
		for d in games:
			if d.id==id:
				result.append(d)
	return result if not result.is_empty() else games.duplicate()

func start_series():
	points.resize(8)
	points.fill(0)
	stage=0
	# Keep the roster identical across every round in a tournament.
	count=quick_size if quick else party.settings.slots
	for data in playlist:
		count=maxi(count,data.min)
	if count%2==1 and playlist.any(func(data): return data.mode=="Teams"):
		count+=1
	prepare()

func prepare():
	training=false
	current=playlist[stage]
	solo=posmod(count-1+stage,count)
	change("guide")

func cleanup():
	if is_instance_valid(world):
		world.queue_free()
	world=null
	get_tree().paused=false

func launch():
	cleanup()
	world=current.script.new()
	world.process_mode=Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	world.setup(party,current,count,solo)
	world.reset_physics_interpolation()
	world.completed.connect(result)
	countdown=3.0
	get_tree().paused=true
	change("countdown")
	party.sound.play("tick")

func result(winners:Array,details:String):
	champion=winners.duplicate()
	metrics=world.scores.duplicate()
	summary=details
	if not training:
		for i in champion:
			points[i]+=1
	var won=champion.any(func(i):return not party.is_bot(i))
	party.sound.play("win" if won else "fail")
	party.sound.play("whoop" if won else "groan",.65)
	if won and not training:
		party.sound.play("crowd",.71)
	cleanup()
	change("report")

func end_practice():
	cleanup()
	training=false
	change("guide")

func pause_round():
	get_tree().paused=true
	change("pause")

func resume():
	# Keep LOST slots reserved while the CPU controls them.
	get_tree().paused=countdown>0
	change("countdown" if countdown>0 else "play")

func home():
	release_lost()
	cleanup()
	training=false
	change("lobby")
