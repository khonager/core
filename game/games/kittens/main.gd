extends "res://core/arena.gd"

const PATH := "res://games/kittens/"
const ALLEY := preload("res://games/kittens/alley.svg")
const LOFT := preload("res://games/kittens/window.svg")
const BASKET := preload("res://games/kittens/basket.svg")
const GOAL := 7
const FALLS := 10
const LINE := 580.0
const GOLD := Color("ffdd62")
const MINT := Color("59ffe6")

static func info() -> Dictionary:
	return {
		"id":"kittens","title":"Kitten Catchers","mode":"Co-op","min":2,"max":8,
		"duration":42,"tagline":"Nine lives. Zero respect for gravity.",
		"objective":"Save 7 kittens per net. Steer, then spring together.",
		"rules":["Save 7 of 10 on every net.","Steer to the paw. Partner taps to spring.","Stretch for extra reach. Jobs rotate."],
		"controls":["Steer net","Spring","Stretch"],"roles":["Steer","Spring","Stretch"],
		"assets":[PATH+"alley.svg",PATH+"kit.svg",PATH+"window.svg",PATH+"tail.svg",PATH+"basket.svg"],
		"prop":PATH+"kit.svg","metric":"SAVES","color":"63f8de"
	}

class Net:
	var seats := []
	var driver := 0
	var spring := 0
	var helper := -1
	var home := 0.0
	var x := 0.0
	var vx := 0.0
	var tag := 0
	var round_id := -1
	var saved := 0
	var time := 0.0
	var duration := 0.0
	var aim := 0.0
	var start := 0.0
	var end := 0.0
	var offset := 0.0
	var ready := false
	var wide := 0.0
	var pulled := -1
	var caught := false
	var done := false
	var call := false
	var cue := false
	var reaction := 0.0
	var trigger := 0.0
	var cat := Node2D.new()
	var tail: Sprite2D

var nets: Array[Net] = []
var crew := []
var width := 0.0
var span := 0.0
var limit := 0.0
var dice := RandomNumberGenerator.new()

func begin():
	dice.seed = randi()
	var teams := n/2
	width = 1240.0/teams
	span = minf(120,width*.20)
	limit = width*.5-span-36
	for i in n:
		crew.append(actor(i,self,Vector2.ZERO,0.72 if n<6 else 0.61,false))
	for j in teams:
		var h := Net.new()
		nets.append(h)
		h.seats = range(j*2,n if j==teams-1 else j*2+2)
		h.home = 20+width*(j+0.5)
		h.x = h.home
		h.tag = j
		add_child(h.cat)
		h.cat.z_index = 10
		h.tail = picture(PATH+"tail.svg",h.cat,Vector2(30,24))
		h.tail.offset = Vector2(21,-17)
		picture(PATH+"kit.svg",h.cat,Vector2.ZERO)
		_next(h)
		h.time = -j*.19
		_pose(h)
	_status()

func _next(h: Net):
	h.round_id += 1
	var size := h.seats.size()
	h.driver = h.seats[h.round_id%size]
	h.spring = h.seats[(h.round_id+1)%size]
	h.helper = h.seats[(h.round_id+2)%size] if size==3 else -1
	h.time = 0
	h.duration = 2.88-h.round_id*.069+dice.randf_range(-.13,.14)
	h.ready = false
	h.wide = 0
	h.pulled = -1
	h.caught = false
	h.call = false
	h.cue = false
	var side := 1 if h.x<h.home else -1
	if h.round_id==0 and dice.randi()%2:
		side *= -1
	h.aim = h.home+side*(limit*dice.randf_range(.70,1.0)+span*dice.randf_range(.23,.62))
	h.start = h.home - side*minf(limit*.77,211.0)
	h.end = h.home - side*(width*0.5-74)
	h.offset = h.start
	h.reaction = [0.48,.31,.18][difficulty]+dice.randf_range(0,.18)
	h.trigger = [.23,.44,.57][difficulty]+dice.randf_range(-.26,.13)
	h.cat.modulate = [Color.WHITE,Color("ffadc9"),Color("b6eaff")][(h.round_id+h.tag)%3]
	h.cat.position = Vector2(h.start,191)
	h.cat.reset_physics_interpolation()

func _catch(h: Net):
	h.offset = h.aim
	h.caught = h.ready and absf(h.x-h.aim)<=span+_extra(h)
	var pos := Vector2(h.aim,LINE-42)
	if h.caught:
		h.saved += 1
		scores[h.driver] += 1
		scores[h.spring] += 1
		if h.helper>=0 and h.pulled==h.helper and h.wide>0:
			scores[h.helper] += 1
		burst(pos,MINT,10)
		sfx("bounce",.73)
	else:
		popup(pos,"SPRING!" if not h.ready else "MISSED!",Color("ff908e"))
		sfx("squawk",.54)

func _extra(h: Net) -> float:
	return 34.0*clampf(h.wide*9,0,1)

func _play(h: Net,dt: float):
	var remain := h.duration-h.time
	var drift := h.aim-h.x
	var lever := stick(h.driver).x
	if cpu(h.driver):
		lever = clampf((drift-h.vx*.09)/33,-1,1) if h.time>h.reaction else 0.0
	var speed := clampf(width*.82,215,510)
	h.vx = move_toward(h.vx,speed*lever,dt*speed*6.7)
	h.x = clampf(h.x+dt*h.vx,h.home-limit,h.home+limit)
	# 0.2 s of early input tolerance before the bright ring appears.
	if remain<1.1 and not h.ready:
		if (remain<=h.trigger if cpu(h.spring) else tap(h.spring)):
			h.ready = true
			sfx("charge",.21 if cpu(h.spring) else .57)
	if h.pulled<0:
		for i in h.seats:
			if h.helper>=0 and h.helper!=i:
				continue
			var boost := tap(i,"x")
			if cpu(i):
				boost = remain<.45 and (h.helper==i or absf(drift)>span*.74)
			if boost:
				h.pulled = i
				h.wide = .84
				sfx("zip",.3)
				break
	if h.time>=.23 and not h.call:
		h.call = true
		sfx("whoop",.69 if h.tag==0 else .32)
	if remain<.9 and not h.cue:
		h.cue = true
		if not cpu(h.spring):
			sfx("pop",.41)

func _pose(h: Net):
	var rem := h.duration-h.time
	var t := clampf((h.time-.24)/(h.duration-.24),0,1)
	var arc := clampf(-rem/1.0,0,1)
	var px := lerpf(h.start,h.aim,t)
	var py := lerpf(194,LINE-26,t*t)
	if rem<0:
		if h.caught:
			px = lerpf(h.offset,h.end,arc)
			py = lerpf(LINE-26,363,arc)-153*4*arc*(1-arc)
		else:
			py = LINE-26+39*minf(1,arc*3)
	h.cat.position = Vector2(px,py)
	h.cat.rotation = 0 if reduced else (.16*sin(h.time*6) if rem>=0 else .36*sin(arc*TAU))
	h.tail.rotation = .13 if reduced else sin(elapsed*10)*.31
	var size := (.66 if n<6 else .55)*(1-smoothstep(.80,1.0,arc))
	h.cat.scale = Vector2.ONE*maxf(.001,size)
	h.cat.visible = not h.done and h.time>=0
	for j in h.seats.size():
		var i: int = h.seats[j]
		var side := [-1,1,0][j] as int
		var extent := span+_extra(h)+10
		crew[i].position = Vector2(clampf(h.x+side*extent,h.home-width*.5+27,h.home+width*.5-27),620 if side else 635)
		var motion := "move" if absf(h.vx)>40 else "hold"
		if rem<0:
			motion = "win" if h.caught else "stumble" if rem>-.4 else "idle"
		crew[i].pose(motion,elapsed,-1 if side>0 else 1)

func step(dt: float):
	var complete := true
	for h in nets:
		if h.done:
			continue
		var was := h.time
		h.time += dt
		h.wide = maxf(0,h.wide-dt)
		if was<h.duration:
			_play(h,dt)
			if h.time>=h.duration:
				_catch(h)
		if h.time>=h.duration+1.09:
			if h.caught:
				burst(Vector2(h.end,360),GOLD,6)
				sfx("pickup",.36)
			if h.round_id+1<FALLS:
				_next(h)
			else:
				h.done = true
		_pose(h)
		complete = complete and h.done
	_status()
	if complete or left<=0:
		var total := 0
		var won := true
		for h in nets:
			total += h.saved
			won = won and h.saved>=GOAL
		finish(range(n) if won else [],"%d kittens safe. %s"%[total,"Certified cat wranglers!" if won else "Each net needs seven."])

func _status():
	var safe := 0
	for h in nets:
		safe += int(h.saved>=GOAL)
	status = "SAVE 7 PER NET    •    %d / %d NETS SAFE    •    JOBS ROTATE"%[safe,nets.size()]

func _draw():
	draw_texture(ALLEY,Vector2.ZERO)
	for h in nets:
		var left_edge := h.home-width*.5
		if h.tag>0:
			draw_line(Vector2(left_edge,109),Vector2(left_edge,717),Color("151831"),7)
			draw_dashed_line(Vector2(left_edge,109),Vector2(left_edge,717),Color("ffa987"),2,15)
		var rem := h.duration-h.time
		var light := rem<=.9 and rem>0 and not h.ready
		var col := MINT if h.ready else GOLD if light else PAPER
		draw_texture_rect(LOFT,Rect2(h.start-61,126,122,101),false)
		draw_texture_rect(BASKET,Rect2(h.end-57,357,114,74),false)
		var sx := left_edge+width-83 if h.start<h.home else left_edge+83
		tile(sx-64,123,128,61,INK,MINT if h.saved>=GOAL else GOLD,3,14,4)
		word(sx,143,"SAFE  %d / 7"%h.saved,23,MINT,116,true)
		word(sx,167,"CAT  %d / 10"%(h.round_id+1),17,PAPER)
		if rem>=0:
			var base := Vector2(h.aim,LINE-56)
			draw_dashed_line(h.cat.position,base,Color("fff8bb9c"),4,12)
			draw_circle(base,26,INK)
			draw_arc(base,23,-PI*.5,-PI*.5+TAU*clampf(rem/h.duration,0.01,1),30,col,5,true)
			draw_circle(base+Vector2(0,4),8,col)
			for k in 3:
				draw_circle(base+Vector2((k-1)*9,-5-4*(k%2)),3.4,col)
		var reach := span+_extra(h)
		var wobble := 0.0 if rem>0 or reduced else 10.0*sin(-rem*26)*exp(rem*6)
		var hang := 6.0 if h.ready else 20.0
		var cords := PackedVector2Array()
		var bed := PackedVector2Array()
		for j in 13:
			var u := j/6.0-1
			var cp := Vector2(h.x+reach*u,LINE+(1-u*u)*(hang+wobble))
			cords.append(cp)
			bed.append(cp+Vector2(0,12))
			draw_line(cp,cp+Vector2(0,12),INK,6)
			draw_line(cp,cp+Vector2(0,12),MINT,3)
		for strand in [cords,bed]:
			draw_polyline(strand,INK,10,true)
			draw_polyline(strand,col,5,true)
		for j in h.seats.size():
			var i: int = h.seats[j]
			var badge: Vector2 = crew[i].position+Vector2(0,18)
			tile(badge.x-22,badge.y-14,44,28,INK,tint(i),2,7)
			word(badge.x,badge.y,"P%d"%(i+1),18,tint(i))
		var slot := minf(210.0,(width-10)/h.seats.size())
		for j in h.seats.size():
			var i: int = h.seats[j]
			var bx := h.home+(j-(h.seats.size()-1)*.5)*slot
			var action := "STEER" if i==h.driver else "STRETCH" if i==h.helper else "SET!" if h.ready else "SPRING!" if light else "SPRING"
			var active := light and i==h.spring
			if rem<0:
				action = "SAVED!" if h.caught else "NAP TIME"
			tile(bx-slot*.5+2,666,slot-4,44,GOLD if active else INK,tint(i),3,12)
			word(bx,687,"P%d  %s"%[i+1,action],23,INK if active else tint(i),slot-14,true)
