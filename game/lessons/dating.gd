extends "res://lessons/preview.gd"
func build():
	objective="Collect hearts. Wrong picks pay the host."
	captions=["Host picks. Guests can bet 2.", "Host picks a claim. Lying is OK.", "Guess the secret for 1 heart."]
	keycaps=["A / X","MOVE","A / X"]

func animate_step():
	var reveal=t>=2.41
	var picked=t>.28
	prop("ghost",304,209+5*sin(t*5),149)
	cast(0,104,286,"hold" if not reveal else "lose",1.01)
	cast(1,504,286,"win" if reveal else "idle",1.01,-1)
	cue_at(104,309,"HOST   0",GOLD)
	cue_at(504,309,"GUEST   1" if reveal else "GUEST   0",SKY)
	cue_at(104,101,"SECRET   A" if picked and (phase==0 or reveal) else "HIDDEN   ?",LIME,160)
	if phase==0:
		cue_at(486,101,"Hold until bell",SKY,182)
		cue_at(486,60,"Bet 2 now?",GOLD,168)
		if picked: cue_at(291,101,"HIDDEN",GOLD,136)
	else:
		tile(193,24,227,54,PAPER,INK,4,21)
		poly([204,55,220,78,185,90],PAPER)
		word(303,51,"I picked X!",28,INK,198,true)
	if phase==1:
		cue_at(504,101,"Wait to see",SKY,165)
		cue_at(303,107,"BLUFF?",GOLD)
	if phase==2:
		cue_at(504,101,"GUESS   A",LIME,165)
		if reveal:
			cue_at(303,107,"BLUFF!",RED)
			pop(504,49,"+1 HEART",RED)
