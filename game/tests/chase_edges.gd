extends SceneTree
var party
var game
var failed=0
var count=0

func _initialize():
	call_deferred("start")

func verify(flag,msg):
	count+=1
	if not flag:
		failed+=1
		printerr("CHECK FAILED ",msg)

func down(d,key,press):
	var e=InputEventJoypadButton.new()
	e.device=d
	e.button_index=key
	e.pressed=press
	party.inputs.feed(e)

func axis(d,x):
	var e=InputEventJoypadMotion.new()
	e.device=d
	e.axis=JOY_AXIS_LEFT_X
	e.axis_value=x
	party.inputs.feed(e)

func run_frames(n=1):
	for j in n:
		game.tick(1.0/60)
		party.inputs.clear()

func start_game(id,n,solo):
	var mod=load("res://games/%s/main.gd"%id)
	party.inputs.reset()
	seed(77)
	game=mod.new()
	root.add_child(game)
	game.setup(party,mod.info(),n,solo)
	game.active=true

func check_seats(n):
	start_game("seated",n,n-1)
	var a=game.aisle[0]
	var b=game.aisle[1]
	var start=a.x
	axis(13,1)
	run_frames()
	verify(a.x>start and b.x==start,"First frame move only P1")
	down(13,JOY_BUTTON_A,true)
	run_frames()
	verify(a.v>600,"Dash immediate")
	var prev=a.x
	down(13,JOY_BUTTON_X,true)
	run_frames()
	verify(a.x==prev and a.v==0,"Sit cancels active dash in one tick")
	run_frames(25)
	down(13,JOY_BUTTON_X,false)
	down(13,JOY_BUTTON_A,false)
	run_frames()
	verify(a.x>prev,"Release sit moves in one tick")
	while a.cool>.13:
		run_frames()
	down(13,JOY_BUTTON_A,true)
	run_frames()
	down(13,JOY_BUTTON_A,false)
	run_frames(9)
	verify(a.v>600,"Dash buffered before cooldown ends")
	while game.mode!=game.WATCH:
		run_frames()
	run_frames(9)
	verify(game.caught<=n-2,"No penalty during first grace frames")
	run_frames(35)
	verify(a.caught and not b.caught,"Pushing during red penalizes only moving pad")
	var score=game.scores[0]
	run_frames(32)
	verify(score==game.scores[0] and game.scores[1]==0,"No repeat penalty and no idle credit")
	game.free()

func check_kaiju(n):
	start_game("kaiju",n,0)
	var crew=game.crew[1]
	var old=crew.body.position
	axis(13,-1)
	axis(29,1)
	down(13,JOY_BUTTON_A,true)
	down(13,JOY_BUTTON_X,true)
	down(29,JOY_BUTTON_A,true)
	run_frames()
	verify(game.target==2 and game.wave>=0,"Stomp and roar on first tick")
	verify(game.solo_x<640 and crew.body.position.x>old.x,"Independent move on first tick")
	verify(crew.body.position.y<old.y,"Jump on first tick")
	down(13,JOY_BUTTON_A,false)
	down(13,JOY_BUTTON_X,false)
	down(29,JOY_BUTTON_A,false)
	run_frames(33)
	down(29,JOY_BUTTON_A,true)
	run_frames()
	down(29,JOY_BUTTON_A,false)
	run_frames(8)
	verify(crew.body.velocity.y<-200,"Jump tapped before landing buffered")
	while game.target>=0:
		run_frames()
	while game.reload_time>.15:
		run_frames()
	down(13,JOY_BUTTON_A,true)
	run_frames()
	down(13,JOY_BUTTON_A,false)
	run_frames(10)
	verify(game.turn_count==2,"Stomp buffer consumes tap")
	game.free()

func start():
	party=preload("res://core/store.gd").new("user://chase-verify.json")
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	party.join(13)
	party.join(29)
	for reduce in [false,true]:
		party.settings.reduced=reduce
		for n in [2,4,8]:
			check_seats(n)
			if n>=4:
				check_kaiju(n)
	print("Response checks ",count," failures ",failed)
	party.settings.reduced=false
	party.sound.silence()
	await process_frame
	OS.delay_msec(130)
	quit(failed)
