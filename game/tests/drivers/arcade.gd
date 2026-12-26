extends RefCounted
# Produce physical left-stick / A / X intents only. Driver state belongs to this
# game instance. No global RNG calls, state writes or access to hidden replies.
const STILL := [Vector2.ZERO, false, false]
var intent := [STILL, STILL]
var cast := [-1, -1]
var release := [false, false]

func drive(g, i: int, frame: int) -> Array:
	match g.meta_info.id:
		"dating": return dating(g, i)
		"exam": return exam(g, i, frame)
		"disco": return disco(g, i, frame)
		"fishing": return fish(g, i, frame)
		"taxes": return taxes(g, i, frame)
		"slice": return slice(g, i, frame)
	return STILL

func dating(g, i: int) -> Array:
	if g.host == i:
		if g.phase == g.SECRET and g.age > 1.5:
			# Pick a shorter or longer visible line. The order changes per date.
			var lines: Array = g.DATES[g.prompt]
			var shorter: int = 0 if lines[1].length() < lines[2].length() else 1
			var a: bool = (shorter == g.favorite) != (i == 1)
			return [Vector2.ZERO, a, not a]
		if g.phase == g.CLAIM and g.age > 0.39:
			return [Vector2.LEFT if (g.turn + i) % 4 < 2 else Vector2.RIGHT, false, false]
	elif i == 1 and g.turn % 4 == 2:
		# Periodic blind wager, made before any claim or tell.
		return [Vector2.ZERO, g.phase == g.SECRET and g.age > 2.2, false]
	elif g.phase == g.GUESS and g.age > 0.75 + i * 0.26:
		# Seat one relies on a public tell. Seat two calls a periodic bluff.
		var bluff: bool = g.tell if i == 0 else g.turn % 3 == 0
		var pick: int = 1 - g.claim if bluff else g.claim
		return [Vector2.ZERO, pick == 0, pick == 1]
	return STILL

func fish(g, i: int, frame: int) -> Array:
	var q: Dictionary = g.rods[i]
	if cast[i] != q.cast:
		cast[i] = q.cast
		release[i] = false
		intent[i] = STILL
	if q.phase == g.DRIFT:
		var deep: bool = i == 0 or q.cast % 3 == 1
		return [Vector2.DOWN if deep else Vector2.UP, false, false]
	if q.phase == g.BITE:
		intent[i] = [Vector2.ZERO, q.age > 0.30 + i * 0.09, false]
	elif q.phase == g.REEL:
		# Sample the visible tension every 150 or 200 ms. Leave a safety margin.
		if frame % (9 + i * 3) == 0:
			var cool: bool = q.ice and q.heat >= 0.48 and (i == 0 or q.deep)
			if cool or q.heat < 0.23: release[i] = false
			elif q.heat > 0.63: release[i] = true
			intent[i] = [Vector2.ZERO, not release[i], cool]
	else:
		intent[i] = STILL
	return intent[i]

func taxes(g, i: int, frame: int) -> Array:
	# Two different tap cadences and preferred routes. Look one jump ahead.
	var row: Dictionary = g.accountants[i]
	if row.stun > 0.0 or frame % (38 + i * 9) != 8: return STILL
	var best := INF
	var move := STILL
	# The slower driver has time for at most two hops before most drops.
	# It reads the public stamps and waits if already on one. On 1.1 the
	# board has no stamps, so both seats use the original coin route.
	var refunds = g.get("refunds")
	var plan: bool = i == 1 and refunds != null and not refunds.is_empty()
	if plan and row.to in refunds: return STILL
	for direction in g.DIRS:
		for distance in [1, 2]:
			var cell: Vector2i = row.to + direction * distance
			if not g.inside(cell): continue
			if cell in g.danger and (g.lockout or g.timer < 0.90 + i * 0.15): continue
			var cost := 20.0
			for c in g.coins:
				cost = minf(cost, float(cell.distance_squared_to(c)))
			if not g.vacant(cell): cost += 1.6
			if cell in g.danger: cost += 0.25
			if distance == 2: cost += 0.06
			if i == 1 and direction.x != 0: cost += 0.045
			if plan:
				for target in refunds:
					var delta: Vector2i = (target - cell).abs()
					var steps := ceili(delta.x*0.5) + ceili(delta.y*0.5)
					if g.timer > steps * 47.0/60.0 + (0.25 if distance == 1 else 0.39):
						cost = minf(cost, -7.0 + 2.0 * steps)
			if cost < best:
				best = cost
				move = [Vector2(direction), distance == 1, distance == 2]
	return move

func slice(g, i: int, frame: int) -> Array:
	if g.serve > 0.0:
		intent[i] = STILL
		return STILL
	if frame % (8 + 2 * i) != 0: return intent[i]
	var player: Dictionary = g.skaters[i]
	var here: Vector2 = player.b.position
	var ball: Vector2 = g.pizza.position
	var goal := Vector2(1200 if i == 0 else 80, 390)
	var distance := here.distance_to(ball)
	var intercept: Vector2 = ball + g.pizza.linear_velocity * (0.13 if i == 0 else 0.08)
	var aim := here.direction_to(intercept)
	var shoot: bool = distance < 110 and player.kick <= 0.0
	if shoot:
		aim = ball.direction_to(goal) if i == 0 else Vector2.ZERO
	var dash: bool = player.dash <= 0.0 and distance > 310
	intent[i] = [aim, shoot, dash]
	return intent[i]

# Remember only what was visible, then make one fresh input. P1 rushes
# and can forget a position. P2 plays for accuracy and uses the stick.
var remembered := [[], []]
var submitted := [-1, -1]
func exam(g, i: int, frame: int) -> Array:
	if g.phase == g.LOOK:
		if frame % 17 == i:
			remembered[i] = g.cards.duplicate()
		return STILL
	var item: int = g.page * 2 + g.question
	if g.phase != g.ASK or item == submitted[i] or remembered[i].is_empty(): return STILL
	if g.age < 0.53 + 0.31 * i + 0.05 * g.spot + 0.06 * g.page: return STILL
	submitted[i] = item
	var choice: int = g.choices.find(remembered[i][g.spot])
	if (item + g.spot) % (4 + 3*i) == 1: choice = 1-choice
	if i == 1: return [Vector2.LEFT if choice == 0 else Vector2.RIGHT, false, false]
	return [Vector2.ZERO, choice == 0, choice == 1]

# Follow only the current, public icon. P1 alternates early/late, P2
# follows a little later and occasionally mixes up jump and spin.
var danced := [-1, -1]
func disco(g, i: int, _frame: int) -> Array:
	if g.beat >= g.moves.size() or danced[i] == g.beat: return STILL
	var cmd: int = g.moves[g.beat]
	if cmd == g.HOLD: return STILL
	var delays := [-0.16,0.06,0.03,-0.23,0.15] if i==0 else [0.09,0.13,0.23,0.04,0.02]
	if g.delta < delays[(g.beat+i)%5]: return STILL
	danced[i] = g.beat
	if i==0 and (g.beat+cmd)%6==0: cmd = (cmd+1)%6
	if i==1 and cmd>=4 and g.beat%3==0: cmd = 9-cmd
	if cmd<4: return [g.DIRS[cmd], false, false]
	return [Vector2.ZERO, cmd==4, cmd==5]
