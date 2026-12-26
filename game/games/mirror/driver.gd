extends RefCounted
# Both pads inspect the four visible portraits. P1 risks points sooner,
# P2 spends longer comparing eyes. Neither reads the target index.
const STILL:=[Vector2.ZERO,false,false]

func drive(g,i:int,_frame:int)->Array:
	if g.revealed or g.viewers[i].pick>=0: return STILL
	var when:float=(.89 if i==0 else 1.54)+.078*g.case_no
	if g.age<when-.2: return STILL
	var vote:=0
	for j in 4:
		if g.faces.count(g.faces[j])==1:
			vote=j
	if (g.case_no+1)%(3 if i==0 else 7)==0:
		vote=(vote+i+1)%4
	var wager:bool=i==0 or g.case_no%3==1
	return [g.DIRS[vote],g.age>=when and not wager,g.age>=when and wager]
