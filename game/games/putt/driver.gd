extends RefCounted

# Use visible guides and the gold zone, never a bot's choice of aim or timing.
# P2 tries a first shot without switching on alternate greens.
func drive(g,i:int,frame:int)->Array:
	var c=g.lanes[i]
	var idle=[Vector2.ZERO,false,false]
	if c.sink>0 or c.v!=Vector2.ZERO or c.age<.2+i*.095:
		return idle
	if g._block(c,c.route) and c.age<.54 and frame%7==0:
		if i==0 or g.scores[i]%2==0 or c.age>.45:
			return [Vector2.ZERO,false,true]
	if c.age<.57:
		return idle
	var goal=(c.ball.distance_to(g._mirror(c,c.route))+42+i*30)/g.RANGE
	return [Vector2.ZERO,c.power<minf(goal,.97),false]
