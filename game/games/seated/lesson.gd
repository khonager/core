extends "res://lessons/preview.gd"

func build():
	objective="Score the most. Each exit starts a new lap."
	captions=["Run right. Each seat +1, each exit +3.", "Brake on yellow. Freeze on red.", "Sit at popcorn on red for +3."]
	keycaps=["MOVE", "X", "HOLD X"]

func animate_step():
	var x=69+234*progress(.08,.94)+89*progress(1,1.51)
	var watch=progress(1.1,1.97)
	var sit=progress(1.46,1.74)
	var caught=progress(2.15,2.52)
	var color=[MINT,GOLD,RED][phase]
	draw_rect(Rect2(4,156,600,154),Color("261c32"))
	draw_texture_rect(assets.carpet,Rect2(4,156,600,154),false)
	draw_rect(Rect2(4,158,600,150),Color(color,.09))
	draw_line(Vector2(554,160),Vector2(554,304),color,6)
	word(581,232,"+3",26,color,47,true)
	prop("camera",304,83,228)
	if watch<.16:
		prop("asleep",304,78,79)
	else:
		prop("eye",304,78,89)
		prop("iris",304+sin(t*3)*12,80,47)
	cue_at(95,83,["RUN","BRAKE","FREEZE"][phase],color)
	tile(343,167,119,128,Color("3c233f"),GOLD,3,11)
	prop("chair",393,246,112)
	if caught<=0:
		prop("popcorn",440,251,63)
	prop("chair",157,246,112)
	cast(0,x,286-sit*6,"ride" if sit>.3 else "move",.89-sit*.03)
	if phase==0:
		arrow(Vector2(x+34,230),Vector2(x+113,230),MINT)
		if x>120:
			pop(150,185,"+1",GOLD)
	elif phase==1:
		cue_at(465,130,entry.ui.device_key("X"),GOLD,94)
		arrow(Vector2(464,153),Vector2(438,199),GOLD)
	else:
		cast(1,233-96*caught,286-sin(PI*caught)*42,"stumble" if caught>0 else "move",.82)
		if caught>0:
			pop(139,179,"-1",RED)
			pop(453,181,"+3",GOLD)
