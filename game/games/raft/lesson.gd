extends "res://lessons/preview.gd"

func build():
	objective = "Save 6 of 9 ducks together!"
	keycaps = ["MOVE","HOLD A","X"]
	captions = ["Lean together. Duck follows the crew.","Brake in the band until impact.","Pull back for a centre band."]

func animate_step():
	var lean := progress(.12,.79)-progress(2.13,2.59)
	var impact := progress(1.10,1.59)
	var tide := impact-progress(1.59,1.92)
	var roll := -.14*(1-lean) if phase<2 else .14*lean
	var deck := Vector2(304,245-tide*13)
	var band := 467 if phase<2 else 304
	var mark := 304+163*lean
	var aligned := absf(mark-band)<49
	if phase==1:
		prop("wave",514-33*impact,245-64*tide,182,0,Color(1,1,1,progress(1,1.20)-progress(1.67,1.98)))
	prop("deck",deck.x,deck.y+19,555,roll)
	for i in 2:
		var p := deck+Vector2(-130+232*i+75*lean,0).rotated(roll)
		var stance := "move" if not aligned else "hold"
		if tide>.78 or (phase==2 and aligned):
			stance = "win"
		cast(i,p.x,p.y,stance,.84,-1 if phase==2 else 1,roll+lean*.15)
		cue_at(p.x,302,("P%d  "%(i+1))+("BRAKE" if phase==1 else "LEAN" if phase==0 else "CENTRE"),hue(i),130)
	tile(34,16,540,89,INK,LILAC,3,19)
	tile(72,49,464,23,Color("484164"),Color("907ab0"),2,11)
	tile(band-49,26,98,68,Color("257378"),MINT,4,10)
	prop("duck",mark,55,65)
	if phase==0:
		arrow(Vector2(239,133),Vector2(391,133),GOLD)
	elif phase==1:
		if t>=1.48:
			pop(362,132,"SAFE!",MINT)
		else:
			cue_at(362,132,"BRAKE!",GOLD)
	else:
		arrow(Vector2(409,135),Vector2(331,135),MINT)
		arrow(Vector2(197,135),Vector2(277,135),MINT)
