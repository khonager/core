extends "res://core/arena.gd"

const PATH := "res://games/gravity/"
const HALL := preload("res://games/gravity/hall.svg")
const DRAWER := preload("res://games/gravity/drawer.svg")
const STAMP := preload("res://games/gravity/stamp.svg")
const WARM := Color("ffdf67")
const EDGE := Vector2(50,148)
const CELL := Vector2(118,106)
const DIRECTIONS := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
const SPAWNS := [0,49,9,40,1,39,10,48]
# Each layout has a single strongly connected graph of landing squares.
const ROOMS := [[2,3,6,13,18,20,32,47],[3,16,17,20,26,29,34,42,46],[2,3,18,20,22,28,34,41,47]]

static func info() -> Dictionary:
	return {
		"id":"gravity", "title":"Gravity Complaint Department", "mode":"Free", "min":2, "max":8,
		"duration":40, "tagline":"All grievances must be filed sideways.",
		"rules":["Aim in four directions. Flip to slide.", "Stop on letters to score. Most wins.", "Express mail is worth two. X hints."],
		"controls":["Aim", "Flip", "Hint"], "roles":["Clerk"],
		"assets":[PATH+"hall.svg",PATH+"drawer.svg",PATH+"stamp.svg"],
		"color":"ffc56b", "metric":"MAIL"
	}

class Clerk:
	extends CharacterBody2D
	var rig: Node2D
	var badge: Node2D
	var pivot := Node2D.new()
	var square := -1
	var target := -1
	var aim := 1
	var falling := 3
	var delay := 0.0
	var queued := 0.0
	var hint := 0.0
	var hint_wait := 0.0
	var speed := 0.0
	var wobble := 0.0
	var age := 0.0

func _center(square: int) -> Vector2:
	return EDGE + (Vector2(square%10, square/10)+Vector2(0.5,0.5))*CELL

func _rect_body(body: PhysicsBody2D, extent: Vector2, at: Vector2) -> void:
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = extent
	body.add_child(shape)
	body.position = at
	add_child(body)

var crew: Array[Clerk] = []
var mail: Array[int] = []
var walls: Array = []
var links: Dictionary = {}
var destinations: Array[int] = []
var recent: Array[int] = []
var express := -1
var rush := 0.0
var mirrored := false
var _dice := RandomNumberGenerator.new()
var inverted := false

func _orient(cell: int) -> int:
	var x := 9-cell%10 if mirrored else cell%10
	var y := 4-cell/10 if inverted else cell/10
	return x+10*y

# Construct exactly the same destinations the physics walls allow. Used for
# reachable mail placement, player hint arrows and bot route choices.
func _wire_room() -> void:
	for cell in 50:
		if cell in walls:
			continue
		links[cell] = []
		for dir in DIRECTIONS:
			var next := cell
			while true:
				var x: int = next % 10 + int(dir.x)
				var y: int = next / 10 + int(dir.y)
				var k := x+y*10
				if x<0 or x>=10 or y<0 or y>=5 or k in walls:
					break
				next = k
			links[cell].append(next)
			if not destinations.has(next) and next != cell:
				destinations.append(next)

func _new_mail() -> void:
	var possible: Array[int] = []
	for cell in destinations:
		if cell in mail or cell in recent:
			continue
		var clear := true
		for c in crew:
			if cell == c.square or c.target == cell:
				clear = false
				break
		if clear:
			possible.append(cell)
	if possible.is_empty():
		for cell in destinations:
			if cell not in mail:
				possible.append(cell)
	# Prefer open sectors over filling a single blind alley with every
	# target. A crowded clerk can choose a second route instead.
	var outside: Array[int] = []
	for cell in possible:
		var far := true
		for other in mail:
			if _center(cell).distance_to(_center(other))<417:
				far = false
				break
		if far:
			outside.append(cell)
	mail.append(_pick(outside if not outside.is_empty() else possible))

func _pick(choices: Array):
	return choices[_dice.randi_range(0,choices.size()-1)]

func _express() -> void:
	var choices: Array = mail.filter(func(k): return k!=express)
	express = _pick(choices)
	rush = 7.0

func _route(cell: int) -> Array:
	var paths := {}
	paths[cell] = []
	var queue := [cell]
	while not queue.is_empty():
		var inspect: int = queue.pop_front()
		for j in 4:
			var target: int = links[inspect][j]
			if paths.has(target):
				continue
			paths[target] = paths[inspect] + [j]
			if mail.has(target):
				return paths[target]
			queue.append(target)
	return []

func _next_move(cell: int) -> int:
	var route := _route(cell)
	return -1 if route.is_empty() else route[0]

func begin() -> void:
	_dice.seed = randi()
	mirrored = _dice.randi()%2==1
	inverted = _dice.randi()%2==1
	for cell in _pick(ROOMS):
		walls.append(_orient(cell))
	_wire_room()
	_rect_body(StaticBody2D.new(),Vector2(1290,20),Vector2(640,138))
	_rect_body(StaticBody2D.new(),Vector2(1290,20),Vector2(640,688))
	_rect_body(StaticBody2D.new(),Vector2(20,660),Vector2(40,400))
	_rect_body(StaticBody2D.new(),Vector2(20,660),Vector2(1240,400))
	for cell in walls:
		_rect_body(StaticBody2D.new(),CELL,_center(cell))
	for i in n:
		var c := Clerk.new()
		c.square = _orient(SPAWNS[i])
		c.z_index = 0 if cpu(i) else 3
		if c.square in walls:
			c.square = _pick(destinations.filter(func(v):return v not in SPAWNS))
		c.target = c.square
		c.aim = 1 if c.square%10<5 else 0
		c.falling = 2 if c.square<10 else 3 if c.square>=40 else 0 if c.square%10==0 else 1
		c.pivot.rotation = DIRECTIONS[c.falling].angle()-PI/2
		c.delay = _dice.randf_range(0.4,1.3) if cpu(i) else 0.0
		c.collision_layer = 0
		c.collision_mask = 1
		_rect_body(c,CELL-Vector2(2,2),_center(c.square))
		c.add_child(c.pivot)
		c.rig = actor(i,c.pivot,Vector2(0,43),0.72,false)
		c.badge = tag(i,c,Vector2(-31,-22))
		c.badge.scale = Vector2.ONE*0.81
		crew.append(c)
	for j in 3+int(n>=4)+int(n>=7):
		_new_mail()
	_express()
	status = "LAND ON MAIL   •   EXPRESS +2    /    X ROUTE"
	_arrange()

func _bot_move(c: Clerk) -> void:
	var best := _next_move(c.square)
	var roll := _dice.randf()
	if roll < [0.19,0.09,0.03][difficulty]:
		var options := []
		for j in 4:
			if links[c.square][j] != c.square:
				options.append(j)
		best = _pick(options)
	if best >= 0:
		c.aim = best
		c.queued = 0.15

func _fly(c: Clerk, i: int, dt: float) -> void:
	c.speed = minf(1120,c.speed+3100*dt)
	c.age += dt
	var motion: Vector2 = DIRECTIONS[c.falling] * c.speed*dt
	var remain := _center(c.target)-c.position
	var hit := c.move_and_collide(motion)
	if hit or remain.length() < motion.length()+0.1:
		c.square = c.target
		c.wobble = 0.16
		c.position = _center(c.square)
		c.delay = [0.89,0.49,0.18][difficulty]+_dice.randf_range(0,0.21 if difficulty==2 else 0.27) if cpu(i) else 0.065
		c.speed = 0
		c.age = 0
		if mail.has(c.square):
			var urgent := express==c.square
			scores[i] += 2 if urgent else 1
			mail.erase(c.square)
			recent.append(c.square)
			if recent.size()>5:
				recent.pop_front()
			_new_mail()
			if urgent:
				_express()
			popup(c.position-Vector2(0,14),"EXPRESS +2" if urgent else "FILED!",tint(i))
			burst(c.position,WARM)
			sfx("whistle" if urgent else "pickup",0.58 if cpu(i) else 0.86)
		elif not cpu(i):
			sfx("rim",0.42)
		else:
			sfx("step",0.12)

func _update_clerk(c: Clerk, i: int, dt: float) -> void:
	c.delay -= dt
	c.wobble -= dt
	c.queued -= dt
	c.hint -= dt
	c.hint_wait -= dt
	if not cpu(i):
		var aim := stick(i)
		if aim.length()>0.34:
			if absf(aim.x)>=absf(aim.y):
				c.aim = 0 if aim.x<0 else 1
			else:
				c.aim = 2 if aim.y<0 else 3
		if tap(i):
			c.queued = 0.21
		if held(i,"x") and c.hint_wait<=0:
			c.hint_wait = 2.1
			c.hint = 1.75
			sfx("click")
	if c.target != c.square:
		_fly(c,i,dt)
	elif c.delay<=0:
		if cpu(i):
			_bot_move(c)
		if c.queued>0:
			c.queued = 0
			c.target = links[c.square][c.aim]
			c.falling = c.aim
			if c.target != c.square:
				c.speed = 220.0
				c.pivot.position = Vector2.ZERO
				if not cpu(i):
					sfx("zip",0.5)
			else:
				c.wobble = 0.11
				if not cpu(i):
					sfx("buzz",0.42)
	# Feet always point along the selected gravity vector.
	var angle: float = DIRECTIONS[c.falling].angle()-PI/2
	c.pivot.rotation = angle if reduced else lerp_angle(c.pivot.rotation,angle,minf(1,dt*22))
	c.rig.pose("jump" if c.square != c.target else "idle",elapsed,1)
	if c.wobble > 0 and not reduced:
		c.pivot.scale = Vector2(1+c.wobble,1-c.wobble)
	else:
		c.pivot.scale = Vector2.ONE

func _arrange() -> void:
	var stack := {}
	for i in n:
		var c := crew[i]
		if c.square == c.target:
			if not stack.has(c.square):
				stack[c.square] = []
			stack[c.square].append(i)
		else:
			c.badge.position = Vector2(-30,-18)
	for cell in stack:
		var ids: Array = stack[cell]
		for k in ids.size():
			var c := crew[ids[k]]
			var spread := mini(ids.size(), 3)
			var shift := 0.0 if spread==1 else ((k%3)*2.0/(spread-1)-1)*35
			c.pivot.position = Vector2(shift,0)
			c.rig.modulate.a = 0.70 if cpu(ids[k]) and ids.size()>1 else 1.0
			c.badge.position = Vector2(-33 if ids.size()==1 else shift,-21+37*(k/3))

func step(dt: float) -> void:
	rush -= dt
	if rush<=0:
		_express()
	for i in n:
		_update_clerk(crew[i],i,dt)
	_arrange()
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"%d points. Complaints still pending."%scores.max())

func _arrow(at: Vector2, dir: Vector2, col: Color, r: float) -> void:
	var normal := dir.orthogonal()
	for scale_factor in [1.32,1.0]:
		var s: float = scale_factor * r
		var p := at+dir*(s*0.7)
		var a := p-dir*s*1.5+normal*s
		var b := p-dir*s*1.5-normal*s
		draw_colored_polygon(PackedVector2Array([p,a,b]),INK if scale_factor>1 else col)

func _draw() -> void:
	draw_texture(HALL,Vector2.ZERO)
	if crew.is_empty():
		return
	for x in 11:
		for y in 6:
			draw_circle(EDGE+CELL*Vector2(x,y),2.4,Color("d8e6e06f"))
	for cell in walls:
		draw_texture(DRAWER,_center(cell)-CELL*0.5)
	for cell in mail:
		var p := _center(cell)
		var pulse := 0.0 if reduced else 5*sin(elapsed*4+cell)
		draw_circle(p,51+pulse,Color("fff35329"))
		for j in 4:
			var offset := Vector2.from_angle(PI*0.25+PI*0.5*j)*(56+pulse)
			twinkle(p+offset,8,WARM)
		draw_texture(STAMP,p-Vector2(45,36-pulse*0.6))
		if cell==express:
			draw_arc(p,48,-PI/2,-PI/2+TAU*rush/7.0,28,WARM,5,true)
			tile(p.x+8,p.y-48,50,31,WARM,INK,3,10)
			word(p.x+33,p.y-33,"+2",20,INK)
	for i in n:
		var c := crew[i]
		if c.square != c.target:
			if not reduced:
				var path: Vector2 = DIRECTIONS[c.falling]*minf(125,c.age*510)
				for k in [-19,0,19]:
					var start: Vector2 = c.position+DIRECTIONS[c.falling].orthogonal()*k
					draw_line(start,start-path,tint(i),5,true)
			continue
		if not cpu(i):
			var heading: Vector2 = DIRECTIONS[c.aim]
			var from := c.position + c.pivot.position
			var to := _center(links[c.square][c.aim])
			if to != c.position and c.hint<=0:
				var length := from.distance_to(to)
				for j in range(52,int(length),24):
					draw_circle(from+heading*j,3,tint(i))
				draw_arc(to,43,0,TAU,32,tint(i),3,true)
			_arrow(from+heading*42,heading,tint(i),13 if c.hint<=0 else 8)
			if c.hint_wait>0:
				draw_line(from-Vector2(20,-47),from+Vector2(20-40*c.hint_wait/2.1,47),WARM,4,true)
			if c.hint > 0:
				var path := _route(c.square)
				var cell := c.square
				for k in mini(3,path.size()):
					var direction: Vector2 = DIRECTIONS[path[k]]
					var start := _center(cell)
					cell = links[cell][path[k]]
					var stop := _center(cell)
					var a := start+direction*(46 if k==0 else 0)
					var b := stop-direction*7
					draw_line(a,b,INK,8,true)
					draw_line(a,b,tint(i),4,true)
					_arrow(a.lerp(b,0.5),direction,WARM if k==0 else tint(i),13)
					draw_circle(stop,9,INK)
					draw_circle(stop,6,tint(i))
