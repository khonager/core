extends "res://lessons/preview.gd"
func build():
	objective="Score the most. Ghost +3, bells +1."
	captions=["Tap to launch or relaunch.", "Flip as the ball reaches the bat.", "Nudge sideways. Flips reset targets."]
	keycaps=["A / X", "A / X", "MOVE"]
func animate_step():
	var p=progress(.21,.84)
	var q=progress(.9,1.48)
	var r=progress(1.46,2.76)
	var u=progress(2,2.47)
	var angle=.39-progress(1.39,1.62)+progress(1.75,2.23)
	tile(132,19,381,307,Color("391e49"),SKY,4,30)
	prop("bell",205,99,74)
	prop("ghost",404,79,104)
	prop("blade",231,259,149,angle,SKY)
	prop("blade",417,259,149,PI-.39,LIME)
	word(193,300,"X",26,SKY,53,true)
	word(455,300,"A",26,LIME,53,true)
	cast(0,76,272,"win" if t>2.53 else "hold",.95)
	var x=336-p*85-q*10+r*39+u*113
	var y=241-120*p+99*q-110*r
	if t>2.46:
		pop(498,62,"+3!",MINT)
	if phase==1:
		cue_at(241,45,"FLIP",SKY)
	if phase==2:
		arrow(Vector2(239,190),Vector2(357,190))
	prop("orb",x,y,46,t*4,PAPER,0)
