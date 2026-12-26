extends "res://lessons/preview.gd"
func build():
	objective="Earn the most cash. Long shots pay more."
	captions=["Pull a nut (left bin) or can (right).", "Move to its bin. Fire when $ shows.", "Empty? Steal a nearby rival's load."]
	keycaps=["HOLD A", "X", "X"]
func animate_step():
	var tug=progress(.16,.83)
	var run=progress(1.01,1.53)
	var shot=progress(1.58,1.92)
	var theft=progress(2.24,2.65)
	var x=96+150*run
	var p=Vector2(x+75+134*(1-tug),209)
	prop("mouth",529,186,136,0,MINT)
	prop("can",529,208,44)
	cast(0,x,265,"carry" if run>0 and run<1 else "hold",1.06)
	prop("tool",x+51,206,51,0,PAPER,0)
	if phase<2:
		p=p.lerp(Vector2(528,208),shot)
		draw_dashed_line(Vector2(x+55,206),p,SKY,5,9)
		prop("can",p.x,p.y,59,shot*TAU,PAPER,1)
		if phase==1:
			arrow(Vector2(347,151),Vector2(422,151))
			if shot>.8:
				pop(445,65,"+$2",GOLD)
	else:
		cast(1,92,265,"stumble" if theft>.6 else "hold",1.04)
		prop("nut",141+164*theft,207,49,theft*4,PAPER,1)
		cue_at(328,93,"YOINK!",GOLD)
