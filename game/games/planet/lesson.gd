extends "res://lessons/preview.gd"

func build():
	objective = "Deliver 8 of 12. Jobs rotate each stop."
	captions = ["Pilot! Fly up or down to match ring.",
		"Partner blocks the rock." if entry.count == 2 else "Block the rock. Helpers widen ring." if entry.count > 3 else "Shield blocks the rock.",
		"Same partner fires when lined up." if entry.count == 2 else "Launcher fires when lined up."]
	keycaps = ["MOVE", "HOLD A", "HOLD X"]

func animate_step():
	prop("saturn",335,92,245)
	var shield: int = 1+maxi(1,entry.count/3)
	var launch: int = 1+maxi(1,2*entry.count/3)
	var y := 219.0-82.0*progress(0,0.64)
	var arm: bool = t>=1.28
	var line_up: bool = absf(y-137)<30
	var size := 30.0+14.0*progress(1.13,1.52)
	var col := LIME if line_up else SKY
	draw_dashed_line(Vector2(160,y),Vector2(429,y),col,3,14)
	prop("porch",524,137,123)
	for side in [-1,1]:
		var height: float = 137+side*size
		draw_line(Vector2(350,height),Vector2(439,height),col,3)
	var ring := PackedVector2Array()
	for i in 41:
		ring.append(Vector2(433,137)+Vector2.from_angle(i*TAU/40.0)*Vector2(19,size+4))
	draw_polyline(ring,INK,13,true)
	draw_polyline(ring,col,7,true)
	prop("van",110,y,170)
	cast(0,143,y+2,"hold",0.30)
	cue_at(105,y-67,"P1   PILOT",hue(0),117)
	if phase==0:
		arrow(Vector2(270,230),Vector2(270,150),LIME)
		cue_at(290,270,"LINE UP",MINT)
	elif phase==1:
		cue_at(300,261,"P%d   SHIELD"%shield,hue(shield-1),152)
		var x := 386.0-153.0*progress(1,1.65)
		if f<0.63:
			prop("rock",x,137,67,f*0.45)
		else:
			pop(289,186,"BLOCK!",SKY)
		if arm:
			draw_circle(Vector2(110,y),96,Color("5ae7fb44"))
			draw_arc(Vector2(110,y),96,-PI*0.36,PI*0.36,24,SKY,7,true)
	else:
		var flight := progress(2.12,2.60)
		prop("parcel",198+294*flight,138-25*sin(PI*flight),58,TAU*flight)
		cue_at(295,261,"P%d   LAUNCH"%launch,hue(launch-1),154)
		if flight>=0.95:
			pop(429,207,"SIGNED!",GOLD)
