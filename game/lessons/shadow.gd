extends "res://lessons/preview.gd"
var beast
func build():
	objective="Deliver 3 keys. Beat the clock or lose."
	captions=["Carry one key each. Tags drop it.", "Flash stuns. Howls tag nearby.", "Dash to the exit with your key."]
	keycaps=["MOVE","X","A"]
	beast=preload("res://games/shadow/nightmare.gd").new()
	add_child(beast)
	move_child(beast,0)
	people[0].configure(entry.party.profiles[1 if entry.solo==0 else 0])

func animate_step():
	var x=96+133*progress(.1,.69)+285*progress(2.04,2.58)
	var held=t>=.53
	var hit=t>1.23 and t<2.55
	var done=t>=2.46
	var bx=415-88*progress(.65,1.19)+39*progress(1.18,1.65)
	var by=257-37*progress(1.25,1.66)
	beast.position=Vector2(bx,by)
	beast.scale=Vector2.ONE*.76
	beast.pose(t*1.9,.65,-1,hit,false)
	tile(15,13,578,51,INK,GOLD,3,13)
	word(111,38,"HELD   %d"%int(held and not done),24,SKY,150,true)
	word(307,38,"EXIT   %d / 3"%int(done),26,GOLD,160,true)
	word(476,38,"P%d SHADOW"%(entry.solo+1),22,RED,176,true)
	cue_at(520,161,"EXIT",MINT,104)
	tile(475,189,90,111,Color("174440ca"),MINT,4,8)
	arrow(Vector2(501,240),Vector2(544,240),MINT)
	if not held:
		prop("key",244,237,85,-.18)
		arrow(Vector2(142,241),Vector2(190,241))
	elif not done:
		prop("key",x-31,251,62,-.32,PAPER,0)
	if phase==0:
		cue_at(159,112,"CARRY TO EXIT" if held else "TOUCH KEY",GOLD,168)
	if hit and phase==1:
		poly([x+14,223,bx-17,by-139,bx+42,by-22],Color("ffdc7877"))
		cue_at(178,113,"STUN!",GOLD)
	if phase==2:
		if done:
			pop(188,156,"+1 KEY",GOLD)
		else:
			arrow(Vector2(231,310),Vector2(435,310),MINT)
	cast(0,x,293,"move" if phase!=1 else "hold",1.01)
