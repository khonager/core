extends RefCounted
# Every feature shown on the witness is shared by play and the lesson.
# Features all work without colour, sound or animation.
const INK:=Color("1b1130")
const PEARL:=Color("fffaf1")
const GOLD:=Color("ffce59")
const ROSE:=Color("ff5681")
const MINT:=Color("86ffda")
const HAT:=1
const EYES:=2
const MOUTH:=4
const HAND:=8
const GAZE:=16
const TOKEN:=32
const PUPIL:=64
const STARS:=128

static func _shape(panel,coords:Array,colour:Color):
	var pts:=PackedVector2Array()
	for k in range(0,coords.size(),2):
		pts.append(Vector2(coords[k],coords[k+1]))
	panel.draw_colored_polygon(pts,colour)
	pts.append(pts[0])
	panel.draw_polyline(pts,INK,4.0,true)

static func _star(panel,pos:Vector2,r:float,col:Color):
	panel.twinkle(pos,r+3,INK)
	panel.twinkle(pos,r,col)

static func paint(panel,body:Texture2D,at:Vector2,facets:int,size:float,clock:float):
	var bounce:=sin(clock*3.7)*5
	panel.draw_set_transform(at+Vector2(0,bounce)*size,0,Vector2.ONE*size)
	panel.draw_texture_rect(body,Rect2(-98,-98,196,196),false)
	var n:=3 if facets&EYES else 2
	for j in n:
		var eye:=Vector2((j-(n-1)*.5)*(42 if n==3 else 50),-10)
		var r:=22.0 if n==3 else 26.0
		panel.draw_circle(eye,r+2,INK,true,-1,true)
		panel.draw_circle(eye,r-3,PEARL,true,-1,true)
		var pupil:=eye+Vector2(-7 if facets&GAZE else 7,0)
		if facets&PUPIL:
			panel.draw_line(pupil-Vector2(0,9),pupil+Vector2(0,9),INK,8)
			panel.draw_line(pupil-Vector2(9,0),pupil+Vector2(9,0),INK,8)
		else:
			panel.draw_circle(pupil,10,INK,true,-1,true)
			panel.draw_circle(pupil+Vector2(2,-3),3,Color.WHITE)
	if facets&HAT:
		_shape(panel,[-37,-55,-44,-85,-17,-74,0,-97,17,-74,44,-85,37,-55],GOLD)
		panel.draw_circle(Vector2(0,-68),6,ROSE)
	else:
		_shape(panel,[-33,-53,-36,-90,36,-90,33,-53],Color("5d3969"))
		panel.draw_rect(Rect2(-31,-72,62,11),ROSE)
		panel.draw_line(Vector2(-46,-55),Vector2(46,-55),INK,10)
	panel.draw_circle(Vector2(0,26),15,INK,true,-1,true)
	if facets&MOUTH:
		_shape(panel,[-10,22,10,22,10,40,4,46,-4,46,-10,40],ROSE)
		panel.draw_line(Vector2(0,22),Vector2(0,34),INK,2)
	else:
		_shape(panel,[-18,19,18,19,10,36,0,25,-10,36],PEARL)
	# The guest's key or lolly is deliberately bright against dark glass.
	var sign_side:=1 if facets&HAND else -1
	var hand:=Vector2(91*sign_side,27+sin(clock*3.7+.5)*7)
	var head:=hand-Vector2(0,40)
	panel.draw_line(head,hand+Vector2(0,26),INK,13)
	panel.draw_line(head,hand+Vector2(0,25),GOLD,6)
	panel.draw_circle(head,21,INK,true,-1,true)
	panel.draw_circle(head,17,GOLD if facets&TOKEN else ROSE,true,-1,true)
	if facets&TOKEN:
		panel.draw_circle(head,9,INK,true,-1,true)
		panel.draw_line(hand+Vector2(0,21),hand+Vector2(-17*sign_side,21),INK,13)
		panel.draw_line(hand+Vector2(0,21),hand+Vector2(-16*sign_side,21),GOLD,6)
	else:
		panel.draw_arc(head,11,-2,1.8,9,PEARL,5,true)
		panel.draw_circle(head,5,PEARL)
	panel.draw_circle(hand,15,INK,true,-1,true)
	panel.draw_circle(hand,11,MINT,true,-1,true)
	var seal:=Vector2(-89*sign_side,-49)
	_star(panel,seal,16,GOLD)
	if facets&STARS:
		_star(panel,seal+Vector2(-11*sign_side,33),12,GOLD)
	panel.draw_set_transform(Vector2.ZERO)

static func detail(bit:int,face:int)->Vector2:
	var side:=1 if face&HAND else -1
	match bit:
		HAT:return Vector2(0,-73)
		EYES,GAZE,PUPIL:return Vector2(0,-10)
		HAND,TOKEN:return Vector2(91*side,-14)
		STARS:return Vector2(-92*side,-36)
		_:return Vector2(0,29)
