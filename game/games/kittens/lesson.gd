extends "res://lessons/preview.gd"
func build():
	objective="Save 7 of 10 on each net!"
	keycaps=["MOVE","A","X"]
	captions=["P1 steers under the paw.","P2 taps when the ring turns gold.","Stretch for more reach. Swap jobs!"]
func animate_step():
	var center=189+134*progress(.08,.68)
	var arc=progress(1.44,2.35)
	var arm=phase>0 and t>1.25
	var width=89+34*progress(2,2.48)
	var pos=Vector2(lerpf(197,323,progress(.06,1.4)),65+145*progress(.51,1.41))
	if t>1.44:
		pos=Vector2(323+177*arc,210-76*arc-108*4*arc*(1-arc))
	prop("window",197,63,117)
	prop("basket",504,163,96)
	if t<1.3:
		draw_circle(Vector2(323,203),23,INK)
		draw_arc(Vector2(323,203),21,0,TAU,32,GOLD if phase else MINT,4,true)
		for j in 3:
			draw_circle(Vector2(315+j*8,195-3*(j%2)),3,PAPER)
		draw_circle(Vector2(323,208),8,PAPER)
	cast(0,center-width-13,271,"move" if phase==0 else "hold",.72)
	cast(1,center+width+13,271,"hold",.72,-1)
	var net=PackedVector2Array([Vector2(center-width,233),Vector2(center,237 if arm else 253),Vector2(center+width,233)])
	draw_polyline(net,INK,14,true)
	draw_polyline(net,MINT if arm else GOLD,8,true)
	prop("kit",pos.x,pos.y,65)
	if phase==0:
		arrow(Vector2(78,149),Vector2(177,149))
	elif phase==1:
		cue_at(420,71,"SET!" if arm else "SPRING!",GOLD)
	else:
		pop(106,138,"SAFE!",MINT)
	cue_at(center-width-13,306,"P1  STEER" if phase<2 else "P1  SPRING",hue(0),132)
	cue_at(center+width+13,306,"P2  SPRING" if phase<2 else "P2  STEER",hue(1),132)
