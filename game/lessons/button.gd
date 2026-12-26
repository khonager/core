extends "res://lessons/preview.gd"

var goal=0
func build():
	goal=2+ceili((entry.count-1)*1.5)
	objective="Host needs %d points in 5 rounds."%goal
	captions=["Host sets a trap. Crew dodge.", "Crew fake a spot. Host can scan.", "Lock in. Early trap adds 1 on a hit."]
	keycaps=["MOVE","X","A"]
	var crew=range(entry.count)
	crew.erase(entry.solo)
	for i in 2:
		people[i].configure(entry.party.profiles[crew[i]])

func animate_step():
	var flip=progress(2.04,2.35)
	var sprung=progress(2.34,2.61)
	var hit=t>=2.35
	tile(18,12,572,58,INK,RED,3,14)
	word(118,41,"P%d   HOST"%(entry.solo+1),26,RED,169,true)
	word(301,41,"TRAP   DOWN" if hit else "TRAP   ?",26,PAPER,170,true)
	word(486,41,"%d / %d PTS"%[2 if hit else 0,goal],25,GOLD,151,true)
	var dirs=[Vector2.LEFT,Vector2.UP,Vector2.DOWN,Vector2.RIGHT]
	for i in 4:
		var x=87+i*145
		var col=[RED,SKY,GOLD,LIME][i]
		var y=261-58*sprung if i==2 else 261
		prop("base",x,281,142)
		prop("cap",x,y,122,0,col)
		var v=dirs[i]
		var at=Vector2(x,304)
		arrow(at-v*17,at+v*17,col)
	if phase==0:
		cue_at(288,109,"HOST PICKS IN SECRET",GOLD,221)
	elif phase==1:
		cue_at(228,105,"DECOY",SKY,128)
		cue_at(87,112,"REAL",MINT,105)
		arrow(Vector2(180,201),Vector2(128,201),MINT)
		draw_arc(Vector2(87,200),44,0,TAU,32,MINT,3,true)
	elif hit:
		cue_at(103,117,"SAFE",MINT,111)
		cue_at(277,105,"HIT  +1",RED,126)
		cue_at(277,149,"EARLY  +1",GOLD,137)
	else:
		cue_at(303,109,"EARLY LOCK",GOLD,167)
	cast(0,232-145*flip,249-51*sin(PI*flip),"jump" if flip>0 and flip<1 else "hold",.85)
	cast(1,377+78*sprung,249-62*sprung,"jump" if hit else "idle",.85,-1,sprung*.72)
