extends "res://lessons/preview.gd"

func build():
	objective="Most cups wins. One green each."
	captions=["Turn left or right to fine-tune aim.","Switch rails to dodge the buns.","Release in gold to sink a cup."]
	keycaps=["MOVE","X","HOLD A"]

func animate_step():
	var tee=Vector2(190,219)
	var bank=Vector2(358,111)
	var cup=Vector2(526,219)
	var run=progress(2.28,2.60)
	var power=progress(2.0,2.28)*.64
	var point=tee.lerp(bank,run*2) if run<.5 else bank.lerp(cup,(run-.5)*2)
	tile(155,89,427,223,Color("157584"),INK,5,18)
	tile(164,99,408,203,Color("36c6b6"),PAPER,3,13)
	for j in 5:
		draw_rect(Rect2(180+80*j,104,40,192),Color("ffffff20"))
	tile(116,96,31,211,INK,LILAC,3,8)
	draw_rect(Rect2(121,141,21,48),GOLD)
	var h=298-power*195
	draw_line(Vector2(114,h),Vector2(149,h),INK,12)
	draw_line(Vector2(114,h),Vector2(149,h),PAPER,6)
	cast(0,63,267,"win" if run==1 else ("hold" if phase==2 else "idle"),.92)
	prop("bun",358,219,81)
	prop("cup",526,199,103)
	if phase==0:
		cue_at(309,44,"TRIM AIM",PAPER)
		var angle=lerpf(-.47,.0,progress(0,.62))
		arrow(tee,tee+Vector2.RIGHT.rotated(angle)*118,GOLD)
		if f>.54:
			word(301,220,"×",34,RED,35,false,5)
	elif phase==1 or run<=0:
		arrow(tee,bank,MINT)
		arrow(bank,Vector2(489,195),MINT)
		twinkle(bank,19,GOLD)
		cue_at(309,44,"TOP RAIL" if phase==1 else "HOLD",MINT)
	elif run<1:
		cue_at(309,44,"LET GO!",GOLD)
	else:
		pop(339,45,"+1 CUP",GOLD)
	if run<1:
		draw_circle(point,16,INK)
		draw_circle(point,12,PAPER)
		draw_circle(point+Vector2(3,3),6,hue(0))
