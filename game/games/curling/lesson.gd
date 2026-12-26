extends "res://lessons/preview.gd"

func build():
	objective="Closest +1. Gold +2. Five heats."
	captions=["Aim. Neutral faces the star.", "Build power. Release to slide.", "Brake once or bump a rival."]
	keycaps=["MOVE","HOLD A","X"]

func _chair(i,x,y,pose,angle):
	prop("chair",x,y,101,angle,SKY if i==0 else RED)
	cast(i,x-4,y+16,pose,.87,1 if i==0 else -1,angle)
	prop("arms",x,y+20,96,angle,SKY if i==0 else RED,i)

func animate_step():
	var run=progress(1.33,2.29)
	var hit=progress(2.21,2.62)
	var aim=progress(.18,.62)
	var glow=progress(1,1.31)
	var x=109+214*run
	var other=496-89*progress(1.24,2)+94*hit
	var y=223
	prop("house",324,y,192)
	if phase==0:
		arrow(Vector2(171,y),Vector2(309,y+48*(1-aim)),MINT)
		cue_at(309,92,"AIM",MINT)
	elif phase==1:
		tile(49,293,140,19,INK,PAPER,2,6)
		draw_rect(Rect2(54,298,129*glow,9),GOLD)
		cue_at(313,92,"RELEASE!",GOLD)
	elif hit>.5:
		pop(317,94,"+2",GOLD)
	else:
		cue_at(337,90,"BRAKE",MINT)
		arrow(Vector2(322,114),Vector2(315,146),MINT)
	_chair(0,x,y,"win" if hit>.6 else "ride",.15*sin(run*PI))
	_chair(1,other,y-32*sin(hit*PI),"stumble" if hit>.08 else "ride",-.24*sin(hit*PI))
	cue_at(102,60,"A   %d"%(2 if hit>.6 else 0),SKY,97)
	cue_at(508,60,"B   0",RED,97)
