extends "res://lessons/preview.gd"
var goal=4
func build():
	goal=4+int(entry.count>=4)+int(entry.count>=6)+int(entry.count==8)
	objective="Serve %d bowls together before time runs out."%goal
	captions=["Grab what the order still needs.", "Toss into the matching pot.", "Stir by the full pot until served."]
	keycaps=["A","A","HOLD X"]

func animate_step():
	var x=179+108*progress(.78,1.33)
	var toss=progress(1.27,1.77)
	var stir=progress(1.93,2.52)
	var done=stir>=1
	var full=toss>=1
	var foods=["tomato","fish","cheese"] if entry.count>=5 else ["tomato","fish"]
	tile(20,21,213,53,INK,MINT,3,13)
	word(126,47,"%d / %d SERVED"%[int(done),goal],26,MINT,192,true)
	prop("critic",103,128,95)
	prop("pantry",81,251,127)
	prop("pot",437,240,147)
	tile(298,12,277,113,INK,MINT if full else GOLD,4,17)
	if not full:
		word(436,38,"ORDER  1",25,GOLD,207,true)
		for i in foods.size():
			var spot=436+(i-(foods.size()-1)*.5)*82
			prop(foods[i],spot-5,83,56)
			if i>0:
				draw_circle(Vector2(spot+20,97),14,INK)
				draw_polyline(PackedVector2Array([Vector2(spot+12,96), Vector2(spot+18,103), Vector2(spot+28,91)]),MINT,5,true)
	elif not done:
		word(436,48,"STIR POT 1",26,MINT,202,true)
		tile(323,77,226,25,LILAC,INK,3,8)
		tile(327,81,maxf(1,218*stir),17,MINT,Color.TRANSPARENT,0,6)
	else:
		pop(436,70,"+1 BOWL",MINT)
	cue_at(437,266,"1",GOLD,44)
	for k in range(1,foods.size()):
		if not done: prop(foods[k],418+31*(k-1),204,33)
	if phase==1 and not full: arrow(Vector2(298,278),Vector2(366,278))
	if not full:
		var get_food=progress(.18,.48)
		var food_x=80+(x-80+37)*get_food
		var food_y=217-32*sin(PI*get_food)
		prop("tomato",lerpf(food_x,441,toss),food_y-75*sin(PI*toss),55,toss*PI*2,PAPER,0)
	elif not done:
		prop("tomato",471,205,34)
	if phase==0:
		arrow(Vector2(187,103),Vector2(275,103),GOLD)
	elif full and not done:
		arrow(Vector2(438,132),Vector2(438,170),MINT)
	cast(0,x,278,"move" if t>.79 and t<1.16 else "hold",.94,-1 if t<.24 else 1)
	cast(1,545,277,"win" if done else ("emote" if phase==2 else "idle"),.87,-1)
