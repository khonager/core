extends "res://lessons/preview.gd"
const Portrait:=preload("res://games/mirror/portrait.gd")
const MIRRORS:=[Vector2(122,162),Vector2(304,81),Vector2(486,162),Vector2(304,242)]

func build():
	objective="Spot the odd ghost. Fastest correct +1."
	captions=["Three match. Who wears a crown?", "Hold that direction + A for 2 points.", "Or aim + X. Right +4, wrong −3."]
	keycaps=["LOOK","STICK + A","MOVE + X"]

func animate_step():
	# Mirror the live compass exactly, with a slowed first comparison.
	var right:bool=phase==2
	var answer:=2 if right else 0
	var found:bool=f>.4 or phase==1
	var won:bool=phase>0 and f>.39
	var col:=GOLD if right else MINT
	for j in 4:
		var at:Vector2=MIRRORS[j]
		var target:=j==answer
		prop("glass",at.x,at.y,172)
		var look:=Portrait.HAND+(Portrait.HAT if target else 0)
		Portrait.paint(self,assets["bellhop"],at,look,.55,0 if reduced else t)
		if target and found:
			var spot:=at+Vector2(0,-40)
			draw_arc(spot,29,0,TAU,28,INK,7,true)
			draw_arc(spot,29,0,TAU,28,col,4,true)
	if phase==0:
		cue_at(111,49,"ODD HAT?",GOLD,153)
	else:
		var side:=1 if right else -1
		var reach:=50+40*smoothstep(.05,.39,f)
		arrow(Vector2(304,162),Vector2(304+side*reach,162),col)
		cue_at(485 if right else 122,265,"RIGHT  +  X" if right else "LEFT  +  A",col,157)
		if won: pop(480 if right else 121,47,"+4" if right else "+2",col)
	cast(0,76 if right else 529,320,"win" if won else "idle",.71,1 if right else -1)
