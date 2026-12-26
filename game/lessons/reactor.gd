extends "res://lessons/preview.gd"
var goal=3
func build():
	goal=3+int(entry.count>=5)+int(entry.count==8)
	objective="Deliver %d cells together. The pad moves!"%goal
	captions=["Stand on the pad to light a cell.", "Partner jumps, then runs right.", "Block bolts ahead of the carrier."]
	keycaps=["MOVE","A","HOLD X"]

func animate_step():
	var jump=progress(.98,1.96)
	var defend=progress(1.39,1.68)
	var run=progress(2.23,2.61)
	var blocked=progress(1.56,2.05)
	var next_pad=progress(2.15,2.56)
	var live=t>=.39
	var got=t>=1.39
	var done=t>=2.55
	var x=211+51*jump+222*run
	var y=286-114*sin(PI*jump)
	var partner=64+47*progress(0,.41)+266*defend
	var pad=GOLD if not live else MINT
	tile(16,12,315,49,INK,MINT,3,14)
	word(174,35,"%d / %d CELLS ONLINE"%[int(done),goal],24,MINT,288,true)
	prop("robot",516,74,134)
	tile(54,285,114,20,pad if not got else LILAC,INK,4,8)
	tile(323,161,111,21,GOLD if done else LILAC,INK,4,8)
	tile(505,219,88,73,INK,MINT if done else SKY,4,9)
	word(549,253,"OK!" if done else "PORT",24,MINT if done else SKY,75,true)
	if live and not done:
		prop("battery",261 if not got else x+37,146 if not got else y-39,39,-.07,PAPER,0)
	if phase==0:
		cue_at(115,132,"PAD ON" if live else "PAD",pad,119)
		if live: arrow(Vector2(170,168),Vector2(225,144),MINT)
	elif phase==1:
		cue_at(111,118,"GRABBED!" if got else "JUMP!",GOLD,152)
		if got: arrow(Vector2(290,318),Vector2(486,318))
	if t>1.58 and t<2.2:
		prop("shield",partner+35,240,54,0,PAPER,1)
		if blocked<1:
			prop("bolt",518-66*blocked,212+24*blocked,42)
		else:
			twinkle(Vector2(449,238),27,GOLD)
			cue_at(208,113,"BLOCK TO REPAIR",MINT,193)
	if run>0 and not done:
		arrow(Vector2(303,316),Vector2(495,316))
	if done:
		cue_at(215,204,"NEXT PAD",GOLD,133)
		arrow(Vector2(268,184),Vector2(321,161),GOLD)
		pop(161,117,"+1 CELL",MINT)
	cast(0,partner,285-124*next_pad,"jump" if next_pad>0 and next_pad<1 else ("hold" if defend>.93 else "move"),.76)
	cast(1,x,y,"jump" if jump>0 and jump<1 else ("carry" if got and not done else "idle"),.88)
