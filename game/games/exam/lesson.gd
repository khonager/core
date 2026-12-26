extends "res://lessons/preview.gd"

func build():
	objective = "Earn the most marks. Wrong picks cost 1."
	captions = ["Remember each picture's number.", "Which picture was number 2?", "Pick once. Correct +2, fast +3."]
	keycaps = ["LOOK", "A / X", "A / X"]

func animate_step():
	prop("owl",80,128+4*sin(5*t),133)
	var face := ["snail","duck","ufo"]
	for j in 3:
		var x := 210+j*128
		var active := phase!=0 and j==1
		var open := phase==0 or (phase==2 and j==1)
		tile(x-57,46,114,115,PAPER if open else Color("313256"),GOLD if active else INK,5,14,6)
		if open:
			prop(face[j],x,106,98)
		else:
			word(x,103,"?",70,GOLD if active else SKY,100,true,6)
		cue_at(x,45,str(j+1),GOLD if active else PAPER,53)
	cast(0,82,308,"win" if phase==2 else "idle",.83)
	if phase==0:
		arrow(Vector2(158,223),Vector2(190+305*progress(0,.84),223),MINT)
		cue_at(325,278,"Two questions per page",GOLD,267)
	else:
		for j in 2:
			var x := 234+201*j
			tile(x-92,196,184,99,PAPER,MINT if phase==2 and j==0 else INK,5,15,4)
			word(x-56,245,["A","X"][j],40,INK)
			prop(["duck","snail"][j],x+28,245,94)
		if phase==2:
			pop(226,292,"+3!")
			arrow(Vector2(311,223),Vector2(336,165))
