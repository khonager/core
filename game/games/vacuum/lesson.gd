extends "res://lessons/preview.gd"

func build():
	var goal=5+int((entry.count-4)/2)
	objective="Catch %d or ghosts win on time."%goal
	captions=["Aim and pull. One catch!", "Ghosts dash out of the cone.", "Sock in cone clogs the hose."]
	keycaps=["HOLD A","A","X"]
	people[0 if entry.solo==0 else 1].configure(entry.party.profiles[entry.solo])

func animate_step():
	var ghost=1 if entry.solo==0 else 0
	var motor=1-ghost
	var capture=progress(.1,.58)
	var dash=progress(1.2,1.62)
	var toss=progress(2.09,2.54)
	var jam=toss>=.92
	var hub=Vector2(143,206)
	var color=MINT if jam else RED
	if not jam:
		poly([158,185,567,104,567,309,158,226],Color("ff536461"))
		draw_line(hub,Vector2(567,104),RED,4,true)
		draw_line(hub,Vector2(567,309),RED,4,true)
		if phase==0:
			arrow(Vector2(402,245),Vector2(300,245),GOLD)
	prop("nozzle",232,206,109)
	cast(motor,143,184,"stumble" if jam else "hold",.82,1)
	prop("motor",143,216,147,0,PAPER,2)
	cue_at(136,48,"CATCHES  %d"%int(capture>=.97),color,161)
	if phase==0:
		if capture<.95:
			cast(ghost,503-230*capture,251-33*capture,"stumble",1.05-.6*capture,-1)
		else:
			pop(357,171,"+1",GOLD)
	elif phase==1:
		cast(ghost,438+60*dash,224-111*dash,"jump",.86,-1)
		arrow(Vector2(369,213),Vector2(428,127),MINT)
		if dash>.8:
			cue_at(347,58,"SAFE!",MINT)
	else:
		cast(ghost,483,229+43*toss,"hold",.88,-1)
		prop("sock",443-181*toss,201-48*sin(PI*toss),54,toss*TAU,PAPER,1)
		if jam:
			pop(358,110,"CLOG!",MINT)
