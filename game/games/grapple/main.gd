extends "res://core/arena.gd"

const Jumper = preload("res://games/jumper.gd")
const PATH := "res://games/grapple/"
const SKY := preload("res://games/grapple/taffy.svg")
const POP := preload("res://games/grapple/pop.svg")
const LOOP := preload("res://games/grapple/loop.svg")
const SWEET := preload("res://games/grapple/sweet.svg")
const HOOKS := [Vector2(180,190),Vector2(640,190),Vector2(1100,190)]
const GATES := [410.0,870.0]
const SNACKS := [
	Vector2(72,343),Vector2(196,499),Vector2(303,301),Vector2(426,567),
	Vector2(528,397),Vector2(640,532),Vector2(752,397),Vector2(854,567),
	Vector2(977,301),Vector2(1084,499),Vector2(1208,343)
]
const GOLD := Color("ffe166")
const MINT := Color("6dffee")
const DASH_TIME := 1.65
const FLOOR_Y := 603.0

static func info() -> Dictionary:
	return {
		"id":"grapple","title":"Candy Grapple","mode":"Free","min":2,"max":8,
		"duration":38,"tagline":"The dentist says hello.",
		"objective":"Most sweets wins. Release through hoops for +3.",
		"rules":["Hold to hook a pop. Steer to swing.","Let go and fly through a hoop for +3.","Dash to change course. Most sweets wins."],
		"controls":["Steer","Hold hook","Dash"],"roles":["Swinger"],
		"assets":[PATH+"taffy.svg",PATH+"pop.svg",PATH+"loop.svg",PATH+"sweet.svg"],
		"prop":PATH+"pop.svg","metric":"SWEETS","color":"ff9fdd"
	}

class Rider:
	extends Node2D
	var v := Vector2.ZERO
	var hook := -1
	var length := 0.0
	var held_time := 0.0
	var free_time := 0.0
	var release := 0.0
	var cooldown := 0.0
	var charge := false
	var facing := 1
	var goal := 1
	var lap := 0
	var react := 0.0
	var last := -1
	var rig: Node2D
	var badge: Node2D
	var tilt := 0.0
	var gates := [0.0,0.0]

var riders: Array[Rider] = []
var refill := []
var gate_y := [410.0,410.0]
var glow := [0.0,0.0]
var announcer := [-1,-1]
var announce_left := [0.0,0.0]
var glitter := 0
var phase := 0.0
var dice := RandomNumberGenerator.new()

func begin():
	dice.seed = randi()
	glitter = dice.randi_range(2,8)
	phase = dice.randf_range(0,TAU)
	for _p in SNACKS:
		refill.append(0.0)
	for i in n:
		var r := Rider.new()
		riders.append(r)
		add_child(r)
		r.position = Vector2(84+i*1112.0/(n-1),FLOOR_Y)
		r.goal = 1 if r.position.x<640 else -1
		r.facing = r.goal
		r.react = dice.randf_range(.08,.72)
		r.z_index = 1 if cpu(i) else 4
		r.rig = actor(i,r,Vector2.ZERO,.72 if n>4 else .85,false)
		r.badge = tag(i,r,Vector2(0,-63))
		r.badge.scale = Vector2.ONE*(.89 if n>4 else 1.0)
		_pose(r,0)
	status = "MOST SWEETS WINS    •    CANDY +1    /    GIANT +2    /    RELEASE THROUGH HOOPS +3"

func _pilot(i: int,r: Rider) -> Array:
	if elapsed<r.react:
		return [0.0,false,false]
	if (r.position.x-640)*r.goal>492:
		r.goal *= -1
		r.lap += 1
		if difficulty<2:
			r.react = elapsed+(.54 if difficulty==0 else .24)
	var pull := false
	var dash := false
	var effort: float = [.59,.78,.96][difficulty]-.055*(i%3)
	if r.hook>=0:
		var ahead: float = (r.position.x-HOOKS[r.hook].x)*r.goal
		var cutoff: float = [190,130,98][difficulty]+31*sin(i+r.lap*1.66)
		pull = ahead<cutoff and r.held_time<1.07
		dash = pull and r.held_time>.43 and r.v.x*r.goal<96 and difficulty>0
	else:
		# Some riders wait for a second chance to line up instead of
		# mirroring their neighbour's release cadence around the course.
		var gap: float = [.96,.61,.27][difficulty]+.24*(1+sin(i*2+r.lap*1.17))
		pull = r.free_time>gap and (r.position.y>474 or r.v.y>180)
		dash = not pull and r.position.y>521 and (i+r.lap)%3==0
	return [effort*r.goal,pull,dash]

func _grab(i: int,r: Rider,axis: float):
	# Steer toward a pop to choose it before the rider reaches its column.
	var aim := clampf(r.position.x+axis*146,0,1280)
	var best := INF
	for k in HOOKS.size():
		var gap := absf(aim-HOOKS[k].x)
		if gap<best:
			r.hook = k
			best = gap
	var arm: Vector2 = r.position-HOOKS[r.hook]
	r.length = arm.length()
	r.held_time = 0
	r.release = 0
	var side := Vector2(arm.y,-arm.x).normalized()
	# Keep the tangential speed. Starting from rest still gives a small kick.
	r.v = side*(r.v.dot(side)+r.facing*90)
	sfx("zip",.24 if cpu(i) else .75)
	burst(HOOKS[r.hook],tint(i),4)

func _let_go(i: int,r: Rider):
	r.hook = -1
	r.free_time = 0
	r.release = 1.16
	r.v.x += r.facing*77
	r.v.y = minf(-112,r.v.y-89)
	burst(r.position,tint(i),6)
	sfx("launch",.19 if cpu(i) else .64)

func _move(i: int,r: Rider,dt: float):
	var order := _pilot(i,r) if cpu(i) else [stick(i).x,held(i) or tap(i),tap(i,"x")]
	var axis: float = order[0]
	var hook: bool = order[1]
	if absf(axis)>.15:
		r.facing = int(signf(axis))
	r.cooldown = maxf(0,r.cooldown-dt)
	r.release = maxf(0,r.release-dt)
	if hook and not r.charge and r.hook<0:
		_grab(i,r,axis)
	r.charge = hook
	if r.hook>=0 and not hook and r.held_time>=.12:
		_let_go(i,r)
	if order[2] and r.cooldown<=0:
		r.cooldown = DASH_TIME
		r.v = Vector2(r.facing*638,minf(-245,r.v.y))
		burst(r.position,tint(i),9)
		sfx("dash",.24 if cpu(i) else .72)
	var p := r.position
	if r.hook>=0:
		r.held_time += dt
		var anchor: Vector2 = HOOKS[r.hook]
		var direction := (p-anchor).normalized()
		var tangent := Vector2(direction.y,-direction.x)
		# Integrate torque along the tangent. Reeling in trades radius for
		# speed. The cap avoids a huge impulse on very short grabs.
		var old_length := r.length
		r.length = move_toward(r.length,268.0,dt*407)
		var speed := r.v.dot(tangent)*clampf(old_length/r.length,.96,1.03)
		speed += tangent.dot(Vector2(axis*1410,1040))*dt
		speed = clampf(speed*(1.0-.17*dt),-760,760)
		var angle := atan2(direction.x,direction.y)+speed*dt/r.length
		if absf(angle)>1.39:
			angle = clampf(angle,-1.39,1.39)
			speed *= -.52
		p = anchor+Vector2(sin(angle),cos(angle))*r.length
		r.v = Vector2(cos(angle),-sin(angle))*speed
	else:
		r.free_time += dt
		if p.y>=FLOOR_Y-1:
			r.v.x = move_toward(r.v.x,320*axis,dt*1410)
		else:
			r.v.x = clampf(r.v.x+axis*dt*525,-730,730)
		r.v.y += 1100*dt
		p += r.v*dt
	if p.x<46 or p.x>1234:
		p.x = clampf(p.x,46,1234)
		r.v.x *= -.55
		if r.hook>=0:
			r.length = p.distance_to(HOOKS[r.hook])
	if p.y<209:
		p.y = 209
		r.v.y = absf(r.v.y)*.52
	if p.y>=FLOOR_Y:
		p.y = FLOOR_Y
		if r.v.y>462:
			r.v.y *= -.54
			burst(p+Vector2(0,18),MINT,5)
			sfx("bounce",.2 if cpu(i) else .55)
		else:
			r.v.y = 0
		r.release = 0
	_score(i,r,p,dt)
	r.position = p
	_pose(r,dt)

func _score(i: int,r: Rider,p: Vector2,dt: float):
	for k in GATES.size():
		r.gates[k] -= dt
		var crossed: bool = (r.position.x-GATES[k])*(p.x-GATES[k])<=0
		if crossed and r.release>0 and r.gates[k]<=0 and absf(p.y-gate_y[k])<92 and absf(r.v.x)>65:
			r.release = 0
			r.gates[k] = 1.5
			scores[i] += 3
			glow[k] = .26
			if not cpu(i):
				# Reuse the sign above the hoop even if eight riders score
				# together. The HUD records each individual award.
				announcer[k] = i
				announce_left[k] = .53
			burst(p,GOLD,14)
			sfx("combo",.38 if cpu(i) else .90)
	if r.last>=0 and p.distance_to(SNACKS[r.last])>87:
		r.last = -1
	if r.v.length()<45:
		return
	for j in SNACKS.size():
		if refill[j]>0 or r.last==j:
			continue
		var big := j==glitter
		if p.distance_to(SNACKS[j])<(57 if big else 45):
			var value := 2 if big else 1
			scores[i] += value
			r.last = j
			refill[j] = maxf(1.42,2.72-n*.15)
			if big:
				glitter = (glitter+5)%SNACKS.size()
			burst(SNACKS[j],GOLD,7)
			if not cpu(i):
				popup(SNACKS[j]-Vector2(0,42),"+%d"%value,tint(i))
			sfx("pickup",.24 if cpu(i) else .70)

func _pose(r: Rider,dt: float):
	var lean := clampf(r.v.x/1250.0,-.48,.48)
	if r.hook>=0:
		lean = clampf((HOOKS[r.hook].x-r.position.x)/375.0,-.65,.65)
	r.tilt = move_toward(r.tilt,0 if reduced else lean,dt*6.0)
	r.rig.rotation = r.tilt
	r.rig.position = Vector2(0,41 if n>4 else 48).rotated(r.tilt)
	var state := "hold" if r.hook>=0 else "jump" if r.position.y<FLOOR_Y-1 else "move" if absf(r.v.x)>20 else "idle"
	r.rig.pose(state,elapsed,r.facing)
	r.badge.position = Vector2(0,-57 if n>4 else -66)

func step(dt: float):
	for j in refill.size():
		refill[j] -= dt
	for k in GATES.size():
		glow[k] = maxf(0,glow[k]-dt)
		announce_left[k] -= dt
		gate_y[k] = 409+sin(phase+elapsed*1.33+k*PI)*36
	for i in n:
		_move(i,riders[i],dt)
	# Fade only overlapping computer cutouts, leaving their seat labels clear.
	for i in n:
		var r := riders[i]
		var alpha := 1.0
		if cpu(i):
			for j in n:
				if i==j or (cpu(j) and j>i):
					continue
				if r.position.distance_to(riders[j].position)<57:
					alpha = .52
					break
		r.rig.modulate.a = move_toward(r.rig.modulate.a,alpha,dt*6)
	Jumper.place_tags(riders)
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"%d sweets. Please floss."%scores.max())

func _draw():
	draw_texture(SKY,Vector2.ZERO)
	for j in 31:
		var p := Vector2((197*j+67)%1262+9,(j*89)%472+124)
		twinkle(p,5 if reduced else 5+3*sin(elapsed*3+j),Color("fff9dc"))
	for k in GATES.size():
		var p := Vector2(GATES[k],gate_y[k])
		if glow[k]>0 and not reduced:
			draw_circle(p,52+glow[k]*51,Color(1.0,1.0,.7,glow[k]*1.5))
		draw_texture(LOOP,p-Vector2(67,104))
		if announce_left[k]>0:
			label_at(p-Vector2(0,103),"P%d +3"%(announcer[k]+1),25,tint(announcer[k]),6)
		else:
			label_at(p-Vector2(0,103),"+3",26,GOLD,6)
	for j in SNACKS.size():
		if refill[j]>0:
			continue
		var p: Vector2 = SNACKS[j]
		var big := j==glitter
		var size := Vector2(86,57) if big else Vector2(63,42)
		if big:
			draw_circle(p,42,Color("fff78585"))
		draw_texture_rect(SWEET,Rect2(p-size*.5,size),false)
		if big:
			label_at(p,"2",21,PAPER)
	for p in HOOKS:
		draw_line(p-Vector2(0,104),p,INK,17)
		draw_line(p-Vector2(0,104),p,Color("fff2cc"),8)
		draw_texture_rect(POP,Rect2(p-Vector2(46,83),Vector2(92,102)),false)
	for i in n:
		var r := riders[i]
		var p := r.position
		var c := tint(i)
		var head := Vector2(0,-46)
		if r.badge.position.distance_to(head)>36:
			draw_line(p+r.badge.position,p+head,INK,5,true)
			draw_line(p+r.badge.position,p+head,c,2,true)
		if r.hook>=0:
			var start: Vector2 = HOOKS[r.hook]
			var knot := p+Vector2(r.facing*15,-4)
			draw_line(start,knot,INK,8,true)
			draw_line(start,knot,c,4,true)
			draw_circle(start,6,INK)
			draw_circle(start,4,c)
		elif r.release>0 and not reduced:
			for h in 4:
				twinkle(p-r.v*(.061+h*.026),9-h,c)
		if p.y>=FLOOR_Y-2:
			draw_circle(p+Vector2(0,42),18,Color("5f14574d"))
		if r.cooldown>0:
			draw_arc(p,45,PI*.30,PI*.30+PI*.40*(1-r.cooldown/DASH_TIME),12,INK,8,true)
			draw_arc(p,45,PI*.30,PI*.30+PI*.40*(1-r.cooldown/DASH_TIME),12,c,4,true)
