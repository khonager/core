extends "res://lessons/preview.gd"
func build():
	objective="Most sweets wins. Hoops pay 3!"
	captions=["Hold to hook a lollipop.","Steer, then release through the hoop.","Dash for sweets. Glow means +2."]
	keycaps=["HOLD A","MOVE","X"]
func animate_step():
	var angle:float=lerpf(-.87,.29,progress(.25,1.16))
	var release:float=progress(1.16,2.6)
	var pos:=Vector2(207,77)+Vector2(sin(angle),cos(angle))*157
	pos+=Vector2(270*release,-57*sin(PI*release))
	var candy:=Vector2(524,228)
	prop("pop",207,54,70)
	prop("loop",395,190,108)
	if t<1.16:
		draw_line(Vector2(207,79),pos,INK,10,true)
		draw_line(Vector2(207,79),pos,hue(0),5,true)
		cue_at(433,64,"HOLD",PAPER)
		arrow(Vector2(140,292),Vector2(250,292),MINT)
	elif t<1.77:
		cue_at(435,68,"LET GO!",GOLD)
		arrow(pos+Vector2(26,52),pos+Vector2(90,52),MINT)
	elif t<2.26:
		pop(390,65,"+3!",GOLD)
	else:
		pop(500,102,"+2!",MINT)
	if t<2.34:
		draw_circle(candy,41,Color("fff68489"))
		prop("sweet",524,228,83)
		word(524,228,"2",22,PAPER,70,false,4)
	if phase==2:
		for j in 4:
			twinkle(pos-Vector2(48+j*20,0),10-j,hue(0))
	cast(0,pos.x,pos.y+46,"hold" if t<1.16 else "jump",.91,1,angle*.23)
