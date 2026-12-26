extends Node2D
# A jointed silhouette. Draw each bent limb as two tapered pieces to keep
# a sharp cut-paper profile even at the extremes of the running cycle.
const BLACK = Color("030206")
var phase := 0.0
var pace := 0.0
var stunned := false
var shouting := false
var facing := 1.0

func pose(t:float, run:float, direction:float, dazed:bool, scream:bool):
	phase=t
	pace=run
	stunned=dazed
	shouting=scream
	facing=direction
	queue_redraw()

func limb(a:Vector2,b:Vector2,r1:float,r2:float):
	var v=a.direction_to(b).orthogonal()
	draw_colored_polygon(PackedVector2Array([a+v*r1,b+v*r2,b-v*r2,a-v*r1]),BLACK)
	draw_circle(a,r1,BLACK)
	draw_circle(b,r2,BLACK)

func _draw():
	var step=sin(phase*10.0)*pace
	var sag=24.0 if stunned else 0.0
	var hips=Vector2(5,-71+absf(step)*6+sag*0.4)
	var shoulder=Vector2(-4,-131+sin(phase*4)*3+sag)
	var head=shoulder+Vector2(-25,-8)
	draw_set_transform(Vector2.ZERO,0,Vector2(-facing,1))
	limb(hips,shoulder,11,17)
	for side in [-1,1]:
		var knee=Vector2(-16+side*(17+step*17),-41+sag*0.3)
		var foot=Vector2(side*(23+step*18),-5-maxf(0,side*step*13))
		limb(hips+Vector2(side*6,0),knee,8,7)
		limb(knee,foot,7,5)
		limb(foot,foot+Vector2(-15,3),5,1.0)
		var elbow=shoulder+Vector2(side*(44-step*10),26+side*step*17)
		var wrist=elbow+Vector2(5*side,46+sin(phase*6+side)*7)
		if shouting:
			elbow=shoulder+Vector2(side*40,-17)
			wrist=elbow+Vector2(side*19,-24)
		limb(shoulder,elbow,9,6)
		limb(elbow,wrist,6,4)
		for j in [-1,0,1]:
			var knuckle=wrist+Vector2(j*10,(-13 if shouting else 14))
			limb(wrist,knuckle,3.8,2.4)
			limb(knuckle,knuckle+Vector2(-3,(-10 if shouting else 12)),2.4,0.2)
	draw_circle(head,26,BLACK)
	for j in [-1,1]:
		var eye=head+Vector2(-5+10*j,3-j*2)
		if stunned:
			draw_line(eye-Vector2(5,5),eye+Vector2(5,5),Color.WHITE,3)
			draw_line(eye-Vector2(5,-5),eye+Vector2(5,-5),Color.WHITE,3)
		else:
			draw_circle(eye,7.5,Color("ff425e") if shouting else Color.WHITE)
