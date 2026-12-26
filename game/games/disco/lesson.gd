extends "res://lessons/preview.gd"

func build():
	objective = "Earn the most style. Chain 5 for +2."
	captions = ["Tilt with the arrow as it hits the ring.", "Tap the cue. Centre +2, close +1.", "Red hand? Let go. Freeze after a hit."]
	keycaps = ["MOVE", "A / X", "STOP"]

func animate_step():
	var ready: bool = f>.46
	tile(74,49,478,162,INK,SKY,4,30,4)
	for j in 4:
		var col := Color("3c3059")
		var x := 264+j*75
		poly([x+22,92,x-7,128,x+22,164,x+36,164,x+7,128,x+36,92],col)
	draw_arc(Vector2(193,129),65,0,TAU,50,GOLD,7,true)
	var x := 449-256*progress(phase+.02,phase+.55)
	var pos := Vector2(x,129)
	draw_circle(pos,50,[SKY,LIME,RED][phase])
	if phase==0:
		arrow(pos+Vector2(34,0),pos-Vector2(35,0),PAPER)
	elif phase==1:
		word(x,129,"A",57,INK)
	else:
		prop("stop",x,129,84)
	prop("dj",79,132+8*sin(4*t),120)
	var pose: String = "idle" if not ready else ["hold","jump","hold"][phase]
	var lift := sin(PI*progress(1.43,1.93))*41
	cast(0,193,326-lift,pose,.89,-1,-.28 if phase==0 and ready else 0)
	if ready:
		cue_at(193,47,"HIT!" if phase<2 else "FREEZE!",GOLD)
		pop(401,123,"+2!")
		cue_at(393,272,["LEFT", "A   JUMP", "STAY STILL"][phase],GOLD,176)
	else:
		cue_at(193,47,"RING",GOLD)
