extends SceneTree
var arena
var party
var checks := 0
var issues := 0
func _initialize():
	call_deferred("run")
func start(id):
	var mod=load("res://games/%s/main.gd"%id)
	seed(77)
	arena=mod.new()
	root.add_child(arena)
	arena.setup(party,mod.info(),2,1)
	arena.active=true
func sample(ticks=1,a=0,b=0,axis=Vector2.ZERO):
	for k in ticks:
		party.inputs.clear()
		for i in 2:
			for j in 2:
				var motion=InputEventJoypadMotion.new()
				motion.device=[13,29][i]
				motion.axis=j
				motion.axis_value=axis[j] if i==0 else 0
				party.inputs.feed(motion)
				var e=InputEventJoypadButton.new()
				e.device=motion.device
				e.button_index=[JOY_BUTTON_A,JOY_BUTTON_X][j]
				e.pressed=([a,b][i]&(1<<j))!=0
				party.inputs.feed(e)
		arena.tick(1.0/60)
func expect(ok,msg):
	checks+=1
	if not ok:
		issues+=1
		print("FAIL ",msg)
func run():
	party=preload("res://core/store.gd").new("user://playtests.json")
	party.settings.skill=1
	party.settings.reduced=true
	party.settings.flashes=false
	party.settings.large=true
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	party.join(13)
	party.join(29)
	start("taxes")
	var a=arena.accountants[0]
	var b=arena.accountants[1]
	arena.danger=[a.from]
	arena.refunds=[b.from]
	arena.timer=.001
	sample(4)
	expect(arena.scores[1]==3 and arena.scores[0]==0,"occupied refund stamped")
	sample(1,1,0,Vector2.RIGHT)
	expect(a.stun==0 and a.jump>0 and a.to==Vector2i(2,1),"grace on drop")
	sample(10)
	sample(1,2,0,Vector2.DOWN)
	sample(12)
	expect(a.to==Vector2i(2,3) and a.jump>0,"buffered leap with different direction")
	sample(23)
	expect(a.jump==0 and a.stun==0 and a.to==Vector2i(2,3),"landed leap")
	arena.free()
	start("taxes")
	a=arena.accountants[0]
	b=arena.accountants[1]
	arena.refunds=[b.to]
	arena.danger=[a.to]
	arena.timer=0.01
	arena.scores[0]=4
	sample(10)
	expect(a.stun>0 and arena.scores[0]==2 and arena.scores[1]==3,"fall after grace")
	arena.free()
	start("dating")
	sample(42)
	sample(1,1,2)
	expect(arena.secret==0 and arena.claim==-1 and arena.guesses[1]==1,"host A guest X")
	sample(185,0,2)
	expect(arena.phase==arena.CLAIM and arena.stakes[1]==2,"held wager locked")
	sample(10,0,1,Vector2.RIGHT)
	expect(arena.guesses[1]==1 and arena.claim==1,"locked guess unchanged despite retry, host bluffs")
	sample(85)
	expect(arena.phase==arena.REVEAL and arena.scores==[2,0],"skip locked vote and pay host 2")
	while arena.turn==0: sample()
	sample(1,1,1)
	sample(225,1)
	expect(arena.stakes[0]==2 and arena.secret==0,"next host sets reply")
	sample(101)
	expect(arena.phase==arena.REVEAL and arena.scores==[4,0],"pay guest 2")
	while arena.turn==1: sample()
	sample(20,0,2)
	sample(211)
	expect(arena.stakes[1]==1 and not arena.real_pick,"early release and no host")
	sample(178)
	expect(arena.scores[0]==4,"no host payoff on missed deadline")
	print("Arcade checks ",checks," failures ",issues)
	party.sound.silence()
	await process_frame
	OS.delay_msec(130)
	quit(1 if issues else 0)
