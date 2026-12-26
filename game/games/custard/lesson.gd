extends "res://lessons/preview.gd"

var catcher=-1

func build():
	catcher=entry.solo
	people[1].configure(entry.party.profiles[entry.solo])
	var baker=1 if entry.solo==0 else 0
	people[0].configure(entry.party.profiles[baker])
	objective="Get %d pies past the tray in 7 serves."%ceili((entry.count-1)*3.5)
	captions=["Bakers aim. Throw before time runs out.",
		"A fires fast. X curls toward your aim.",
		"Catcher dashes with A. Hold X for width."]
	keycaps=["MOVE","A / X","A / X"]

func animate_step():
	if catcher!=entry.solo:
		build()
	var swing=smoothstep(.08,.74,f)
	var flight=smoothstep(.08,.68,f)
	var tray=301 if phase<2 else 301+116*smoothstep(.07,.39,f)
	var size=76 if phase<2 else 76+45*smoothstep(.4,.52,f)
	var aim=300+191*swing if phase==0 else 491.0
	cast(0,224,312,"jump" if phase>0 and f<.32 else "hold",.75)
	cast(1,tray,103,"win" if phase==2 and f>.67 else "hold",.73,-1)
	tile(tray-size,100,2*size,19,SKY if phase<2 or f<.4 else GOLD,INK,4,8)
	if phase==0:
		arrow(Vector2(224,234),Vector2(aim,133),GOLD)
		prop("pie",267,266,54,0,PAPER,0)
		cue_at(116,195,"1 EACH",GOLD)
		cue_at(441,288,"AIM",GOLD)
	elif phase==1:
		var a=lerpf(224,491,flight)-107*sin(flight*PI)
		arrow(Vector2(233,233),Vector2(473,127),Color(SKY,.73))
		prop("pie",a,lerpf(243,109,flight),65,0,PAPER,0)
		cue_at(100,140,entry.ui.device_key("X")+"  CURL",GOLD)
		if f>.67:
			pop(486,184,"HIT!",MINT)
	else:
		cue_at(135,88,entry.ui.device_key("A")+"  DASH",MINT,172)
		cue_at(441,279,entry.ui.device_key("X")+"  WIDE",GOLD,171)
		prop("pie",lerpf(225,491,flight),lerpf(246,128,flight),62,0,PAPER,0)
		if f>.67:
			pop(450,185,"SAVE!",GOLD)
