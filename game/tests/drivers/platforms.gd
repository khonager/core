extends RefCounted

## Each seat only returns a stick and two physical button states. No score, timing
## or world mutation. Decisions use the visible stage, tickets and actor positions.
func drive(g, i: int, frame: int) -> Array:
	match g.meta_info.id:
		"glitter": return _race(g, i, frame)
		"train": return _train(g, i, frame)
		"planet": return _planet(g, i, frame)
		"reactor": return _repair(g, i, frame)
		"gravity": return _mail(g, i, frame)
		"chefs": return _soup(g, i, frame)
	return [Vector2.ZERO, false, false]

func _planet(g, i: int, frame: int) -> Array:
	var y := 0.0
	if g.pilot==i and g.clock>0.41:
		y = clampf((g.gate-g.ship)/64.0,-0.87,0.87)
	var board: bool = g.stage==g.Stage.INBOUND
	var shield: bool = i==g.guard and board and not g.shielded and g.deadline-g.clock<0.7 and frame%8==i
	var assist: bool = i not in [g.pilot,g.guard,g.sender] and g.clock>0.88
	var launch: bool = i==g.sender and g.stage==g.Stage.READY and absf(g.ship-g.gate)<33 and frame%16==i
	return [Vector2(0,y),shield or assist,launch]

func _train(g, i: int, frame: int) -> Array:
	var turn = g.next_turn(i)
	var y := 0.0
	if turn and turn.at-g.distance < 325 and turn.pick!=turn.lane and frame%13==3:
		y = turn.lane
	var queue = g.boarding()
	var whistle: bool = queue and queue.guard==i and not queue.rung and queue.wait>0.42 and frame%9==i
	var brake: bool = turn and turn.at-g.distance<125 and turn.pick!=turn.lane
	return [Vector2(0,y),whistle,brake]

func _race(g, i: int, frame: int) -> Array:
	var r = g.riders[i]
	var floor_id: int = r.floor_id()
	# Front runner takes the upper line. The second player often drops to the
	# lower route for the large star. Both leave time for their jumping arc.
	var low: bool = i == 1 and r.laps%3!=2
	var jump := false
	var dash := false
	if floor_id>=0:
		var margin: float = r.position.x - g.shelves[floor_id].position.x
		match floor_id:
			0: jump = not low and margin>33
			1, 3: jump = margin>0
			2: jump = margin>31 and (not low or g.big_star!=6)
			5, 6: jump = margin>35
	else:
		dash = r.velocity.y>230 and r.position.y>467 and frame%13==0
	# Avoid repeating jump when standing still at the starting line.
	return [Vector2.RIGHT * (0.95 if i==0 else 0.88),jump, dash]

func _repair(g, i: int, frame: int) -> Array:
	var w = g.crew[i]
	var x: float = w.position.x
	var pad: Vector2 = g.PADS[g.deliveries%2]
	var target := pad.x
	var jump: bool = pad.y<500 and w.position.y>620 and absf(x-target)<73
	var assist := false
	if g.carrier==i:
		target = g.CONSOLE.x
		jump = w.is_on_floor() and x>387
	elif g.carrier>=0:
		# Protect the carrier, then head back to the next pressure switch.
		target = minf(1100,g.crew[g.carrier].position.x+110)
		jump = w.is_on_floor() and w.position.y>620 and absf(target-x)>85
		assist = frame%90<50
	elif i!=g.deliveries%2:
		target = g.STATION.x
		jump = w.position.y>619 and absf(x-target)<65
	else:
		assist = frame%120<42
	var move := Vector2.RIGHT * signf(target-x) if absf(target-x)>12 else Vector2.ZERO
	return [move,jump,assist]

func _mail(g, i: int, frame: int) -> Array:
	var c = g.crew[i]
	# Find the nearest visible letter on the board. The seats examine ties
	# in opposite directions and have deliberately different reaction times.
	var queue := [c.square]
	var path := {}
	path[c.square] = -1
	var dir := -1
	while not queue.is_empty() and dir<0:
		var cell: int = queue.pop_front()
		for step in 4:
			var move := step if i==0 else 3-step
			var to: int = g.links[cell][move]
			if path.has(to):
				continue
			path[to] = move if cell==c.square else path[cell]
			if to in g.mail:
				dir = path[to]
				break
			queue.append(to)
	var heading: Vector2 = g.DIRECTIONS[dir] if dir>=0 else Vector2.ZERO
	return [heading,frame%(36+9*i)==4,frame%180==43]

func _soup(g, i: int, frame: int) -> Array:
	var cook = g.crew[i]
	# Two chefs divide one ticket left/right. Larger teams split by pot.
	var stove: int = i if g.n>2 else (0 if g.orders[0].cooldown<=0 else 1)
	var order = g.orders[stove]
	var item: int = order.wants[i]
	if g.n>2 and not order.needs(item):
		for candidate in order.wants:
			if order.needs(candidate):
				item = candidate
				break
	var target: Vector2 = g.STOVES[stove]
	if order.needs(item) and cook.item!=item:
		target = g.PANTRIES[item]
	# Try a throw while approaching the pot and repeat nearby if necessary.
	var range_limit := 212 if cook.item==item and target==g.STOVES[stove] else 119
	var use := target.distance_to(cook.position)<range_limit and frame%17==0
	var radius := 99.0
	for p in g.STOVES:
		if (cook.position.x-p.x)*(target.x-p.x)<0 and absf(cook.position.x-p.x)<184:
			radius = 24
			if cook.position.y<592:
				target = Vector2(cook.position.x,640)
			else:
				target = Vector2(p.x+signf(target.x-p.x)*117,616)
			break
	var move: Vector2 = cook.position.direction_to(target) if target.distance_to(cook.position)>radius else Vector2.ZERO
	return [move,use and not order.full(),order.full()]
