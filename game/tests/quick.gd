extends "res://tests/tour.gd"
# Run with --verify --quick. Only simulated pad events and the engine's
# connection signal drive the series. Capture is optional and separate.
const LB=JOY_BUTTON_LEFT_SHOULDER
const RB=JOY_BUTTON_RIGHT_SHOULDER

func picture(name:String):
	if not shots:
		return
	await frames(8)
	await get_tree().process_frame
	RenderingServer.force_draw(true)
	var img=get_viewport().get_texture().get_image()
	check(img.save_png(output+"/"+name+".png")==OK,"Capture "+name)

func run(main):
	game=main
	active=true
	process_mode=Node.PROCESS_MODE_ALWAYS
	shots="--shots" in args
	if shots:
		output=args[args.find("--shots")+1]
	start_ms=Time.get_ticks_msec()
	var p=game.party
	await frames(9)
	await push(A)
	check(game.host==27 and p.devices[0]==27 and p.occupied().size()==1,"Host joins")
	await push(A,43)
	check(p.all_ready() and p.devices[1]==43,"Second pad joins independently")
	if "--large" in args:
		await push(X)
		for j in 4:
			await push(D)
		await push(A)
		await push(B)
		check(p.settings.large,"Large type")
	await picture("01-Lobby")
	await push(RB,43)
	check(game.page=="lobby","P2 cannot start without host")
	await push(LB,43)
	check(game.page=="seats" and game.cursor==1,"P2 selects seat")
	await push(L)
	check(game.cursor==1,"Seat choice ignores unrelated pad")
	await push(L,43)
	await picture("02-Swap")
	var looks=p.profiles.duplicate(true)
	await push(A,43)
	check(game.page=="lobby" and p.devices.slice(0,2)==[43,27] and game.host==27,"Controller swap")
	check(p.profiles==looks and p.all_ready(),"Keep profiles and ready states")
	await push(LB)
	await push(L)
	await push(A)
	check(p.devices.slice(0,2)==[27,43],"Restore pair")
	await push(RB)
	check(game.page=="quick" and game.quick_size==2,"No unwanted bots")
	await picture("03-Quick")
	await push(R)
	await push(U)
	check(game.quick_size==3 and p.settings.skill==0,"Add Mellow CPU")
	await picture("04-CPU")
	await push(L)
	await push(D)
	await push(Y)
	check(game.quick_games().map(func(d):return d.id)==["glitter","office"],"Short choice")
	await picture("05-Duel")
	var short="--duel" in args
	if not short:
		await push(Y)
	await push(A)
	var ids=["glitter","office"] if short else ["glitter","kittens","office"]
	check(game.playlist.map(func(d):return d.id)==ids and game.count==2,"Queue exact games")
	check(game.Store.new("user://verification.json").settings.slots==4,"Keep regular roster")
	var points=[0,0,0,0,0,0,0,0]
	for idx in ids.size():
		var id=ids[idx]
		check(game.page=="guide" and game.current.id==id and not game.ui.lesson.manual,"Watch "+id)
		await frames(124)
		check(game.ui.lesson.phase==1,"Auto tip "+id)
		await push(Y)
		check(game.ui.lesson.manual and game.ui.lesson.phase==2,"Tip button "+id)
		await picture(id+"-Guide")
		await push(A)
		await push(A)
		check(game.page=="play" and game.world.n==2 and not game.training,"Scored pair "+id)
		if idx==0:
			await unplug()
		set_driver()
		for tick in 3600:
			if game.page=="report":
				break
			scripted_input(tick)
			await get_tree().physics_frame
			if tick==202:
				await picture(id+"-Play")
		release_pads()
		check(game.page=="report" and driven_ticks.min()>0,"Both active "+id)
		validate_scores()
		for i in game.champion:
			points[i]+=1
		check(game.points==points,"Standings "+id)
		print("RESULT ",id," scores=",game.metrics," wins=",points," driven=",driven_ticks)
		await push(A)
	check(game.page=="final","Podium")
	await picture("06-Final")
	await push(A)
	check(game.page=="guide" and game.current.id=="glitter" and game.points.max()==0,"A rematch")
	check(game.count==2 and p.devices.slice(0,2)==[27,43] and game.playlist.map(func(d):return d.id)==ids,"Preserve pair and length")
	await push(A)
	await push(START)
	await push(START,43)
	check(game.page=="pause","Second pad pauses replay")
	await push(U)
	await push(A)
	check(game.page=="lobby" and p.settings.slots==4 and not game.quick,"Restore regular lobby")
	await push(RB)
	await push(R)
	await push(A)
	check(game.count==3 and p.is_bot(2),"Launch with opt-in CPU")
	await push(B)
	await push(B)
	check(game.page=="lobby","Back via preview")
	print("QUICK ",("PASS" if not failed else "FAIL")," ids=",ids," reconnect, seat swap, CPU cover and rematch")
	end()

func unplug():
	var p=game.party
	axis(43,0,1)
	await frames(3)
	check(game.world.stick(1).x>.9 and game.world.stick(0)==Vector2.ZERO,"Separate inputs")
	Input.joy_connection_changed.emit(43,false)
	var before=game.world.elapsed
	await frames(20)
	check(game.page=="pause" and game.world.elapsed==before and p.inputs.move(43)==Vector2.ZERO,"Unplug stops and clears")
	await picture("07-Reconnect")
	await push(B)
	await frames(22)
	check(game.page=="play" and game.world.cpu(1) and game.world.elapsed>before,"CPU cover")
	Input.joy_connection_changed.emit(71,true)
	await push(A,71)
	check(game.page=="pause" and p.devices[1]==71,"Reclaim after CPU cover")
	await push(B,71)
	check(not game.world.cpu(1) and game.page=="play","Replacement controls seat")
	Input.joy_connection_changed.emit(27,false)
	Input.joy_connection_changed.emit(71,false)
	check(game.reclaim==0 and p.devices.count(p.LOST)==2,"Two missing controllers")
	Input.joy_connection_changed.emit(43,true)
	await push(R,43)
	check(game.reclaim==1,"Select second vacant seat first")
	await picture("08-Choose")
	await push(A,43)
	check(game.host==43 and p.devices[1]==43 and game.reclaim==0,"P2 rejoins first and inherits host")
	Input.joy_connection_changed.emit(27,true)
	await push(A)
	check(game.host==43 and p.devices[0]==27,"P1 returns without stealing host")
	Input.joy_connection_changed.emit(43,false)
	await push(B)
	check(game.host==27 and game.page=="play","Remaining pad can host during substitution")
	Input.joy_connection_changed.emit(43,true)
	await push(A,43)
	check(p.devices.slice(0,2)==[27,43] and p.all_ready(),"Restore both assignments")
	await push(B)
	check(game.page=="play","Resume")
