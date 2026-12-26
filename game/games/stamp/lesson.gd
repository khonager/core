extends "res://lessons/preview.gd"

func build():
	objective = "Most points wins. Mistakes jam your desk."
	captions = ["Read the rule above your icons.", "A if they match. +2 or +3 fast.", "New rule! X if they don't match."]
	keycaps = ["LOOK","A","X"]

func animate_step():
	var deny:bool = phase==2
	var correct:bool = f>.35 and phase>0
	var col := SKY if deny else MINT
	prop("chief",72,76,140,-.04+.065*sin(t*4))
	tile(145,22,423,108,Color("fff0cf"),INK,5,13,6)
	word(245,74,"APPROVE IF",30,INK,161,true)
	word(385,74,"NO" if deny else "HAS",37,INK,108,true)
	prop("duck",498,76,88)
	tile(149,158,409,141,Color("fff0cf"),INK,5,10,4)
	cast(0,81,301,"win" if correct else "idle",1.13)
	var shift := 19*(1-smoothstep(.0,.18,f))
	for j in 3:
		var x := 230+123*j
		if j==1:
			tile(x-52,178+shift,104,100,Color("ffcf82"),INK,3,11)
		prop(["planet","duck","ghost"][j],x,228+shift,96)
	arrow(Vector2(461,119),Vector2(384,179),col)
	if phase==0: cue_at(350,296,"YOUR REQUEST",GOLD,200)
	else:
		cue_at(260,296,"X   DENY" if deny else "A   APPROVE",col,170)
		if correct: pop(461,294,"+3" if not deny else "+2",col)
