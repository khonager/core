extends "res://core/arena.gd"

const JumpControls = preload("res://games/jumper.gd")
const PATH := "res://games/chefs/"
const DINER := preload("res://games/chefs/diner.svg")
const PANTRY := preload("res://games/chefs/pantry.svg")
const POT := preload("res://games/chefs/pot.svg")
const CRITIC := preload("res://games/chefs/critic.svg")
const FOODS := [
	preload("res://games/chefs/tomato.svg"),preload("res://games/chefs/cheese.svg"),
	preload("res://games/chefs/fish.svg"),preload("res://games/chefs/broccoli.svg")
]
const PANTRIES := [Vector2(103,410),Vector2(103,607),Vector2(1177,410),Vector2(1177,607)]
const STOVES := [Vector2(419,499),Vector2(861,499)]
const MINT := Color("78ffba")
const HEAT := Color("ff735e")
const CREAM := Color("ffefb5")
const REACH := 135.0
const THROW := 287.0
const FLIGHT := 0.39

static func info() -> Dictionary:
	return {
		"id":"chefs","title":"Disaster Chefs", "mode":"Co-op", "min":2,"max":8,
		"duration":52, "tagline":"Our critic once sent back water.",
		"rules":["Press A at a shelf to grab food.", "Match the ticket. A adds or tosses.", "Hold X by full pots before they burn!"],
		"controls":["Move", "Grab / toss", "Stir & serve"], "roles":["Chef"],
		"assets":[PATH+"diner.svg",PATH+"critic.svg",PATH+"pot.svg",PATH+"pantry.svg",
			PATH+"tomato.svg",PATH+"cheese.svg",PATH+"fish.svg",PATH+"broccoli.svg"],
		"color":"ff9563","metric":"TIPS"
	}

class Prompt:
	extends "res://core/paint.gd"
	var action := ""
	var shade := Color.WHITE

	func _draw() -> void:
		if action == "":
			return
		var width := 104 if action.length()>1 else 32
		tile(-width/2,-15,width,30,INK,shade,2,9)
		word(0,0,action,17,shade,width-5)

class Cook:
	extends CharacterBody2D
	var rig: Node2D
	var badge: Node2D
	var tray: Sprite2D
	var item := -1
	var job := -1
	var stove := -1
	var delay := 0.0
	var rest := 0.0
	var face := 1.0
	var stirring := false
	var posture := 0.85
	var carrying_time := 0.0
	var prompt := Prompt.new()

class Ingredient:
	extends Sprite2D
	var owner_id: int
	var stove: int
	var food: int
	var origin: Vector2
	var age := 0.0

class Ticket:
	var wants: Array = []
	var added: Array = []
	var progress := 0.0
	var patience := 8.0
	var human_help := false
	var cooldown := 0.0
	var stirrers: Array = []
	var impatient := false
	var incoming: Array[int] = []

	func full() -> bool:
		return added.size() == wants.size()

	func needs(item: int) -> bool:
		return wants.has(item) and not added.has(item) and not incoming.has(item)

var crew: Array[Cook] = []
var orders: Array[Ticket] = []
var airborne: Array[Ingredient] = []
var goal := 4
var served := 0
var humans := 0
var anger := 0.0
var review := "I'M WAITING."
var review_left := 0.0
var _dice := RandomNumberGenerator.new()

func begin() -> void:
	_dice.seed = randi()
	goal = 4+int(n>=4)+int(n>=6)+int(n==8)
	for j in 2:
		orders.append(Ticket.new())
		_request(j)
	for i in n:
		var c := Cook.new()
		add_child(c)
		crew.append(c)
		c.position = Vector2(265 + 750.0*(i%2) - 128*floori(i/4.0)*(i%2*2-1), 441 + 197*((i/2)%2))
		c.face = 1.0 if i%2==0 else -1.0
		c.posture = 1.0 if n<=4 else 0.81
		c.collision_layer = 0
		c.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
		c.collision_mask = 1
		var shape := CollisionShape2D.new()
		shape.shape = CircleShape2D.new()
		shape.shape.radius = 21
		c.add_child(shape)
		c.rig = actor(i,c,Vector2.ZERO,c.posture,false)
		c.rig.pose("idle",0,c.face)
		c.badge = tag(i,c,Vector2(0,-130*c.posture))
		c.tray = Sprite2D.new()
		c.tray.scale = Vector2.ONE*0.68
		c.add_child(c.tray)
		c.add_child(c.prompt)
		c.prompt.position.y = 19
		c.prompt.shade = tint(i)
		c.prompt.z_index = 180
		c.delay = 0.3 + i*0.1
	# Counters block feet but their fronts remain accessible.
	for p in PANTRIES+STOVES:
		var counter := StaticBody2D.new()
		var hit := CollisionShape2D.new()
		hit.shape = RectangleShape2D.new()
		hit.shape.size = Vector2(127,75)
		counter.position = p
		counter.add_child(hit)
		add_child(counter)
	_update_status()

func _request(j: int) -> void:
	var ticket := orders[j]
	var old := ticket.wants
	var pair: Array
	for attempt in 8:
		pair = [_dice.randi_range(0,1),_dice.randi_range(2,3)]
		if n>=5:
			var extra := [0,1,2,3].filter(func(k): return k not in pair)
			pair.append(extra[_dice.randi_range(0,extra.size()-1)])
		if pair != old and (orders.size()<2 or pair!=orders[1-j].wants):
			break
	ticket.wants = pair
	ticket.added = []
	ticket.stirrers = []
	ticket.human_help = false
	ticket.impatient = false
	ticket.cooldown = 0.0 if elapsed==0 else 0.82
	ticket.progress = 0
	ticket.patience = 9.0
	for c in crew:
		if c.stove == j:
			c.stove = -1

func _update_status() -> void:
	status = "SERVED  %d / %d    •    A  GRAB / TOSS     •    HOLD X  TO SERVE"%[served,goal]

func _say(words: String, angry: bool=false) -> void:
	review = words
	review_left = 1.55
	if angry:
		anger = 1.4
		sfx("squawk",0.6)

func _serve(j: int) -> void:
	served += 1
	for i in orders[j].stirrers:
		scores[i] += 2
	burst(STOVES[j]-Vector2(0,65),MINT,15)
	sfx("score",0.8)
	popup(STOVES[j]-Vector2(0,100),"SERVED!",MINT)
	_say(["EDIBLE.","I'M MOVED.","LESS BAD.","FINE.","IT'S WARM."][served%5])
	_request(j)
	_update_status()
	if served>=goal:
		finish(range(n),"%d bowls served. One whole star!"%goal)

func _reserved(food: int, stove: int) -> bool:
	# Leave the approach clear for a human already coming from a shelf.
	# Expire reservations so a distracted player cannot freeze a ticket.
	for k in n:
		if not cpu(k) and crew[k].item == food and crew[k].carrying_time<1.6:
			if crew[k].position.distance_to(STOVES[stove])<370:
				return true
	return false

func _choose_job(i: int) -> void:
	var c := crew[i]
	# Reserve missing ingredients in transit. A human with groceries has first
	# claim. In a mixed group, bots can finish only human-prepped orders.
	if c.stove>=0:
		var t := orders[c.stove]
		if c.job==-1 and t.full() and (humans==0 or t.human_help):
			return
		if t.needs(c.job) and not _reserved(c.job,c.stove):
			return
	c.stove = -1
	c.job = -1
	var best := INF
	for j in 2:
		var t := orders[j]
		if t.cooldown>0:
			continue
		var distance := c.position.distance_to(STOVES[j])
		if t.full() and (t.human_help or humans==0):
			if not t.stirrers.is_empty():
				continue
			var cost: float = distance - 750
			if cost < best:
				best = cost
				c.stove = j
				c.job = -1
			continue
		for food in t.wants:
			if not t.needs(food) or _reserved(food,j):
				continue
			var reserved := false
			for k in n:
				if k==i:
					continue
				var other := crew[k]
				if cpu(k) and other.stove==j and other.job==food:
					reserved = true
			if reserved:
				continue
			var cost: float = distance if c.item==food else c.position.distance_to(PANTRIES[food])+PANTRIES[food].distance_to(STOVES[j])
			for k in n:
				if not cpu(k) and crew[k].item==food:
					cost += 640.0
			cost -= t.added.size()*97
			if cost < best:
				best = cost
				c.stove = j
				c.job = food

func _chef_ai(i: int) -> Array:
	var c := crew[i]
	if c.delay>0:
		return [Vector2.ZERO,false,false]
	_choose_job(i)
	var target := Vector2(282+(i*91)%690,644)
	var use := false
	var stir := false
	if c.stove!=-1:
		target = STOVES[c.stove]
		if c.job!=-1 and c.item!=c.job:
			target = PANTRIES[c.job]
		if c.position.distance_to(target)<111.0:
			stir = c.job<0
			use = not stir
			if use:
				c.delay = [0.62,0.42,0.32][difficulty]+_dice.randf_range(0,0.2)
			return [Vector2.ZERO,use,stir]
	# The open front aisle joins both sides around the pair of solid stoves.
	for p in STOVES:
		if target!=p and (c.position.x-p.x)*(target.x-p.x)<0 and absf(c.position.x-p.x)<184:
			if c.position.y<592:
				target = Vector2(c.position.x,640)
			else:
				target = Vector2(p.x+signf(target.x-p.x)*117,616)
			break
	if c.position.distance_to(target)<20:
		return [Vector2.ZERO,false,false]
	var pace: float = [0.59,0.73,0.88][difficulty]
	return [c.position.direction_to(target)*pace,use,stir]

func _near(position_at: Vector2, stands: Array) -> int:
	var found := -1
	var distance := REACH
	for k in stands.size():
		var d := position_at.distance_to(stands[k])
		if d < distance:
			distance = d
			found = k
	return found

func _throw_to(c: Cook) -> int:
	if c.item<0:
		return -1
	for j in 2:
		var delta: Vector2 = STOVES[j]-c.position
		if orders[j].cooldown<=0 and orders[j].needs(c.item) and delta.length()<THROW and delta.x*c.face>0:
			return j
	return -1

func _arc(origin: Vector2, stove: int, t: float) -> Vector2:
	var target: Vector2 = STOVES[stove]-Vector2(0,39)
	return origin.lerp(target,t) - Vector2(0,(67 if reduced else 345)*t*(1-t))

func _toss(c: Cook, i: int, stove: int) -> void:
	var p := Ingredient.new()
	p.owner_id = i
	p.food = c.item
	p.stove = stove
	p.texture = FOODS[c.item]
	p.origin = c.position + Vector2(c.face*43,-43)*c.posture
	p.position = p.origin
	p.scale = Vector2.ONE*0.68
	p.z_index = 180
	add_child(p)
	# Reserve the airborne ingredient before the next player acts. A second
	# cook cannot add a duplicate, and the pot only boils once it lands.
	orders[stove].incoming.append(c.item)
	airborne.append(p)
	c.tray.texture = null
	c.item = -1
	sfx("launch",0.57)

func _land(i: int, stove: int, item: int, tossed: bool) -> void:
	var t := orders[stove]
	t.added.append(item)
	scores[i] += 2 if tossed else 1
	t.human_help = t.human_help or not cpu(i)
	burst(STOVES[stove]-Vector2(0,49),MINT,6)
	sfx("splash",0.53)
	if tossed:
		popup(STOVES[stove]-Vector2(0,95),"TOSS +2",tint(i))
	if t.full():
		sfx("steam",0.64)
		_say("HURRY UP!")

func _flight(dt: float) -> void:
	for k in range(airborne.size()-1,-1,-1):
		var p := airborne[k]
		p.age += dt
		var t := minf(1,p.age/FLIGHT)
		p.position = _arc(p.origin,p.stove,t)
		if not reduced:
			p.rotation = t*TAU
		if t>=1:
			orders[p.stove].incoming.erase(p.food)
			_land(p.owner_id,p.stove,p.food,true)
			airborne.remove_at(k)
			p.queue_free()

func _action(i: int, stove: int) -> void:
	var c := crew[i]
	var shelf := _near(c.position,PANTRIES)
	if shelf>=0 and shelf==c.item and not cpu(i):
		var pot := _throw_to(c)
		if pot>=0:
			_toss(c,i,pot)
			return
	if shelf>=0:
		c.carrying_time = 0.0
		c.item = shelf
		c.tray.texture = FOODS[shelf]
		sfx("pickup",0.36 if cpu(i) else 0.73)
		return
	if stove<0 and c.item>=0 and not cpu(i):
		var target := _throw_to(c)
		if target>=0:
			_toss(c,i,target)
			return
	if stove<0 or c.item==-1:
		if not cpu(i):
			popup(c.position-Vector2(0,74),"GET FOOD!" if c.item<0 else "CLOSER!",CREAM)
		return
	var t := orders[stove]
	if t.cooldown>0:
		return
	if t.needs(c.item):
		_land(i,stove,c.item,false)
		c.item = -1
		c.tray.texture = null
	elif not cpu(i):
		popup(c.position-Vector2(0,92),"WRONG POT!",HEAT)
		sfx("buzz",0.52)
		c.rest = 0.3

func _update_cook(i: int, dt: float) -> void:
	var c := crew[i]
	c.stirring = false
	c.carrying_time += dt
	c.rest -= dt
	c.delay -= dt
	var command := _chef_ai(i) if cpu(i) else [stick(i),tap(i),held(i,"x")]
	var move: Vector2 = command[0]
	c.velocity = move * 362 if c.rest<=0 else Vector2.ZERO
	# Gentle spacing keeps two helpers from occupying the same counter spot.
	for other in crew:
		if other == c:
			continue
		var gap := c.position - other.position
		if gap.length() < 65:
			c.velocity += gap.normalized() * (65-gap.length()) * (1.85 if cpu(i) else 0.6)
	c.move_and_slide()
	c.position = c.position.clamp(Vector2(111,422),Vector2(1169,679))
	if absf(move.x)>0.05:
		c.face = signf(move.x)
	var stove := _near(c.position,STOVES)
	if command[1] and c.rest<=0:
		_action(i,stove)
	if command[2] and stove>=0 and orders[stove].full():
		c.stirring = true
		c.face = signf(STOVES[stove].x - c.position.x)
		if c.face==0:
			c.face = 1
		orders[stove].stirrers.append(i)
	c.tray.position = Vector2(c.face*43,-43)*c.posture
	c.rig.pose("emote" if c.stirring else "hold" if c.item>=0 else "move" if move.length()>0.1 else "idle",elapsed,c.face)
	c.z_index = int(c.position.y/8)
	c.badge.position = Vector2(0,-130*c.posture)
	c.prompt.action = ""
	if not cpu(i):
		c.z_index += 2
		var shelf := _near(c.position,PANTRIES)
		if stove>=0:
			c.prompt.action = "X  STIR" if orders[stove].full() else "A  ADD" if orders[stove].needs(c.item) else ""
		elif c.item>=0 and _throw_to(c)>=0 and (shelf<0 or shelf==c.item):
			c.prompt.action = "A  TOSS"
		elif shelf>=0:
			c.prompt.action = "A"
	c.prompt.queue_redraw()

func step(dt: float) -> void:
	anger -= dt
	review_left -= dt
	humans = 0
	for i in n:
		if not cpu(i):
			humans += 1
	for t in orders:
		t.stirrers.clear()
		t.cooldown -= dt
	for i in n:
		_update_cook(i,dt)
	_flight(dt)
	JumpControls.place_tags(crew)
	for j in 2:
		var t := orders[j]
		if not t.full():
			continue
		if not t.stirrers.is_empty():
			t.progress += dt*(1+0.28*(t.stirrers.size()-1))
		else:
			t.progress = maxf(0,t.progress-dt*0.3)
		t.patience -= dt
		if t.progress>=1.15:
			_serve(j)
			if done:
				return
		elif t.patience<=0:
			_say("BURNT!",true)
			burst(STOVES[j],HEAT,10)
			popup(STOVES[j]-Vector2(0,50),"REMAKE!",HEAT)
			_request(j)
		elif t.patience<3 and not t.impatient:
			t.impatient = true
			sfx("alarm",0.8)
			_say("LAST CALL!",true)
	if left<=0:
		finish([], "%d / %d bowls. The critic ate the menu."%[served,goal])

func _ticket(j: int) -> void:
	var ticket := orders[j]
	var stove: Vector2 = STOVES[j]
	var center := Vector2(stove.x,199)
	var full := ticket.full()
	var color := HEAT if full and ticket.patience<3 else MINT if full else CREAM
	draw_line(center+Vector2(0,51),stove-Vector2(0,50),Color("60284252"),9,true)
	tile(center.x-118,center.y-68,236,133,INK,color,5,21,6)
	if ticket.cooldown>0:
		label_at(center,"NEXT!",29,CREAM)
	elif full:
		label_at(center-Vector2(0,36),"HOLD  X",25,color)
		label_at(center,"STIR  %ds"%ceili(ticket.patience),29,PAPER)
		tile(center.x-99,center.y+25,198,20,Color("48324d"),Color.TRANSPARENT,0,9)
		if ticket.progress>0:
			tile(center.x-99,center.y+25,198*minf(1,ticket.progress/1.15),20,color,Color.TRANSPARENT,0,9)
	else:
		label_at(center-Vector2(0,39),"ORDER  %d"%(j+1),22,color)
		for k in ticket.wants.size():
			var dish: int = ticket.wants[k]
			var p := center + Vector2((k-(ticket.wants.size()-1)*0.5)*75,14)
			var filled := dish in ticket.added
			draw_circle(p,34,Color("34634c") if filled else Color("503544"))
			draw_texture_rect(FOODS[dish],Rect2(p-Vector2(29,29),Vector2(58,58)),false,Color("7d726f") if filled else Color.WHITE)
			if dish in ticket.incoming:
				draw_arc(p,33,0,TAU,32,CREAM,4,true)
			if filled:
				draw_polyline(PackedVector2Array([p+Vector2(-19,0),p+Vector2(-4,15),p+Vector2(21,-15)]),MINT,8,true)
	draw_texture(POT,stove-Vector2(96,72))
	if full:
		for k in 5:
			var time := fmod((0.6 if reduced else elapsed*1.1)+k*0.27,1)
			draw_circle(stove+Vector2((k-2)*18+cos(time*7)*4,-58-time*57),6+11*time,Color(1.0,0.93,0.83,0.66-time*0.55))
	else:
		for k in ticket.added.size():
			draw_texture_rect(FOODS[ticket.added[k]],Rect2(stove+Vector2(-35+k*20,-69),Vector2(32,32)),false)
	label_at(stove+Vector2(0,2),"X" if full else str(j+1),26,color,7)

func _draw() -> void:
	draw_texture(DINER,Vector2.ZERO)
	if crew.is_empty():
		return
	var bob := 0.0 if reduced else 3*sin(elapsed*3)
	draw_texture_rect(CRITIC,Rect2(563,127+bob,154,113),false,Color("ffb29c") if anger>0 else Color.WHITE)
	tile(537,238,206,45,INK,CREAM,3,14,4)
	label_at(Vector2(640,260),review if review_left>0 else "THE CRITIC",21,HEAT if anger>0 else CREAM)
	for j in 4:
		var p: Vector2 = PANTRIES[j]
		draw_texture(PANTRY,p-Vector2(77,67))
		draw_texture(FOODS[j],p-Vector2(40,84))
		label_at(p+Vector2(0,12),["TOMATO","CHEESE","FISH","GREENS"][j],17,PAPER,5)
	for j in 2:
		_ticket(j)
	for i in n:
		var c := crew[i]
		var floor_at := c.position
		draw_set_transform(floor_at,0,Vector2(1,0.32))
		draw_circle(Vector2.ZERO,41,Color("7b32426b"))
		draw_set_transform(Vector2.ZERO)
		if cpu(i):
			continue
		var shelf := _near(c.position,PANTRIES)
		var stove := _near(c.position,STOVES)
		var focus := Vector2.ZERO
		if shelf>=0 and c.prompt.action=="A":
			focus = PANTRIES[shelf]
		elif stove>=0:
			focus = STOVES[stove]
		elif c.item>=0:
			var target := _throw_to(c)
			if target>=0:
				for k in range(1,11):
					var point := _arc(c.position+c.tray.position,target,k*0.09)
					draw_circle(point,5,INK)
					draw_circle(point,3,tint(i))
		if focus!=Vector2.ZERO:
			draw_arc(focus,92+i*3,0,TAU,48,tint(i),4,true)
