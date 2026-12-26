extends "res://lessons/preview.gd"

func build():
	objective="Grab the most coins. Falling costs 2."
	captions=["Aim at coins. Red X coins pay 2.", "Hop onto +3. Stay until red drops.", "Leap two spaces over the gap."]
	keycaps=["MOVE","A","X"]

func animate_step():
	var hop=progress(.91,1.36)
	var leap=progress(2.02,2.55)
	var drop=progress(1.47,1.69)
	var amount=4 if leap>=1 else (3 if t>=1.48 else 0)
	tile(21,12,567,45,INK,GOLD,3,13)
	prop("coin",58,35,34)
	word(144,35,"%d COINS"%amount,24,GOLD,121,true)
	word(397,35,"GAP!" if t>=1.48 else "DROP IN %.1f s"%((1.48-t)*2.0),24,MINT,240,true)
	for i in 4:
		if i==2 and drop>=.52: continue
		var x=91+144*i
		var y=265+76*drop if i==2 else 265
		prop("form",x,y,145,0,RED if i==2 else PAPER)
		if i==1 and t<1.48:
			tile(x-70,229,140,61,Color("214b46"),MINT,4,12)
			word(x+43,254,"+3",29,GOLD,50,true,5)
			draw_line(Vector2(x-54,280),Vector2(x-54+108*(1-t/1.48),280),MINT,6)
		if i==2:
			prop("coin",x,y-44,54)
			word(x+37,y-6,"X",37,RED,60,true,5)
		if i==3 and leap<.91:
			prop("coin",x,219,65)
	if phase==0:
		arrow(Vector2(143,171),Vector2(215,171))
		cue_at(390,147,"+2   RISK",RED)
	elif phase==1:
		if t<1.48: cue_at(425,114,"WAIT ON +3",MINT)
		else: pop(235,105,"+3!",MINT)
	elif leap>=1:
		pop(497,105,"+1",GOLD)
	else:
		arrow(Vector2(262,269),Vector2(457,269),GOLD)
	cast(0,91+hop*144+288*leap,260-59*sin(PI*hop)-66*sin(PI*leap),"jump" if hop>0 and hop<1 or leap>0 and leap<1 else "idle",.96)
