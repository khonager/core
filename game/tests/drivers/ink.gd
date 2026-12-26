extends RefCounted
# Two different pad strategies, using only the active memo and visible board.
func drive(g,i:int,frame:int) -> Array:
	if g.meta_info.id=="stamp":
		var desk = g.desks[i]
		var wait:float = (.60 if i==0 else .81) + g.policy*.052 + .18*sin(frame*.018+i)
		if desk.cool>0 or desk.age < wait:
			return [Vector2.ZERO,false,false]
		var approve:bool = g.accepts(desk.row)
		if frame%17 < (3 if i==0 else 1): approve = not approve
		if i==1: return [Vector2.RIGHT if approve else Vector2.LEFT,false,false]
		return [Vector2.ZERO,approve,not approve]
	return _skate(g,i,frame)

func _skate(g,i:int,frame:int) -> Array:
	var s = g.crew[i]
	# A chases paintable runs. B turns more, looking for dense splashes.
	if s.wait>0 or frame % (19 if i==0 else 21)!=0:
		return [Vector2.ZERO,false,false]
	var best := -INF
	var aim := Vector2.ZERO
	var charge := false
	var splash := 0
	var key := 0
	for d in g.DIRS:
		key += 1
		var q:Vector2i = s.cell+d
		if not g.grid.has_point(q): continue
		var score := 0.0
		var fresh := 0
		for j in 3:
			var tile:Vector2i = q+d*j
			if not g.grid.has_point(tile): break
			var k:int = g.index(tile)
			var rival:bool = g.owners[k]!=i and g.locked[k]<=g.elapsed
			if not rival: continue
			if j==0: splash += 1
			fresh += 1
			score += (1.0 if j==0 else .42) * (1.45 if g.owners[k]>=0 else 1.0)
		var worth:bool = fresh >= (2 if i==0 else 3) and s.a<=0
		if d==s.dir: score += .55 if i==0 else .12
		if d==-s.dir: score -= .3
		if q in g.occupied: score -= 2
		if worth: score += .62
		score += sin(1.83*key+frame*.065)*(1.07 if i==0 else .63)
		if score>best:
			best = score
			aim = Vector2(d)
			charge = worth
	var fling:bool = s.x<=0 and splash >= (3 if i==0 else 2)
	return [aim,charge and not fling,fling]
