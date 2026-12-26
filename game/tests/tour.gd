extends Node
## Opt-in integration test through the same InputEvent route and main scene as play.
var game
var driver
var driven_ticks=[0,0]
var active=false
var failed=0
var checks=0
var args=OS.get_cmdline_user_args()
var shots=false
var output=""
var start_ms=0
const A=JOY_BUTTON_A
const B=JOY_BUTTON_B
const X=JOY_BUTTON_X
const Y=JOY_BUTTON_Y
const START=JOY_BUTTON_START
const R=JOY_BUTTON_DPAD_RIGHT
const L=JOY_BUTTON_DPAD_LEFT
const D=JOY_BUTTON_DPAD_DOWN
const U=JOY_BUTTON_DPAD_UP
func check(cond:bool,msg:String):
	checks+=1
	if not cond:
		failed+=1
		printerr("CHECK FAILED: ",msg," on ",game.page)
		get_tree().quit(2)
func button(d:int,k:int,p:bool):
	var e=InputEventJoypadButton.new()
	e.device=d
	e.button_index=k
	e.pressed=p
	Input.parse_input_event(e)
func axis(d:int,k:int,v:float):
	var e=InputEventJoypadMotion.new()
	e.device=d
	e.axis=k
	e.axis_value=v
	Input.parse_input_event(e)
func frames(n:int):
	for i in n:
		await get_tree().physics_frame
func push(k:int,d:int=27):
	button(d,k,true)
	await frames(2)
	button(d,k,false)
	await frames(2)
func snap(name:String):
	if not shots:
		return
	if "--weekend" in args or "--custard" in args:
		await get_tree().process_frame
		RenderingServer.force_draw(true)
	else:
		await RenderingServer.frame_post_draw
	var img=get_viewport().get_texture().get_image()
	var path=output+"/Odd-Shift-"+name+".png"
	check(img.save_png(path)==OK,"Save "+path)
	print("SHOT ",path," ",img.get_size())
func run(main):
	game=main
	active="--active" in args
	process_mode=Node.PROCESS_MODE_ALWAYS
	shots="--shots" in args
	if shots:
		output=args[args.find("--shots")+1]
	start_ms=Time.get_ticks_msec()
	var party=game.party
	await frames(5)
	check(game.page=="lobby","Boot to lobby")
	check(game.games.size()>=2,"Registry populated")
	axis(119,0,.88)
	button(119,X,true)
	Input.flush_buffered_events()
	check(party.inputs.down(119,"x") and party.inputs.move(119).x>0,"Unjoined input present")
	game.connection(119,false)
	check(not party.inputs.down(119,"x") and party.inputs.move(119)==Vector2.ZERO,"Clear unjoined input on ID reuse")
	await push(A)
	await push(A,43)
	check(party.devices.slice(0,4)==[27,43,-99,-99],"Two noncontiguous pad IDs plus CPU seats")
	if shots and "--eight" in args:
		for side in 4:
			await push(R)
		party.settings.large=true
	if "--custard" in args:
		if "--eight" in args and not shots:
			for step in 4:
				await push(R)
		await custard_check()
		end()
		return
	if shots and "--weekend" in args:
		await weekend_shots()
		end()
		return
	await snap("Lobby")
	await push(Y)
	check(game.page=="creator","Open closet")
	await snap("Creator")
	await push(JOY_BUTTON_RIGHT_SHOULDER)
	await push(R)
	await snap("Eyes")
	await push(A)
	var saved=game.Store.new("user://verification.json")
	check(saved.profiles[0].eyes==1,"Reload edited eyes")
	await push(Y)
	await push(Y)
	await push(A)
	await push(X)
	check(game.page=="settings","Settings")
	await push(Y)
	check(game.page=="pads","Open controller lab")
	await push(JOY_BUTTON_RIGHT_SHOULDER)
	check(game.pad_index==1,"Inspect P2")
	await push(R)
	await push(Y)
	axis(43,0,.71)
	await frames(3)
	check(party.pads[1].deadzone==17 and party.pads[1].bumpers and party.pads[0].deadzone==16,"Isolate settings and ignore calibration stick")
	await snap("Controllers")
	axis(43,0,0)
	await push(B)
	var reload_pad=game.Store.new("user://verification.json")
	check(reload_pad.pads[1].bumpers and reload_pad.pads[1].deadzone==17,"Save P2 buttons")
	await push(Y)
	await push(JOY_BUTTON_RIGHT_SHOULDER)
	await push(X)
	await push(B)
	check(party.pads[1].deadzone==16 and not party.pads[1].bumpers,"Reset single seat")
	await push(L)
	await push(U)
	check(game.cursor==game.SETTINGS.find("pack"),"Sound style")
	await push(R)
	await snap("Settings")
	await push(B)
	check(game.Store.new("user://verification.json").settings.pack==1,"Audio style persisted")
	check(game.Store.new("user://verification.json").settings.effects==7,"Volume persisted")
	if not shots:
		var legacy=game.Store.new("user://legacy-test.json")
		legacy.settings.erase("pack")
		legacy.settings.voices=4
		legacy.profiles[7].eyes=15
		legacy.save()
		var upgraded=game.Store.new("user://legacy-test.json")
		check(upgraded.settings.pack==0 and upgraded.settings.voices==4 and upgraded.profiles[7].eyes==15,"Preserve old settings and eighth look")
		var ctrl=party.inputs
		button(43,X,true)
		button(43,X,false)
		Input.flush_buffered_events()
		check(not ctrl.down(43,"x") and ctrl.just(43,"x") and not ctrl.just(27,"x"),"Short tap isolated even with same-tick release")
		ctrl.clear()
		axis(27,0,.12)
		axis(43,1,-.96)
		Input.flush_buffered_events()
		check(ctrl.move(27)==Vector2.ZERO and ctrl.move(43)==Vector2.UP,"Radial inner and outer limits are independent")
		ctrl.clear()
		axis(43,1,0)
		axis(27,0,.23)
		await frames(2)
		check(party.settings.slots==4,"Stick drift ignored")
		axis(27,0,.72)
		await frames(2)
		for v in [.55,.62,.44,.70]:
			axis(27,0,v)
			await frames(2)
		check(party.settings.slots==5,"Stick jitter ignored")
		axis(27,0,-.91)
		await frames(2)
		check(party.settings.slots==4,"Stick reversal recognized")
		await frames(24)
		check(party.settings.slots==3,"Hold to repeat")
		axis(27,0,0)
		await frames(14)
		check(party.settings.slots==3,"Release stops repeat")
		await push(R)
		for i in 4:
			await push(R)
		check(party.settings.slots==8,"Expand to eight seats")
		for i in 6:
			await push(A,i)
		check(party.occupied().size()==8 and party.all_ready(),"All eight distinct pads ready")
		for i in 6:
			await push(B,i)
		for i in 4:
			await push(L)
	if active and "--eight" in args:
		for i in 4:
			await push(R)
		check(party.settings.slots==8,"Eight-seat active replay")
	if "--fresh" in args or "--weekend" in args:
		check(not shots and active,"Use --verify --active --fresh or --weekend")
		if "--odd" in args:
			await push(R)
		else:
			await push(L)
			await push(L)
		check(party.settings.slots==(5 if "--odd" in args else 2),"Requested roster before CPU fill")
		if "--reduced" in args:
			party.settings.reduced=true
			party.settings.flashes=false
	await push(START)
	check(game.page=="select","Game picker")
	await snap("Picker")
	if game.games.size()>6:
		await push(JOY_BUTTON_RIGHT_SHOULDER)
		check(game.selection==7,"Page 2")
		await snap("Picker2")
		var pages=ceili(game.games.size()/6.0)
		for page in range(2,pages):
			await push(JOY_BUTTON_RIGHT_SHOULDER)
			check(game.selection==1+6*page,"Page "+str(page+1))
			await snap("Picker"+str(page+1))
		for page in range(1,pages):
			await push(JOY_BUTTON_LEFT_SHOULDER)
		await push(L)
	await push(Y)
	var set_ids=game.Registry.WEEKEND
	if "--fresh" in args:
		for step in game.SETS.size():
			if game.SETS[game.preset][1]==game.Registry.OVERTIME:
				break
			await push(Y)
		set_ids=game.Registry.OVERTIME
	check(game.curated().map(func(d):return d.id)==set_ids,"Latest set in order")
	await snap("Fresh")
	await push(A)
	check(game.current.id==set_ids[0] and game.playlist.size()==set_ids.size(),"New set from main banner")
	if "--fresh" in args or "--weekend" in args:
		await fresh_set(set_ids)
		end()
		return
	await push(B)
	if shots:
		await push(Y)
		await push(Y)
		await snap("Together")
		await push(X)
		await push(X)
		await push(X)
		await push(X)
	if not shots:
		await push(Y)
		await push(A)
		check(game.playlist.map(func(d):return d.id)==["glitter","fishing","office"],"Curated first night")
		await push(B)
		await push(Y)
		await push(A)
		check(game.playlist.size()==game.games.filter(func(d):return d.mode=="Co-op").size() and game.playlist.all(func(d):return d.mode=="Co-op"),"Curated co-op")
		await push(B)
		await push(X)
		await push(R)
		await push(Y)
		await push(R)
		await push(Y)
		await push(START)
		check(game.playlist.size()==2 and game.playlist[0].id=="shadow" and game.playlist[1].id=="glitter","Custom queue order")
		await push(B)
		await push(U)
		await push(Y)
		check(game.queue_ids.is_empty(),"Clear playlist")
	await push(R)
	await push(A)
	check(game.page=="guide","Tutorial")
	await snap("Tutorial")
	await push(Y)
	check(game.ui.lesson.phase==1 and game.ui.lesson.manual,"Step through demonstration")
	await push(Y)
	await push(Y)
	check(not game.ui.lesson.manual,"Back to automatic loop")
	if game.current.mode=="Solo":
		await push(R)
		check(game.solo==0,"Human solo assignment")
		await push(L)
		check(party.is_bot(game.solo),"Bot solo assignment")
	if shots:
		for i in game.games.size():
			if i>0:
				await push(B)
				await push(R)
				await push(A)
			check(game.current.id==game.games[i].id,"Picker order")
			if "--lessons" in args:
				var demo=game.ui.lesson
				demo.manual=true
				for j in 3:
					demo.seconds=2*j+1.37
					demo.advance(0)
					await frames(2)
					await snap("Demo-"+game.current.id+"-"+str(j))
			if "--film" in args and game.current.id in ["shadow","glitter","office","reactor"]:
				var demo=game.ui.lesson
				demo.manual=true
				for j in 60:
					demo.seconds=j*.10
					demo.advance(0)
					await frames(1)
					await snap("Film-"+game.current.id+"-%03d"%j)
			await push(A)
			if i==0 or "--goals" in args:
				await frames(19)
				await snap("Countdown" if i==0 else "Goal-"+game.current.id)
			await push(START)
			check(game.page=="play","Skip countdown")
			var timings={"train":191,"exam":110,"magnet":95,"pinball":124,"kaiju":78,"seated":221,"disco":420,"planet":112,"taxes":75,"dating":314,"grapple":133,"stamp":2040,"kittens":131,"vacuum":60,"turf":650,"curling":138,"putt":170,"mirror":104,"raft":152}
			if game.current.id in timings:
				set_driver()
				for frame in timings[game.current.id]:
					scripted_input(frame)
					await frames(1)
				release_pads()
			else:
				axis(27,0,1.0)
				axis(43,0,-1.0)
				await frames(23)
				await push(A)
				await push(X,43)
				await frames(19)
				axis(27,0,0.0)
				axis(43,0,0.0)
				await frames({"glitter":123,"shadow":5,"office":61,"reactor":94,"button":178,"dating":102,"taxes":64,"slice":35,"taxi":114}.get(game.current.id,63))
			await snap(game.current.id.capitalize().replace(" ",""))
			if "--boards" in args and i==game.games.size()-1:
				await until_result()
				await frames(3)
				await snap("Report")
				await push(A)
				await snap("Final")
				break
			game.cleanup()
			game.change("guide")
		await frames(4)
		end()
		return
	await push(X)
	await push(A)
	await push(START)
	await push(Y)
	check(game.page=="guide" and game.points.max()==0 and not game.training,"Cut practice short without affecting scores")
	await push(X)
	check(game.training and game.page=="countdown","Warm-up")
	await frames(187)
	check(game.page=="play","Real three-second countdown")
	axis(27,0,.95)
	axis(43,1,-1.0)
	button(27,A,true)
	await frames(2)
	check(game.world.stick(0).x>.8 and game.world.stick(1)==Vector2.UP,"Isolated axes")
	check(game.world.held(0) and not game.world.held(1),"Isolated actions")
	button(27,A,false)
	axis(27,0,0.0)
	axis(43,1,0.0)
	await push(START,43)
	check(game.page=="pause","P2 can pause")
	check(game.ui.models.is_empty(),"Pause hides HUD portraits")
	var frozen=game.world.elapsed
	await frames(45)
	check(game.world.elapsed==frozen,"Pause freezes clock")
	await push(D)
	await push(A)
	check(game.page=="countdown" and game.world.elapsed==0.0,"Restart")
	await push(START)
	game.connection(43,false)
	check(game.page=="pause" and party.devices[1]==party.LOST,"Unplug pauses")
	await push(A,71)
	check(party.devices[1]==71,"Reconnect with changed ID")
	await push(B)
	await until_result()
	check(game.points.max()==0,"Warm-up awards no wins")
	await push(A)
	await push(B)
	await push(L)
	await push(X)
	await push(A)
	check(game.playlist.size()==game.games.size(),"Full shuffle playlist")
	var expected=[]
	expected.resize(8)
	expected.fill(0)
	for i in game.playlist.size():
		check(game.stage==i and game.page=="guide","Stage advanced")
		check(game.ui.lesson.captions.size()==3 and not game.ui.lesson.get_script().resource_path.ends_with("preview.gd"),"Distinct animated lesson")
		for tip in 3:
			await push(Y)
			check(game.ui.lesson.phase==(tip+1)%3,"Change teaching step")
		await push(A)
		await push(START)
		check(game.page=="play","Start from guide")
		check(game.world.n==party.settings.slots,"Roster")
		await until_result()
		for j in game.champion:
			check(j>=0 and j<game.count,"Winner in range")
			expected[j]+=1
		check(game.points==expected,"Tournament points exactly match winners")
		await push(A)
	check(game.page=="final","Final board")
	await push(Y)
	check(game.page=="countdown" and game.points.max()==0,"Quick tournament restart")
	await push(A)
	await push(START)
	await push(U)
	await push(A)
	check(game.page=="lobby","Returned to lobby from pause")
	await push(START)
	await push(R)
	await push(A)
	await push(A)
	await push(START)
	await until_result()
	await push(A)
	check(game.page=="final","Single standings")
	await push(A)
	check(game.page=="guide" and game.stage==0 and game.points.max()==0,"Rematch reset")
	await push(B)
	await push(B)
	check(game.page=="lobby","Return to lobby")
	await push(B,71)
	await push(B)
	for code in [KEY_SPACE, KEY_F]:
		for pressed in [true,false]:
			var e=InputEventKey.new()
			e.keycode=code
			e.pressed=pressed
			Input.parse_input_event(e)
			await frames(2)
	check(party.devices.slice(0,2)==[-1,-2],"Two independent keyboard layouts")
	check(party.all_ready(),"Keyboard lobby ready")
	await push(A,27)
	check(party.occupied().size()==3,"Pads plus keyboards")
	party.settings.slots=3
	game.playlist=game.games.filter(func(d):return d.mode=="Teams")
	game.start_series()
	check(game.count==4 and party.is_bot(3),"Odd team slots filled for entire tournament")
	game.home()
	end()
func fresh_set(ids:Array):
	# Enter through the banner, cycle all lesson steps and practise each title
	# before scoring. Four seats are required by the one-versus-crew game.
	var roster=6 if "--odd" in args else 4
	if "--weekend" in args:
		roster=5 if "--odd" in args else 2
	var expected=[0,0,0,0,0,0,0,0]
	for idx in ids.size():
		var id=ids[idx]
		check(game.current.id==id and game.count==roster and game.stage==idx,"Stable balanced roster "+id)
		check(game.ui.lesson.captions.size()==3 and game.current.has("objective"),"Lesson and score target "+id)
		for j in 3:
			await push(Y)
			check(game.ui.lesson.phase==(j+1)%3,"Controller advances lesson "+id)
		if game.current.mode=="Solo":
			for j in roster:
				if game.solo==0:
					break
				await push(R)
			check(game.solo==0 and game.ui.role_label(0)=="VACUUM","P1 takes the nozzle")
		await push(X)
		await push(A)
		check(game.page=="play" and game.training,"Unscored rehearsal "+id)
		set_driver()
		for tick in 50:
			scripted_input(tick)
			await get_tree().physics_frame
		release_pads()
		await push(START,43)
		await push(Y)
		check(game.page=="guide" and game.points==expected,"Return without awards "+id)
		await push(A)
		await push(START)
		check(game.world.n==roster and not game.training,"Start scored round "+id)
		await until_result()
		for i in game.champion:
			expected[i]+=1
		check(game.points==expected,"One win per winning seat "+id)
		await push(A)
	check(game.page=="final","Complete fresh set")
	await push(A)
	check(game.page=="guide" and game.points.max()==0 and game.stage==0,"Replay new set")
	print("FRESH PASS seats=",roster," reduced=",game.party.settings.reduced," results=",expected)

func set_driver():
	var id=game.current.id
	driver=preload("res://tests/drivers/index.gd").for_game(id)
	driven_ticks=[0,0]

func scripted_input(frame:int):
	for i in 2:
		var intent=driver.drive(game.world,i,frame)
		var device=game.party.devices[i]
		axis(device,0,intent[0].x)
		axis(device,1,intent[0].y)
		button(device,A,intent[1])
		button(device,X,intent[2])
		if intent[0].length()>.22 or intent[1] or intent[2]:
			driven_ticks[i]+=1

func auto_drive(frame:int):
	var g=game.world
	for seat in 2:
		var device=game.party.devices[seat]
		if g.meta_info.id=="reactor":
			var w=g.crew[seat]
			var pad=g.PADS[g.deliveries%2]
			var target=pad.x
			var jump=pad.y<500 and w.position.y>620 and abs(w.position.x-target)<73
			if seat==1:
				target=g.STATION.x if g.carrier!=seat else g.CONSOLE.x
				jump=w.position.y>620 and (abs(w.position.x-target)<61 or g.carrier==seat)
				if g.carrier==seat and w.is_on_floor() and w.position.x>380:
					jump=true
			var left=w.position.x>target+12
			var right=w.position.x<target-12
			for row in [[L,left],[R,right],[A,jump],[X,frame%90<51]]:
				button(device,row[0],row[1])
		elif g.meta_info.id=="chefs":
			var cook=g.crew[seat]
			var ticket=g.orders[seat]
			var target=g.STOVES[seat]
			var ingredient=ticket.wants[seat]
			if not ticket.needs(ingredient) and not ticket.full():
				for item in ticket.wants:
					if ticket.needs(item):
						ingredient=item
						break
			if ticket.needs(ingredient) and cook.item!=ingredient:
				target=g.PANTRIES[ingredient]
			var use=target.distance_to(cook.position)<123 and frame%17==0
			for stove in g.STOVES:
				if (cook.position.x-stove.x)*(target.x-stove.x)<0 and abs(cook.position.x-stove.x)<184:
					if cook.position.y<592:
						target=Vector2(cook.position.x,640)
					else:
						target=Vector2(stove.x+signf(target.x-stove.x)*117,616)
					break
			var threshold=100 if target in g.PANTRIES or target in g.STOVES else 24
			var move=cook.position.direction_to(target) if target.distance_to(cook.position)>threshold else Vector2.ZERO
			axis(device,0,move.x)
			axis(device,1,move.y)
			button(device,A,use and not ticket.full())
			button(device,X,ticket.full())
		elif frame%20==1:
			var angle=float(frame)*.021+seat*PI
			axis(device,0,cos(angle))
			axis(device,1,sin(angle))
			button(device,A,(frame+20*seat)%60<22)
			button(device,X,(frame+20*seat)%120<40)

func release_pads():
	for seat in 2:
		var d=game.party.devices[seat]
		for key in [A,X,L,R]:
			button(d,key,false)
		axis(d,0,0)
		axis(d,1,0)

func validate_scores():
	var data=game.current
	var best=game.metrics.max()
	var valid=range(game.count).filter(func(i): return game.metrics[i]==best)
	if data.mode=="Free":
		if data.id=="taxi":
			check(game.champion.size()==1 and game.champion[0] in valid,"Taxi breaks ties on progress")
		else:
			check(game.champion==valid or best==0 and game.champion.is_empty(),"%s winners equal score leaders"%data.id)
	if data.mode=="Solo":
		var no_stomp=data.id in ["kaiju","vacuum","custard"] and game.champion.is_empty() and best==0
		check(no_stomp or game.champion==[game.solo] or game.champion==range(game.count).filter(func(i): return i!=game.solo),"Solo or entire crew wins, with inactive giant void")
	if data.mode=="Co-op":
		check(game.champion.is_empty() or game.champion.size()==game.count,"Entire team shares co-op outcome")
	if data.mode=="Teams":
		check(game.champion==valid or best==0 and game.champion.is_empty(),"All members of winning side earn a point")
	if data.id=="chefs":
		check(game.champion.size()==game.count,"Two simulated pads help fill all the tickets")
	if data.id=="reactor":
		check(game.champion.size()==game.count,"Two simulated pads repair the reactor together")

func until_result():
	if active:
		set_driver()
	for i in 6100:
		if game.page=="report":
			break
		if active:
			scripted_input(i)
		elif not game.training:
			auto_drive(i)
		await get_tree().physics_frame
	release_pads()
	if active:
		check(driven_ticks.min()>0,"Both pads acted in "+game.current.id)
		print("DEVICE_INPUT ",game.current.id," active frames ",driven_ticks)
	if not game.training:
		validate_scores()
	check(game.page=="report","Round finished")
	print("RESULT ",game.current.id," scores=",game.metrics," winners=",game.champion," training=",game.training," points=",game.points)
func end():
	game.party.sound.silence()
	OS.delay_msec(100)
	print("TOUR ",("PASS" if not failed else "FAIL")," checks=",checks," games=",game.games.size()," ticks=",Engine.get_physics_frames()," ms=",Time.get_ticks_msec()-start_ms)
	get_tree().quit(0 if not failed else 2)

func weekend_shots():
	await push(START)
	await push(Y)
	check(game.curated().map(func(d):return d.id)==game.Registry.WEEKEND,"Weekend banner")
	await frames(27)
	await snap("Set")
	await push(A)
	for id in game.Registry.WEEKEND:
		check(game.current.id==id and game.page=="guide","Weekend demo "+id)
		for j in 3:
			await frames(79 if j==0 else 119)
			check(game.ui.lesson.phase==j,"Watch tip "+id)
			await snap(id+"-Demo-"+str(j))
		await push(A)
		await frames(20)
		await snap(id+"-Goal")
		await push(START)
		set_driver()
		for tick in 3800:
			if game.page=="report":
				break
			scripted_input(tick)
			await get_tree().physics_frame
			if tick in [90,184,318,561]:
				await snap(id+"-Play-"+str(tick))
			elif tick%130==0:
				RenderingServer.force_draw(true)
		release_pads()
		check(game.page=="report" and driven_ticks.min()>0,"Finish "+id)
		validate_scores()
		print("RESULT ",id," scores=",game.metrics," points=",game.points)
		await frames(30)
		await snap(id+"-Results")
		await push(A)
	check(game.page=="final","Weekend podium")
	await frames(31)
	await snap("Podium")

# Installed-build smoke from the normal lobby. Two independent controller IDs.
func custard_check():
	seed(3035)
	await push(START)
	check(game.page=="select","Open picker")
	var id=game.games.find_custom(func(d):return d.id=="custard")
	check(id>=0,"Custard in catalogue")
	for step in game.games.size()-id:
		await push(L)
	await snap("Picking")
	await push(A)
	check(game.page=="guide" and game.current.id=="custard","Select pie duel")
	check(game.count==(8 if "--eight" in args else 4),"Scalable crew")
	for tip in 3:
		await frames(76 if tip==0 else 1)
		check(game.ui.lesson.phase==tip,"Pie lesson step")
		await snap("Lesson-"+str(tip))
		await push(Y)
	check(game.party.is_bot(game.solo),"Catcher starts on CPU")
	await push(X)
	await push(START)
	check(game.training and game.page=="play","Pie rehearsal")
	axis(27,0,.93)
	axis(43,0,-.93)
	await frames(5)
	var g=game.world
	check(g.stations[0].aim>g.stations[0].home and g.stations[1].aim<g.stations[1].home,"Opposite independent aim")
	button(27,A,true)
	button(43,X,true)
	await frames(1)
	check(g.deliveries==2 and not g.stations[0].curve and g.stations[1].curve,"Straight and curl on first tick")
	await frames(8)
	release_pads()
	await snap("Practice")
	await push(START,43)
	check(game.page=="pause","Pause from P2")
	await push(Y)
	check(game.page=="guide" and game.points.max()==0,"Practice has no awards")
	await push(R)
	check(game.solo==0 and game.ui.role_label(0)=="CATCHER","P1 takes tray")
	await push(A)
	await push(START)
	g=game.world
	check(game.page=="play" and not game.training,"Scored pie duel")
	var start=g.x
	axis(27,0,-1)
	button(27,A,true)
	await frames(1)
	check(g.x<start and g.dash>0 and g.reload>0,"Dash moves on first tick")
	release_pads()
	await frames(12)
	button(27,X,true)
	await frames(1)
	check(g.wide,"Wide tray engages on first tick")
	release_pads()
	set_driver()
	for tick in 1760:
		if game.page=="report":
			break
		scripted_input(tick)
		await get_tree().physics_frame
		if shots and tick in [6,45,65,135,289,541]:
			await snap("Court-"+str(tick))
	release_pads()
	check(game.page=="report" and driven_ticks.min()>0,"Real inputs through report")
	validate_scores()
	var total=(game.count-1)*7
	check(game.metrics[0]+game.metrics[1]==total,"Every pie accounted for")
	check(game.champion==([0] if game.metrics[1]*2<total else range(1,game.count)),"Pie target and winners")
	for i in game.count:
		check(game.points[i]==int(i in game.champion),"Team awards")
	await frames(35)
	await snap("Payout")
	print("CUSTARD PASS scores=",game.metrics," winners=",game.champion," actions=",driven_ticks)
	await push(X)
	check(game.page=="countdown" and game.points.max()==0,"One-click rematch")
