extends "res://lessons/preview.gd"
func build():
	objective="Earn the most points. Forms +1, gold +2."
	captions=["Touch a form. Follow its arrows.", "Jump chairs to keep your form.", "Swat rivals. Run into the lit tray."]
	keycaps=["MOVE","A","X"]

func animate_step():
	var x=84+100*progress(0,.61)+158*progress(1.26,1.97)+137*progress(2.16,2.60)
	var hop=sin(progress(1.26,1.97)*PI)
	var y=286-88*hop
	var swipe=progress(1.95,2.23)
	var toss=progress(2.08,2.53)
	var filed=t>=2.51
	var collect=t>=.38
	tile(17,11,571,49,INK,GOLD,3,14)
	word(133,35,"2 POINTS" if filed else "0 POINTS",25,GOLD,212,true)
	word(414,35,"FILED!" if filed else ("FILE RIGHT" if collect else "TAKE GOLD"),25,LIME,273,true)
	tile(472,165,113,124,Color("14142ea1"),LIME,4,14)
	prop("tray",530,245,108)
	if t<1.98:
		prop("chair",366-270*progress(1.29,2.02),243,92)
	cast(0,x,y,"jump" if hop>0 else ("carry" if collect and not filed else "idle"),.92)
	cast(1,443+73*toss,279-158*toss,"stumble" if toss>0 else "idle",.78,-1,-1.23*toss)
	if t>1.92 and t<2.33:
		prop("staple",x+44,y-48,78,1.5*swipe-1.35,PAPER,1)
	if not filed:
		var paper=Vector2(x+49,y-50) if collect else Vector2(193,223)
		prop("form",paper.x,paper.y,43,.13,GOLD,0)
		prop("priority",paper.x+10,paper.y+14,21,0,PAPER,2)
		if collect:
			prop("file_arrow",paper.x,paper.y+45,43,0,LIME,3)
	else:
		pop(328,121,"+2 GOLD",GOLD)
	if phase==0:
		arrow(Vector2(257,114),Vector2(479,114),GOLD)
	elif phase==1:
		cue_at(167,313,"JUMP!",GOLD)
	elif not filed:
		cue_at(321,117,"SWAT!",GOLD)
