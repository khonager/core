extends "res://core/arena.gd"

const Jumper = preload("res://games/jumper.gd")
const PATH := "res://games/glitter/"
const SKY := preload("res://games/glitter/sky.svg")
const CLOUD := preload("res://games/glitter/cloud.svg")
const GATE := preload("res://games/glitter/gate.svg")
const STAR := preload("res://games/glitter/star.svg")
const WARM := Color("ffed65")
# Initial center, surface Y, width and horizontal travel.
const LANES := [
	[125, 502, 244, 0], [388, 411, 212, 36], [644, 495, 208, 43],
	[914, 408, 209, 34], [1153, 464, 247, 0], [388, 608, 178, 39], [895, 598, 168, 29]
]

static func info() -> Dictionary:
	return {
		"id":"glitter", "title":"Glitter Unicorn Race", "mode":"Free", "min":2, "max":8,
		"duration":38, "tagline":"Race as many laps as you can. Most stars in 38 seconds wins!",
		"rules":["Jump for stars. Big 3, winged 2.", "The gate pays 4 stars every lap.", "Loop back. Most stars at zero wins."],
		"controls":["Steer", "Jump", "Dash"], "roles":["Rider"],
		"assets":[PATH+"sky.svg", PATH+"cloud.svg", PATH+"gate.svg", PATH+"star.svg",
			PATH+"unicorn.svg", PATH+"tail.svg", PATH+"leg.svg"],
		"color":"ff79d2", "metric":"STARS"
	}

class Rider:
	extends Jumper
	var horse := Node2D.new()
	var legs := []
	var tail: Sprite2D
	var rig: Node2D
	var badge: Node2D
	var boost := 0.0
	var cooldown := 0.0
	var rest := 0.0
	var laps := 0
	var last_gate := -10.0
	var target := 0
	var hold := 0.0
	var last := -1
	var pace := 1.0
	var saddle := 0.7
	var impact := 0.0
	var trot := 0.0
	var kick := 0.0
	var claimed := -1
	var fresh := 0.0
	var route := false
	var start_hold := 0.0
	var link := Line2D.new()
	var stripe := Line2D.new()


var riders: Array[Rider] = []
var shelves: Array[AnimatableBody2D] = []
const WING := 7
var refills := [0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const JACKPOTS := [5,3,1,6]
var next_bonus := 0
var big_star := 5
var spike_timer := 0.0
var _dice := RandomNumberGenerator.new()
var phase := 0.0

func begin() -> void:
	# Flip the opening route without changing the course geometry.
	_dice.seed = randi()
	next_bonus = 0 if _dice.randi()%2==0 else 2
	big_star = JACKPOTS[next_bonus]
	phase = _dice.randf_range(0, TAU)
	for j in LANES.size():
		var lane: Array = LANES[j]
		var x: float = lane[0]+lane[3]*sin(phase+j)
		shelves.append(Jumper.platform(self, Vector2(x, lane[1]), lane[2] - 14, j))
	for i in n:
		var r := Rider.new()
		add_child(r)
		riders.append(r)
		r.z_index = 1 if cpu(i) else 6
		r.saddle = 0.74 if n <= 4 else 0.60
		r.pace = [0.7, 0.85, 0.99][difficulty] + (i % 3 - 1) * 0.032
		r.add_child(r.horse)
		r.tail = picture(PATH+"tail.svg", r.horse, Vector2(-44,-43))
		r.tail.offset = Vector2(-33,0)
		for j in 4:
			var leg := picture(PATH+"leg.svg", r.horse, Vector2(-35 if j%2==0 else 35,-28))
			leg.offset = Vector2(-3,13)
			if j%2:
				leg.flip_h = true
			if j < 2:
				leg.modulate = Color("dac5e5")
			r.legs.append(leg)
		picture(PATH+"unicorn.svg", r.horse, Vector2(26,-58))
		r.rig = actor(i, r.horse, Vector2(-5,-38), 1.15, false)
		r.add_child(r.link)
		r.link.default_color = INK
		r.link.width = 5.2
		r.link.antialiased = true
		r.link.z_index = 370
		r.link.add_child(r.stripe)
		r.stripe.default_color = tint(i)
		r.stripe.width = 2.4
		r.stripe.antialiased = true
		r.badge = tag(i, r, Vector2(-5, -167 * r.saddle))
		if n>4:
			r.badge.scale *= 0.89
			if cpu(i):
				r.start_hold = float((i*3)%7)*0.12
		_restart(r)
		_pose(r, i)
	status = "MOST STARS AT 0:00 WINS     •     GATE +4     •     KEEP LAPPING"

func _restart(r: Rider) -> void:
	# Everyone launches from the same x. The countdown spreads the cutouts
	# into a grid, merging them into the course as they leave the cloud.
	r.position = Vector2(142,500)
	r.velocity = Vector2.ZERO
	r.last = -1
	r.claimed = -1
	r.fresh = 0.0
	r.hold = 0.0
	r.target = 0
	r.cooldown = 0
	r.boost = 0
	r.grace = 0
	r.queued = 0
	r.facing = 1
	r.visible = true
	r.reset_physics_interpolation()

func _pose(r: Rider, i: int) -> void:
	var pace := r.trot + i * 0.59
	var moving := absf(r.velocity.x) > 40
	var flying := not r.is_on_floor()
	var swing := sin(pace) * 0.52 if moving else 0.07
	if flying:
		swing = 0.62
	var flip := signf(r.horse.scale.x) != r.facing
	var bend := r.impact if not reduced else 0.0
	r.horse.scale = Vector2(r.saddle*r.facing*(1+bend*.48), r.saddle*(1-bend))
	r.horse.rotation = clampf(r.velocity.y * 0.00029, -0.16, 0.36)*r.facing if not reduced else 0.0
	var opening := clampf(1.0-elapsed*2.7,0,1)
	r.horse.position.x = (-78 + 156.0*(i%4)/mini(n-1,3))*opening
	r.horse.position.y = -120*(i/4)*opening
	if not reduced and moving:
		r.horse.position.y -= 4.0*absf(sin(pace))
	r.tail.rotation = -sin(elapsed * 8 + i)*0.154
	r.kick=lerpf(r.kick,swing,.58)
	for j in 4:
		r.legs[j].rotation = r.kick * (-1 if j == 1 or j == 2 else 1)
	r.rig.pose("ride", elapsed, 1)
	if flip:
		r.horse.reset_physics_interpolation()
	r.badge.position = Vector2(-5+r.horse.position.x, maxf(109.0-r.position.y, -165*r.saddle+r.horse.position.y))
	# Cooldown is shown as a tired tail, never through colour alone.
	r.tail.modulate = Color("b98da4") if r.cooldown > 0 else Color.WHITE
	if r.cooldown > 0:
		r.tail.rotation -= 0.45

func _pilot(i: int, r: Rider, dt: float) -> Array:
	if r.start_hold>elapsed:
		return [0.0,false,false]
	var lane := r.floor_id()
	var hop := false
	var dash := false
	var steer := 0.0
	if lane != -1 and lane != r.last:
		r.last = lane
		r.target = lane
		r.hold = [0.39, 0.26, 0.025][difficulty] + _dice.randf_range(0,0.22)
		# Commit to a lane on landing. A picked-up star should not cause
		# mid-jump steering reversals or make every bot choose one cloud.
		var low_odds := 0.7 if (lane==0 and big_star==5) or (lane==2 and big_star==6) else 0.3
		r.route = _dice.randf() < low_odds
	r.hold -= dt
	if lane != -1 and r.hold <= 0:
		match lane:
			0: r.target = 5 if r.route else 1
			1, 5: r.target = 2
			2: r.target = 6 if r.route else 3
			3, 6, 4: r.target = 4
	var dist: Vector2 = shelves[r.target].position - r.position
	if r.target == 4:
		dist.x += 30.0
	var reach := 302*r.pace*clampf(0.9 + dist.y * 0.0019,0.60,1.05)
	if lane >= 0 and lane != r.target:
		var launch_edge: float = shelves[lane].position.x + LANES[lane][2] * 0.40
		hop = dist.x <= reach + 26 or r.position.x >= launch_edge
		if r.target in [5,6]:
			hop = false
		if lane == 2 and r.position.x > shelves[2].position.x - 55 and spike_timer > 3.65:
			hop = true
	if lane < 0 and r.last >= 0 and dist.x > 124 and r.velocity.y > -400:
		dash = dist.x > 210 or difficulty == 2 or (difficulty == 1 and (r.laps+i)%2 == 0)
	if absf(dist.x)>20 or r.target == 4:
		steer = signf(dist.x)*r.pace
	if lane < 0 and r.last == -1:
		steer = 0.0
	return [steer,hop,dash]

func _star_at(j: int) -> Vector2:
	if j==WING:
		return Vector2(550+42*sin(elapsed*1.6+phase),228+20*sin(elapsed*2.7)) if not reduced else Vector2(550,228)
	return shelves[j].position + Vector2(0, -89 + (0.0 if reduced else 8.0*sin(elapsed*3+j)))

func _lap(r:Rider,i:int):
	# A successful return has its own visible transfer, not the fall animation.
	scores[i]+=4
	r.laps+=1
	r.last_gate=elapsed
	r.rest=.4
	r.visible=false
	var p=Vector2(1148,403)
	burst(p,WARM,12)
	burst(p,tint(i),7)
	sfx("lap",.31 if cpu(i) else .89)

func _gate_card(where:Vector2,words:String,c:Color):
	tile(where.x-109,where.y-20,218,40,INK,c,3,15,4)
	word(where.x,where.y,words,26,c,200,true)

func _loop_signs():
	var featured=-1
	for i in n:
		if elapsed-riders[i].last_gate>1.44:
			continue
		if featured==-1 or (cpu(featured) and not cpu(i)) or (cpu(featured)==cpu(i) and riders[i].last_gate>riders[featured].last_gate):
			featured=i
	var start=Vector2(146,583)
	var goal=Vector2(1142,614)
	if featured<0:
		_gate_card(start,"LAP START",PAPER)
		_gate_card(goal,"+4   /   LOOP BACK",WARM)
		return
	var age=elapsed-riders[featured].last_gate
	var hue_id=tint(featured)
	var lap=riders[featured].laps+1
	if reduced:
		_gate_card(goal,"P%d   +4 STARS!"%(featured+1),WARM)
		_gate_card(start,"P%d   LAP %d"%[1+featured,lap],hue_id)
		return
	# One rainbow trail below the lanes even if all riders finish together.
	# Individual lap numbers remain attached to the score cards.
	var f=clampf(age/.4,0,1)
	if age<.84:
		var origin=Vector2(1141,441)
		var dest=Vector2(142,454)
		var rainbow=[Color("ba65fc"),Color("6cefff"),WARM,Color("ff714b")]
		for k in 4:
			var path=PackedVector2Array()
			for j in 41:
				var u=j/40.0
				var point=origin.lerp(dest,u)
				point.y+=211*pow(maxf(0,sin(u*PI)),.47)+k*7
				path.append(point)
			draw_polyline(path,Color(rainbow[k],clampf(1.7-age*2,0,1)),8,true)
		var spark=origin.lerp(dest,f)
		spark.y+=211*pow(maxf(0,sin(f*PI)),.47)+10
		if f<1:
			draw_texture_rect(STAR,Rect2(spark-Vector2(27,27),Vector2(54,54)),false)
		if age>.24:
			var amount=clampf((age-.24)/.6,0,1)
			for k in 3:
				draw_arc(dest-Vector2(0,14),58+amount*43+k*8,0,TAU,48,Color(rainbow[k],1-amount),7,true)
	_gate_card(goal,"P%d   +4 STARS!"%(featured+1),WARM)
	_gate_card(start,"P%d   LAP %d"%[1+featured,lap],hue_id)

func _vanish(r: Rider, delay: float, words: String, col: Color) -> void:
	r.rest = delay
	r.visible = false
	var where := Vector2(r.position.x, minf(r.position.y, 680))
	burst(where-Vector2(0,49),col,13)
	popup(where-Vector2(0,68),words,col)

func step(dt: float) -> void:
	# Vary the quiet interval between traps so one lap's timing never
	# condemns the same rider to hit the spikes lap after lap. The warning
	# and the actual spike window stay identical on every round.
	spike_timer += dt
	if spike_timer>=5.2:
		spike_timer = -_dice.randf_range(0.1,1.9)
	refills[WING] -= dt
	for j in LANES.size():
		refills[j] -= dt
		shelves[j].position.x = LANES[j][0] + LANES[j][3] * sin(elapsed*1.52+phase+j)
	for i in n:
		var r := riders[i]
		r.rest -= dt
		if r.rest > 0:
			continue
		if not r.visible:
			_restart(r)
			if elapsed-r.last_gate<.5:
				burst(r.position-Vector2(0,48),WARM,12)
		var orders := _pilot(i,r,dt) if cpu(i) else [stick(i).x,tap(i),tap(i,"x")]
		var speed: float = orders[0] * 341
		r.cooldown -= dt
		r.boost -= dt
		r.fresh -= dt
		if orders[2] and r.cooldown <= 0:
			r.boost = 0.155
			r.cooldown = 1.15
			if absf(speed)>0:
				r.facing = signf(speed)
			r.velocity.x = 626 * r.facing
			sfx("dash", 0.5 if cpu(i) else 0.9)
			burst(r.position-Vector2(r.facing*45,33),tint(i),6)
		if r.boost > 0:
			speed = r.facing*626
		var previous_fall:=r.velocity.y
		r.impact=move_toward(r.impact,0,dt*.87)
		if r.drive(dt,speed,orders[1],not cpu(i)):
			r.impact=-.062
			sfx("jump", 0.24 if cpu(i) else 0.66)
		elif r.is_on_floor() and previous_fall>120:
			r.impact=minf(.11,previous_fall*.00016)
		r.trot+=absf(r.velocity.x)*.046*dt
		# Keep the entire mount visible even when holding back at the start.
		r.position.x = clampf(r.position.x, 113*r.saddle, 1280-113*r.saddle)
		_pose(r,i)
		if r.position.y > 795:
			_vanish(r,0.64,"WHOOPS",tint(i))
			sfx("squawk",0.55)
			continue
		if spike_timer >= 4.12 and absf(r.position.x - shelves[2].position.x)<49 and r.position.y > 465 and r.position.y < 505:
			_vanish(r,0.70,"POPPED!",tint(i))
			sfx("hit",0.65)
			continue
		if r.position.x >= 1145 and r.position.y < 469:
			_lap(r,i)
			continue
		if r.claimed>=0:
			var offset := r.position - _star_at(r.claimed) - Vector2(0,52)
			if absf(offset.x)>85 or absf(offset.y)>113:
				r.claimed = -1
		for j in [1,2,3,5,6,WING]:
			if refills[j]>0 or r.claimed == j:
				continue
			var p := _star_at(j)
			var big: bool = j == big_star
			var offset := r.position - Vector2(0,52) - p
			if absf(offset.x)<(67 if big else 55) and absf(offset.y)<(87 if big else 73):
				var points := 3 if big else 2 if j==WING else 1
				r.claimed = j
				scores[i] += points
				refills[j] = 6.0 if j==WING else maxf(1.05, 2.45-n*0.17)
				if big:
					next_bonus = (next_bonus+1)%JACKPOTS.size()
					big_star = JACKPOTS[next_bonus]
				burst(p,WARM)
				var charged := r.boost>0
				if charged:
					r.cooldown = 0.0
					r.fresh = 0.30
				popup(p,"+%d  DASH!"%points if charged else "+%d"%points,tint(i))
				sfx("combo" if charged else "pickup",0.43 if cpu(i) else 0.87)
	# Keep human riders visible when a pack collapses onto the same cloud.
	for i in n:
		var r := riders[i]
		var alpha := 1.0
		if cpu(i) and r.visible:
			for k in n:
				if k==i or (cpu(k) and k>i) or not riders[k].visible:
					continue
				var gap := r.position-riders[k].position
				if absf(gap.x)<56 and absf(gap.y)<75:
					alpha = 0.48 if not cpu(k) else 0.72
					break
		r.horse.modulate.a = move_toward(r.horse.modulate.a,alpha,dt*6)
	Jumper.place_tags(riders)
	for r in riders:
		var anchor := Vector2(-5,-165*r.saddle)+r.horse.position
		r.link.visible = r.badge.position.distance_to(anchor)>30
		if r.link.visible:
			r.link.points = PackedVector2Array([r.badge.position,anchor+Vector2(0,11)])
			r.stripe.points = r.link.points
	if left <= 0:
		finish(leaders() if scores.max()>0 else [],"%d stars at the buzzer. Top score wins!" % scores.max())

func _draw() -> void:
	draw_texture(SKY,Vector2.ZERO)
	if shelves.is_empty():
		return
	for j in 64:
		var x := fmod(j*41+j*j*29,1270)
		var y := 100+fmod(j*83+(0.0 if reduced else elapsed*22),610)
		var col: Color = [Color("fff171"), Color("7ffcf7"), Color.WHITE, Color("f582f2")][j%4]
		twinkle(Vector2(x,y), 4+j%9,col)
	for j in LANES.size():
		var p := shelves[j].position
		var width: float = LANES[j][2]
		if j == 4:
			draw_circle(p-Vector2(0,83),118,Color("fff1936b"))
			draw_texture(GATE,p-Vector2(124,146))
			label_at(p-Vector2(0,34),"LAP +4",28,WARM,8)
		else:
			draw_texture_rect(CLOUD,Rect2(p-Vector2(width/2,4),Vector2(width,59)),false)
		if j == 2 and spike_timer > 3.32:
			var height := 35 if spike_timer >= 4.12 else 9
			for dx in [-34,0,34]:
				var spike := PackedVector2Array([p+Vector2(dx-17,0),p+Vector2(dx,-height),p+Vector2(dx+17,0)])
				draw_colored_polygon(spike, Color("fa3085"))
				spike.append(spike[0])
				draw_polyline(spike, Color("391235"), 3)
			if height == 9:
				label_at(p-Vector2(0,30),"!!!",26,Color("ff7eae"))
		if j in [0,4] or refills[j] > 0:
			continue
		var sp := _star_at(j)
		var rad := 33 if j == big_star else 22
		draw_circle(sp,rad*1.55,Color("fff5c85f"))
		draw_circle(sp,rad*1.22,Color("fffaca90"))
		draw_texture_rect(STAR,Rect2(sp-Vector2.ONE*rad,Vector2.ONE*rad*2),false)
		if j == big_star:
			label_at(sp,"3",19,PAPER,5)
	if refills[WING]<=0:
		var pos := _star_at(WING)
		var flap := 0.0 if reduced else 6*sin(elapsed*9)
		for side in [-1,1]:
			for h in 3:
				var a := pos+Vector2(side*17,4+h*4)
				var b := pos+Vector2(side*(48-h*6),-10+h*11+flap)
				draw_line(a,b,INK,12,true)
				draw_line(a,b,Color.WHITE,7,true)
		draw_circle(pos,34,Color("fffaca90"))
		draw_texture_rect(STAR,Rect2(pos-Vector2(29,29),Vector2(58,58)),false)
		label_at(pos,"2",18,PAPER,5)
	_loop_signs()
	for r in riders:
		if not r.visible:
			continue
		if r.fresh>0:
			draw_arc(r.position-Vector2(0,46),61,0,TAU,32,WARM,5,true)
		if r.boost > 0 and not reduced:
			for k in 5:
				var pos := r.position - Vector2(54*r.facing,25+k*6)
				var col: Color = [Color("ae66ff"),Color("46effe"),Color("ffea42"),Color("ff934d"),Color("ff4b9b")][k]
				draw_line(pos,pos-Vector2(r.facing*(70+13*sin(k)),0),col,7,true)
