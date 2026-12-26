extends "res://core/arena.gd"

const Jumper = preload("res://games/jumper.gd")
const PATH := "res://games/reactor/"
const SPACE := preload("res://games/reactor/space.svg")
const ARM := preload("res://games/reactor/arm.svg")
const ROBOT := preload("res://games/reactor/robot.svg")
const PLATE := preload("res://games/reactor/plate.svg")
const BATTERY := preload("res://games/reactor/battery.svg")
const BOLT := preload("res://games/reactor/bolt.svg")
const TEAL := Color("40fff0")
const SUN := Color("ffed64")
const WARNING := Color("ff706b")
const BASE := 624.0
const STATION := Vector2(323, 433)
const CONSOLE := Vector2(1055, 561)
const DECKS := [Vector2(323,487),Vector2(592,366),Vector2(828,481)]
const VENTS := [506.0,729.0]
const PADS := [Vector2(119,BASE),Vector2(828,481)]

static func info() -> Dictionary:
	return {
		"id":"reactor", "title":"Reactor Repair Rush", "mode":"Co-op", "min":2, "max":8,
		"duration":50, "tagline":"Warranty void if sentient.",
		"rules":["Stand on the marked pressure pad.", "A teammate jumps to grab the cell.", "Carry it right. Blocks repair damage."],
		"controls":["Move", "Jump", "Shield"], "roles":["Crew"],
		"assets":[PATH+"space.svg",PATH+"robot.svg",PATH+"arm.svg",PATH+"plate.svg",
			PATH+"battery.svg",PATH+"bolt.svg",PATH+"shield.svg"],
		"color":"56e9ff", "metric":"HELP"
	}

class Worker:
	extends Jumper
	var rig: Node2D
	var cell: Sprite2D
	var shield: Sprite2D
	var badge: Node2D
	var stun := 0.0
	var grace_hit := 0.0
	var charge := 1.0
	var defending := false
	var empty := false
	var delay := 0.0
	var stature := 0.82
	var knock := -1.0

var crew: Array[Worker] = []
var carrier := -1
var operator := -1
var deliveries := 0
var goal := 3
var damage := 0
var standby := 0.0
var bolts: Array[Vector2] = []
var next_shot := 2.4
var aim := 563.0
var shot := 0
var flash := 0.0
var ai_runner := -1
var ai_operator := -1
var human_count := 0
var handoff := 1.8
var pulse := 0.0

func begin() -> void:
	goal = 3 + int(n >= 5) + int(n == 8)
	Jumper.platform(self, Vector2(640,BASE), 1420, 0)
	for j in DECKS.size():
		Jumper.platform(self, DECKS[j], 240, j+1)
	for i in n:
		var w := Worker.new()
		crew.append(w)
		add_child(w)
		w.stature = 0.87 if n <= 4 else 0.72
		w.position = Vector2(233+i*110, BASE-1)
		w.rig = actor(i,w,Vector2.ZERO, w.stature,false)
		w.badge = tag(i,w,Vector2(0,-130*w.stature))
		w.cell = picture(PATH+"battery.svg",w,Vector2(37,-34),w.stature*0.88)
		w.shield = picture(PATH+"shield.svg",w,Vector2(58,-51),w.stature*1.17)
		w.delay = i*0.07+0.12
		w.cell.hide()
		w.shield.hide()
	_update_status()

func _update_status() -> void:
	var hint := "STAND ON LEFT PAD" if deliveries%2 == 0 else "JUMP TO RIGHT PAD"
	if carrier >= 0:
		hint = "P%d  TO RIGHT SOCKET    •    %s"%[carrier+1,"BLOCK TO REPAIR!" if damage else "TEAM SHIELD!"]
	elif standby > 0:
		hint = "NEXT PAD    •    " + ("LEFT" if deliveries%2==0 else "UPPER RIGHT")
	elif operator >= 0:
		hint = "P%d ON PAD    •    JUMP FOR THE CELL!"%(operator+1)
	status = "CELLS %d / %d    •    %s"%[deliveries,goal,hint]

func _operator_at_pad() -> int:
	var pad: Vector2 = PADS[deliveries % 2]
	var fallback := -1
	for i in n:
		var w := crew[i]
		if carrier == i or absf(w.position.x-pad.x) > 74 or absf(w.position.y-pad.y) > 8 or not w.is_on_floor() or w.stun > 0:
			continue
		if not cpu(i):
			return i
		fallback = i
	return fallback if human_count<2 or handoff<=0 else -1

func _roles() -> void:
	# A person can run cells or take the pad. Bots fill the vacant job.
	# In a mixed lobby they never complete a whole cycle on their own.
	ai_operator = -1
	ai_runner = -1
	var available := []
	human_count = 0
	for i in n:
		if not cpu(i):
			human_count += 1
		elif i != carrier:
			available.append(i)
	if available.is_empty() or carrier >= 0:
		return
	if operator >= 0 and not cpu(operator):
		var player_waiting := false
		for i in n:
			if not cpu(i) and i != operator and crew[i].position.distance_to(STATION) < 121:
				player_waiting = true
		if not player_waiting and (human_count<2 or handoff<=0):
			ai_runner = available[0]
	else:
		ai_operator = available.pop_front()
		if human_count == 0 and not available.is_empty():
			ai_runner = available[0]

func _pilot(i: int, w: Worker) -> Array:
	var x := w.position.x
	var target := 482.0+((i*3+deliveries)%7)*102.0
	var hop := false
	var block := false
	var response: float = [0.72,0.87,1.0][difficulty]
	if ai_operator == i:
		target = PADS[deliveries%2].x
		hop = deliveries%2 == 1 and w.floor_id()==0 and absf(x-target)<80
	elif ai_runner == i:
		target = STATION.x
		hop = absf(x-target) < 89 and w.position.y > BASE-5
	elif carrier == i:
		target = CONSOLE.x
		if w.floor_id() == 1 and x > 364:
			hop = true
		if w.floor_id() == 2 and x > 651:
			hop = true
	else:
		# Guards move with the cell and traverse platforms to catch incoming fire.
		if carrier >= 0:
			var lane := (i*3+deliveries)%7
			var post: float = [1169,934,779,865,621,534,421][lane]
			target = minf(post,crew[carrier].position.x + 65 + 78*lane)
		target += 24*sin(elapsed*1.9+i)
		if i%2==0 and w.position.y>=BASE-5 and absf(x-820)<98 and absf(target-820)<135:
			hop = true
	if w.position.y >= BASE-5:
		for j in VENTS.size():
			var distance := absf(x-VENTS[j])
			if distance < 118 and _vent(j)>1.3 and absf(target-x)>35:
				hop = true
	for b in bolts:
		if b.x-x > 0 and b.x-x < 135+20*difficulty and absf(b.y-w.position.y+57) < 78:
			if carrier == i:
				hop = true
			else:
				block = true
	if w.delay>0:
		return [0.0,false,false]
	var steer := signf(target - x)*response if absf(x-target)>13 else 0.0
	return [steer,hop,block]

func _vent(j: int) -> float:
	return fmod(elapsed+j*1.83, 3.67)

func _hurt(i: int, dir: float) -> void:
	var w := crew[i]
	if w.grace_hit>0:
		return
	w.stun = 0.32
	w.knock = dir
	w.grace_hit = 1.35
	w.velocity.y = -271
	w.velocity.x = 291*dir
	burst(w.position-Vector2(0,30),WARNING)
	sfx("squawk",0.48)
	if i == carrier:
		damage += 1
		if damage >= 2:
			carrier = -1
			standby = 0.65
			handoff = 3.25
			w.cell.hide()
			sfx("fail",0.73)
			popup(w.position-Vector2(0,85),"CELL LOST",WARNING)
		else:
			popup(w.position-Vector2(0,95),"1 HIT LEFT",SUN)

func _take_cell(i: int) -> void:
	carrier = i
	damage = 0
	crew[i].delay = 0.12
	scores[operator] += 1
	scores[i] += 1
	burst(STATION,TEAL,12)
	popup(STATION-Vector2(0,85),"TO SOCKET!",TEAL)
	sfx("charge",0.76)
	operator = -1

func _deliver() -> void:
	scores[carrier] += 3
	crew[carrier].cell.hide()
	carrier = -1
	damage = 0
	standby = 1.3
	handoff = 3.55
	flash = 0.6
	deliveries += 1
	sfx("score")
	burst(CONSOLE, TEAL, 17)
	popup(CONSOLE-Vector2(0,121),"ONLINE!",TEAL)
	if deliveries >= goal:
		finish(range(n), "All %d cells in! The robot has a day off." % goal)

func _move(i: int, dt: float) -> void:
	var w := crew[i]
	w.z_index = 4 if i==carrier else 2 if not cpu(i) else 0
	w.stun -= dt
	w.grace_hit -= dt
	w.delay -= dt
	var orders := _pilot(i,w) if cpu(i) else [stick(i).x,tap(i),held(i,"x")]
	w.defending = orders[2] and i != carrier and w.stun<=0 and not w.empty
	if w.defending:
		w.charge = maxf(0,w.charge-dt*0.9)
		if w.charge <= 0:
			w.empty = true
	else:
		w.charge = minf(1,w.charge+dt*0.62)
		if w.charge > 0.68:
			w.empty = false
	var speed: float = orders[0]*(271 if i==carrier else 335)
	if w.defending:
		speed *= 0.74
	if w.stun>0:
		speed = 218*w.knock
	if w.drive(dt,speed,orders[1] and w.stun<=0,not cpu(i) and w.stun<=0):
		sfx("jump", 0.25 if cpu(i) else 0.72)
	for j in VENTS.size():
		if _vent(j)>2.58 and w.position.y>548 and absf(w.position.x-VENTS[j]) < 39:
			_hurt(i,signf(w.position.x-VENTS[j]))
	if i == carrier and w.position.x > 995 and w.position.y > 518 and w.stun <= 0:
		_deliver()
	var state := "idle"
	if absf(speed)>20:
		state = "move"
	if not w.is_on_floor():
		state = "jump"
	if w.defending or i == carrier:
		state = "hold"
	if w.stun>0:
		state = "stumble"
	w.rig.pose(state,elapsed,1.0 if w.defending else w.facing)
	w.rig.modulate.a = 0.63 if cpu(i) and carrier>=0 and i!=carrier and w.position.distance_to(crew[carrier].position)<95 else 1.0
	w.rig.rotation = w.knock*w.stun*1.4 if w.stun>0 and not reduced else 0.0
	w.shield.visible = w.defending
	w.cell.visible = i == carrier
	w.cell.position.x = 41*w.facing
	w.cell.rotation = 0.28*w.facing
	w.cell.modulate = Color("ff9184") if damage else Color.WHITE
	w.badge.position.y = maxf(119-w.position.y,-132*w.stature)
	if w.position.y > 742:
		w.position = Vector2(243,560)
		w.reset_physics_interpolation()
		w.velocity = Vector2.ZERO

func _shoot(dt: float) -> void:
	var speed: float = [323,383,449][difficulty]
	next_shot -= dt
	if next_shot<=0:
		bolts.append(Vector2(1237,aim))
		shot += 1
		next_shot = [2.26,1.94,1.68][difficulty] - 0.07*deliveries
		sfx("buzz",0.45)
	elif next_shot>0.63:
		var target := crew[carrier] if carrier>=0 else crew[shot%n]
		aim = 569.0 if target.position.y>504 else 423.0
		if shot%4 == 2:
			aim = 316.0
		if shot%4 == 0:
			aim = 569.0
	for j in range(bolts.size()-1,-1,-1):
		var b := bolts[j] - Vector2(speed*dt,0)
		bolts[j] = b
		var expired := b.x < -35
		for i in n:
			var w := crew[i]
			var delta := b-w.position+Vector2(0,50)
			if w.defending and absf(delta.y)<71 and delta.x>=0 and delta.x<111:
				expired = true
				var repair := carrier>=0 and damage>0
				scores[i] += 2 if repair else 1
				if repair:
					damage = 0
					pulse = 0.46
					burst(crew[carrier].position-Vector2(0,39),TEAL)
				burst(b,TEAL)
				sfx("shield",0.5 if cpu(i) else 0.84)
				popup(b,"REPAIRED!" if repair else "BLOCK!",TEAL)
				break
		if not expired:
			for i in n:
				var w := crew[i]
				var delta := b-w.position+Vector2(0,49)
				if w.grace_hit<=0 and absf(delta.x)<34 and absf(delta.y)<63:
					_hurt(i,-1)
					expired = true
					break
		if expired:
			bolts.remove_at(j)

func step(dt: float) -> void:
	standby -= dt
	flash -= dt
	pulse -= dt
	# Give two people time to exchange jobs before an AI takes the pad or
	# cell. Single-player and all-CPU teams still get immediate assistance.
	handoff -= dt
	operator = _operator_at_pad() if carrier<0 else -1
	_roles()
	for i in n:
		_move(i, dt)
		if done:
			return
	operator = _operator_at_pad() if carrier<0 else -1
	if operator>=0 and standby <= 0:
		# People at the cell take priority over an assisting runner.
		for bot_phase in [false,true]:
			for i in n:
				if i == operator or cpu(i) != bot_phase or crew[i].stun>0:
					continue
				if cpu(i) and i != ai_runner:
					continue
				var d := crew[i].position - STATION
				if absf(d.x)<68 and d.y<79 and d.y > -22:
					_take_cell(i)
					break
			if carrier>=0:
				break
	Jumper.place_tags(crew)
	_shoot(dt)
	_update_status()
	if left<=0:
		finish([], "%d / %d cells. Enjoy the emergency stairs." % [deliveries,goal])

func _machine() -> void:
	var center := Vector2(1044,267)
	var beat := 0.0 if reduced else sin(elapsed*3.1)
	center.y += beat*6
	for j in 4:
		var side := 1.0 if j%2 == 0 else -1.0
		var up := -1.0 if j<2 else 1.0
		var wrist := center+Vector2(-111*side,46*up)
		var rot := side*(-up*0.39+0.12*beat)
		draw_set_transform(wrist,rot,Vector2(side,1)*0.89)
		draw_texture(ARM, Vector2(-188,-94))
	draw_set_transform(Vector2.ZERO)
	draw_texture(ROBOT,center-Vector2(158,120))
	# The eye follows the carrier and looks indignant after each delivery.
	var eye := center+Vector2(-10,-8)
	var tracking: Vector2 = crew[carrier if carrier>=0 else shot%n].position - center
	if flash>0:
		for d in [-1,1]:
			draw_line(eye+Vector2(-16,-11*d),eye+Vector2(16,12*d),INK,7,true)
	else:
		draw_circle(eye+Vector2(0,5),18,SUN)
		draw_circle(eye+tracking.normalized()*5,10,INK)
		draw_line(eye-Vector2(28,-3),eye+Vector2(28,-4),INK,5,true)
	if next_shot < 0.63:
		for dx in 29:
			var x := 98+dx*42
			draw_line(Vector2(x,aim),Vector2(x+19,aim),Color("ff856998"),3)
		label_at(Vector2(1199,aim-28),"BOLT!",21,SUN,6)
		for j in 3:
			draw_arc(Vector2(1241,aim),18+j*10,2.4,3.8,13,SUN,5,true)

func _furnace(j: int) -> void:
	var pos := Vector2(VENTS[j],BASE)
	var cycle := _vent(j)
	if cycle>2.58:
		draw_circle(pos-Vector2(0,49),58,Color("ff922759"))
		for k in 5:
			var x := pos.x-32+16*k
			var y := 63+sin(k*3.7+(0 if reduced else elapsed*12))*12
			var col := Color("ff864a") if k%2 else Color("ffb060")
			draw_colored_polygon(PackedVector2Array([Vector2(x-8,625),Vector2(x-10,623-y),Vector2(x+15,625-y),Vector2(x+5,625)]),col)
			draw_circle(Vector2(x,621-y),16,col)
			draw_line(Vector2(x,622),Vector2(x-3,589),SUN,5,true)
	elif cycle>1.8:
		label_at(pos-Vector2(0,25),"!",32,SUN,6)
	draw_colored_polygon(PackedVector2Array([pos+Vector2(-45,20),pos+Vector2(-35,0),pos+Vector2(35,0),pos+Vector2(45,20)]),WARNING if cycle>1.8 else Color("55598d"))
	for k in 5:
		draw_line(pos+Vector2(-27+13*k,6),pos+Vector2(-30+13*k,17),INK,7)

func _ports() -> void:
	var lit := operator >= 0
	var pad := TEAL if lit else SUN
	var pos: Vector2 = PADS[deliveries%2]
	if carrier<0:
		tile(pos.x-86,pos.y-4,171,20,pad,INK,4,8)
		label_at(pos+Vector2(0,32),"ON" if lit else "1   PAD",22,pad)
		if not lit:
			for d in [-1,1]:
				draw_line(pos+Vector2(0,-39),pos+Vector2(18*d,-57),SUN,7,true)
	if carrier<0 and standby<=0:
		var float_y := 5*sin(elapsed*3.5) if not reduced else 0.0
		draw_circle(STATION,52,Color("66ffff5e") if lit else Color("242444af"))
		draw_texture(BATTERY,STATION-Vector2(29,39+float_y),Color.WHITE if lit else Color("8081a0"))
		if not lit:
			draw_arc(STATION-Vector2(0,3),11,PI,TAU,12,INK,11,true)
			draw_arc(STATION-Vector2(0,3),11,PI,TAU,12,SUN,5,true)
			tile(STATION.x-17,STATION.y-5,34,27,SUN,INK,4,5)
	label_at(Vector2(STATION.x,516),"2   CELL",19,TEAL if lit else PAPER,6)
	tile(905,461,296,78,Color("24305a"),INK,5,14)
	for k in goal:
		var hue_color := TEAL if k<deliveries else Color("616889")
		var slot := Vector2(1053+(k-(goal-1)*0.5)*55,500)
		if k==deliveries and carrier>=0:
			hue_color = SUN
		draw_circle(slot,26,INK)
		draw_circle(slot,22,hue_color)
		draw_circle(slot,18,Color("102646"))
		draw_colored_polygon(PackedVector2Array([slot+Vector2(0,-14),slot+Vector2(10,-14),slot+Vector2(2,-2),slot+Vector2(12,-2),slot+Vector2(-6,15),slot+Vector2(-2,3),slot+Vector2(-11,3)]),hue_color)
	var active_col := SUN if carrier>=0 else TEAL
	tile(961,550,185,45,Color("1a2543"),active_col,3,9)
	label_at(CONSOLE+Vector2(0,10),"3   SOCKET",22,active_col)
	if carrier>=0:
		var mark := CONSOLE+Vector2(0,94)
		tile(mark.x-75,mark.y-20,150,40,INK,SUN,3,10)
		label_at(mark,"DROP HERE",20,SUN)
		for x in [939,1156]:
			var d := -1 if x<1044 else 1
			for y in [-12,12]:
				draw_line(Vector2(x,572),Vector2(x+13*d,572+y),SUN,6,true)

func _draw() -> void:
	draw_texture(SPACE,Vector2.ZERO)
	if crew.is_empty():
		return
	_machine()
	for p in DECKS:
		draw_texture(PLATE,p-Vector2(123,3))
	for j in VENTS.size():
		_furnace(j)
	_ports()
	for b in bolts:
		draw_circle(b,44,Color("ff9c373a"))
		draw_texture(BOLT,b-Vector2(33,28))
		for y in [-9,9]:
			draw_line(b+Vector2(31,y),b+Vector2(59,y),SUN,4,true)
	if carrier>=0:
		var w := crew[carrier]
		var point := w.position+Vector2(0,11)
		tile(point.x-27,point.y-8,54,16,INK,Color.TRANSPARENT,0,6)
		for k in 2:
			var healthy := k+damage<2
			var x := point.x-22+k*24
			if healthy:
				tile(x,point.y-4,20,8,TEAL,Color.TRANSPARENT,0,3)
			else:
				draw_line(Vector2(x,point.y-3),Vector2(x+20,point.y+3),WARNING,3)
		if pulse>0:
			draw_arc(w.position-Vector2(0,42),61,0,TAU,32,TEAL,5,true)
	for w in crew:
		if w.charge<1 and (carrier<0 or crew[carrier]!=w):
			var p := w.position+Vector2(-24,10)
			draw_rect(Rect2(p,Vector2(48,9)),INK)
			draw_rect(Rect2(p+Vector2(2,2),Vector2(44*w.charge,5)),WARNING if w.empty else TEAL)
