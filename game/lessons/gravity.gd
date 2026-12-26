extends "res://lessons/preview.gd"

func build():
	objective="Earn the most. Mail +1, express +2."
	captions=["Hold for a route to the envelope.", "Aim right. Slide to the wall.", "Aim up. Stop on mail to score."]
	keycaps=["HOLD X","STICK + A","STICK + A"]

func animate_step():
	var right=progress(1.06,1.55)
	var up=progress(2.06,2.52)
	var landed=up>=1
	tile(16,11,571,51,INK,GOLD,3,13)
	word(137,36,"EXPRESS MAIL",25,GOLD,210,true)
	word(451,36,"2 POINTS" if landed else "0 POINTS",25,PAPER,167,true)
	for j in 6:
		prop("drawer",67+j*92,297,92)
	prop("drawer",527,208,92)
	prop("drawer",527,119,92)
	if not landed:
		prop("stamp",435,111,75)
		cue_at(481,94,"+2",GOLD,49)
	if phase==0:
		draw_dashed_line(Vector2(130,207),Vector2(435,207),SKY,6,14)
		draw_circle(Vector2(435,207),10,INK)
		draw_circle(Vector2(435,207),6,SKY)
		arrow(Vector2(435,199),Vector2(435,150),SKY)
		cue_at(120,105,"HINT",SKY,131)
	elif phase==1:
		arrow(Vector2(101,121),Vector2(303,121))
		if right>=1:
			cue_at(217,180,"WALL STOP",SKY,157)
	elif landed:
		pop(260,143,"+2 MAIL",GOLD)
	else:
		arrow(Vector2(319,227),Vector2(319,122))
	# Rotate around the clerk's middle just as the real gravity vector does.
	var tilt=-PI*.5*(progress(1,1.18)+progress(2.01,2.19))
	var center=Vector2(107+328*right,207-96*up)
	var feet=center+Vector2(0,41).rotated(tilt)
	cast(0,feet.x,feet.y,"jump" if right>0 and right<1 or up>0 and up<1 else "idle",.69,1,tilt)
