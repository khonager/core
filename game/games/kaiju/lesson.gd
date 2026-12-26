extends "res://lessons/preview.gd"

func build():
	people[0 if entry.solo==0 else 1].configure(entry.party.profiles[entry.solo])
	objective="6 city hits or 6 blocks. Time saves city."
	captions=["Kaiju stomps the pad below.", "Crew jumps waves. Kaiju roars.", "Crew blocks on gold to hurt Kaiju."]
	keycaps=["A", "A / X", "HOLD X"]

func animate_step():
	var wind=sin(PI*progress(.32,1))
	var roar=progress(1,1.87)
	var step=progress(1.82,2.52)
	var spring=sin(progress(1.34,1.98)*PI)
	var bounce=progress(2.48,2.8)
	var hero=0 if entry.solo!=0 else 1
	var giant=1-hero
	cast(giant,444,223-26*wind-19*bounce,"jump" if phase==0 else ("stumble" if bounce>0 else "win"),1.35,-1)
	prop("tail",528,182,117,0,PAPER)
	prop("cat",453,217,111,0,PAPER,2)
	prop("pad",340,307,115,0,GOLD)
	cast(hero,107+233*step,292-spring*87,"jump" if phase==1 else ("hold" if phase==2 else "idle"),.88)
	if phase==0:
		arrow(Vector2(350,149),Vector2(341,270),RED)
		cue_at(193,76,"STOMP",RED)
	elif phase==1:
		var x=407-354*roar
		poly([x-33,290,x,250,x+29,290],RED)
		cue_at(163,57,"JUMP!",GOLD)
	elif bounce<=0:
		arrow(Vector2(232,299),Vector2(284,299),GOLD)
		cue_at(250,142,entry.ui.device_key("HOLD X"),LIME)
	else:
		draw_arc(Vector2(336,289),98,PI,TAU,32,MINT,8,true)
		pop(191,115,"BLOCK!",MINT)
