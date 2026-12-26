extends "res://lessons/preview.gd"

func build():
	objective = "Own the most tiles at the buzzer."
	captions = ["Paint tiles. Steal rival colours.", "Dash up to 3 tiles in a line.", "Splash! A 2 × 2 gets a 4s shield."]
	keycaps = ["MOVE","A","X"]

func animate_step():
	var origin := Vector2(79,85)
	var pos := 0.0
	var fill := 0
	if phase==0:
		pos = 2*progress(.06,.65)
		fill = roundi(pos)
	elif phase==1:
		pos = 2+3*progress(1.11,1.50)
		fill = roundi(pos)
	else:
		pos = 5.0
		fill = 5
	var splashed:bool = t>=2.30
	tile(36,42,535,233,INK,SKY,4,15,6)
	for y in 3:
		for x in 7:
			var p := origin+Vector2(x*75,y*73)
			var enemy := (x==1 or x==3 or x==5) and y==1
			var mine := y==1 and x<=fill
			var guard := splashed and x>=4 and x<=5 and y<=1
			if x==4 and y==0: mine = true
			if splashed and (x==5 or (x==6 and y==1)): mine = true
			var col := LILAC if mine else (RED if enemy else Color("373260"))
			tile(p.x-35,p.y-34,70,68,col,INK,2,8)
			if guard:
				draw_rect(Rect2(p-Vector2(29,28),Vector2(58,56)),INK,false,3)
				prop("shield",p.x-15,p.y-12,24)
			if enemy or mine: word(p.x+18,p.y+15,"1" if mine else "4",20,INK,23,true)
	var at := origin+Vector2(pos*75,73)
	if phase==2:
		draw_arc(at,18+69*progress(2.14,2.65),0,TAU,24,MINT,4,true)
		if splashed:
			arrow(Vector2(273,90),Vector2(339,90),GOLD)
			cue_at(196,91,"SAFE  4s",GOLD,132)
	else:
		arrow(Vector2(at.x-15,210),Vector2(minf(535,at.x+72),210))
		if phase==1: prop("blob",at.x-49,156,78,0,LILAC)
	cast(0,at.x+4,181,"win" if splashed else "move",.56)
	cue_at(302,301,["PAINT + STEAL","A   DASH  3","X   PAINTS A PLUS"][phase],LIME,245)
