extends "res://lessons/preview.gd"
const Route = preload("res://games/train/main.gd")

func build():
	objective = "Board 10 of 14 ghosts. Take turns!"
	people[1].configure(entry.party.profiles[Route.guard_offset(entry.count)])
	captions = ["Set your fork up or down for the ghost.", "Whistle when your number says CALL!", "Anyone can brake. Share the meter."]
	keycaps = ["MOVE", "A", "HOLD X"]

func animate_step():
	var guard: int = 1 + Route.guard_offset(entry.count)
	var set_up: bool = t>=0.33
	var called: bool = t>=1.42
	var onboard: bool = t>=1.9
	var run := progress(.09,1.81)
	var x := 92+258*run+49*progress(1.81,2.1)+62*progress(2.2,3.0)
	var y := 171-82*smoothstep(164,300,x)+82*smoothstep(410,540,x)
	# Cutaway of the actual fork and numbered switch.
	for side in [-1,1]:
		var rail := PackedVector2Array()
		for j in 40:
			var u := 10+j*15.0
			rail.append(Vector2(u,171+side*82*(smoothstep(164,300,u)-smoothstep(410,540,u))))
		draw_polyline(rail,INK,18,true)
		draw_polyline(rail,MINT if set_up and side==-1 else Color("cda4ac"),8,true)
	if not onboard:
		prop("ghost",412,56,52)
		cue_at(508,57,"P%d  %s"%[guard,"SENT" if called else "CALL!" if phase==1 else "NEXT"],MINT if called else GOLD)
	if x<187:
		cue_at(291,171,"P1   UP" if set_up else "P1   ?",hue(0),100)
		arrow(Vector2(195,136),Vector2(224,94))
	prop("express",x-28,y-44,128)
	for k in 3:
		prop("gear",x-67+k*36,y-10,32,run*TAU*2.0)
	cast(0,104,300,"hold" if phase==0 else "idle",.83)
	cast(1,494,300,"win" if called else "hold",.83,-1)
	cue_at(104,318,"P1",hue(0),80)
	cue_at(494,318,"P%d"%guard,hue(guard-1),80)
	if phase==0:
		arrow(Vector2(292,301),Vector2(292,231),MINT)
		cue_at(354,262,"UP",MINT,75)
	elif phase==1:
		if called:
			pop(305,272,"ALL ABOARD!",MINT)
		else:
			cue_at(305,270,"WHISTLE!",GOLD)
	else:
		cue_at(300,258,"SLOW DOWN",GOLD,168)
		tile(211,287,177,22,INK)
		tile(217,292,165-104*f,12,GOLD)
