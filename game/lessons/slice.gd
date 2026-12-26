extends "res://lessons/preview.gd"
const BLUE=Color("7ae4ff")
const ORANGE=Color("ff9765")
func build():
	objective="Score more goals. A shoots right, B left."
	captions=["Dash close to the slice.", "Aim at goal. Let go to auto-aim.", "Kick during a dash for power."]
	keycaps=["X","MOVE","A"]

func _mouth(x:int, shade:Color):
	tile(x-31,88,62,205,shade,INK,4,29)
	tile(x-25,97,50,186,INK)
	for k in 3:
		tile(x-24+16*k,98,16,22,PAPER,INK,2,4)
		tile(x-24+16*k,259,16,22,PAPER,INK,2,4)

func animate_step():
	var dash=progress(.09,.59)
	var kick=progress(2.04,2.55)
	var goal=kick>=1
	_mouth(42,BLUE)
	_mouth(566,ORANGE)
	tile(14,13,580,55,INK,PAPER,2,14)
	word(98,40,"TEAM A",26,BLUE,116,true)
	word(509,40,"TEAM B",26,ORANGE,116,true)
	word(304,40,"1    /    0" if goal else "0    /    0",27,PAPER,127,true)
	arrow(Vector2(161,40),Vector2(212,40),BLUE)
	arrow(Vector2(443,40),Vector2(392,40),ORANGE)
	cast(0,123+100*dash,267,"move" if phase==0 else ("jump" if phase==2 else "hold"),.95)
	cast(1,461-68*kick,169,"move" if kick>0 else "idle",.67,-1)
	if phase==0:
		arrow(Vector2(172,297),Vector2(279,297),BLUE)
	if phase==1:
		arrow(Vector2(321,213),Vector2(527,189),GOLD)
		cue_at(196,116,"AIM RIGHT",BLUE,155)
	if not goal:
		prop("pizza",287+268*kick,215-25*kick,84,kick*6,PAPER,1)
	else:
		pop(413,228,"A  +1 GOAL",GOLD)
