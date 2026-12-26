extends "res://core/arena.gd"

const PATH := "res://games/planet/"
const ORBIT := preload("res://games/planet/orbit.svg")
const SATURN := preload("res://games/planet/saturn.svg")
const VAN := preload("res://games/planet/van.svg")
const ROCK := preload("res://games/planet/rock.svg")
const PORCH := preload("res://games/planet/porch.svg")
const PARCEL := preload("res://games/planet/parcel.svg")
const SKY := Color("78f5ff")
const GOLD := Color("ffda63")
const RED := Color("ff7273")
const COUNT := 12
const TARGET := 8
const SHIP_X := 222.0
const GATE_X := 982.0
const TOLERANCE := 46.0
const LIMIT := 4.1
const FLY := 0.45

static func info() -> Dictionary:
	return {
		"id":"planet","title":"Planet Delivery Service","mode":"Co-op","min":2,"max":8,
		"duration":56,"tagline":"Same-day shipping. Different century.",
		"rules":["Land 8 parcels. Jobs rotate each stop.", "Pilot lines up. Shield blocks the rock.", "Launch on target. Helpers widen it."],
		"controls":["Fly up/down","Shield / help","Launch"],"roles":["Pilot","Shield","Launch","Assist"],
		"assets":[PATH+"orbit.svg",PATH+"van.svg",PATH+"saturn.svg",PATH+"porch.svg",PATH+"parcel.svg",PATH+"rock.svg"],
		"prop":PATH+"van.svg","color":"70e3ff","metric":"TIPS"
	}

enum Stage { INBOUND, READY, FLIGHT, LANDED, LOST }
var stage := Stage.INBOUND
var clock := 0.0
var after := 0.0
var stop := -1
var delivered := 0
var pilot := 0
var guard := 0
var sender := 0
var ship := 321.0
var speed := 0.0
var pitch := 0.0
var gate := 0.0
var center := 0.0
var previous := 0.0
var drift := 0.0
var arc := 0.0
var deadline := 0.0
var shielded := false
var shield_buffer := 0.0
var post_buffer := 0.0
var shield_glow := 0.0
var start_y := 0.0
var error := 0.0
var impact := 0.0
var crew := []
var helpers := []
var tolerance := TOLERANCE
var auto_delay := 0.0
var auto_fire := 0.0
var auto_shield := 0.0
var _dice := RandomNumberGenerator.new()

func begin():
	_dice.seed = randi()
	for i in n:
		crew.append(actor(i,self,Vector2.ZERO,0.65,false))
		helpers.append(false)
	_next()
	_pose()
	_status()

func _next():
	stage = Stage.INBOUND
	clock = 0.0
	after = 0.0
	stop += 1
	# Keep all three stations staffed. In a pair the mate has both buttons.
	pilot = stop%n
	guard = (pilot+maxi(1,n/3))%n
	sender = (pilot+maxi(1,2*n/3))%n
	previous = gate
	# Start outside the current aim even at full assist and maximum drift.
	# Pick a lane the pilot can still reach before the incoming rock hits.
	var lanes: Array[float] = []
	for row in 5:
		var y := 218.0+row*55.0
		if absf(ship-y)>=102.0:
			lanes.append(y)
	center = lanes[_dice.randi_range(0,lanes.size()-1)]
	drift = _dice.randf_range(-PI,PI)
	arc = _dice.randf_range(38,88)*(-1 if stop%2 else 1)
	deadline = _dice.randf_range(1.86,2.38)
	# Bot reaction times are fixed when the address arrives. The same
	# arrival and alignment rules apply to bot and local crew members.
	auto_delay = [0.58,0.34,0.18][difficulty]+_dice.randf_range(0,0.24)
	auto_shield = [0.37,0.55,0.66][difficulty]+_dice.randf_range(-0.49,0.3)
	auto_fire = [0.58,0.36,0.18][difficulty]+_dice.randf_range(-0.1,0.34)
	shielded = false
	shield_buffer = 0.0
	post_buffer = 0.0
	helpers.fill(false)
	tolerance = TOLERANCE
	speed = 0.0
	_update_gate()

func _update_gate():
	var y := center+sin(2.0*clock+drift)*(16.0+stop*0.9)
	gate = lerpf(previous,y,smoothstep(0,0.40,clock)) if stop>0 and not reduced else y

func _steer(dt: float):
	var throttle := stick(pilot).y
	if cpu(pilot):
		throttle = clampf((gate-ship-speed*0.09)/50.0,-1.0,1.0) if clock>auto_delay else 0.0
	speed = move_toward(speed,throttle*320,dt*(2620 if absf(throttle)<0.12 else 2110))
	ship = clampf(ship+speed*dt,202,449)
	if ship in [202.0,449.0]:
		speed = 0
	pitch = move_toward(pitch,0 if reduced else speed*0.00042,dt*1.65)
	if absf(speed)>90 and not reduced and int(clock*24)!=int((clock-dt)*24):
		burst(Vector2(96,ship),GOLD,1)

func _assist():
	var assisting := 0
	for i in n:
		if i in [pilot,guard,sender]:
			continue
		helpers[i] = clock>0.95 if cpu(i) else held(i)
		if helpers[i]:
			assisting += 1
	# Every extra crew member can open the same visible aperture a little.
	tolerance = TOLERANCE+minf(24,7*assisting)

func _lose(reason: String):
	stage = Stage.LOST
	after = 0.0
	impact = 0.60
	burst(Vector2(SHIP_X+90,ship),RED,15)
	sfx("hit",0.67)
	sfx("squawk",0.55)
	popup(Vector2(610,332),reason,RED)

func _defend():
	var until := deadline-clock
	if not shielded and until<=1.12 and (until<=auto_shield if cpu(guard) else shield_buffer>0 or held(guard)):
		shielded = true
		shield_glow = 1.0
		sfx("shield",0.68)
	if until>0:
		return
	if not shielded:
		_lose("FLATTENED!")
		return
	scores[guard] += 1
	stage = Stage.READY
	sfx("airlock",0.72)
	burst(Vector2(SHIP_X+147,ship),SKY,17)
	popup(Vector2(SHIP_X+190,ship-37),"BLOCK!",SKY)
	shield_glow = 0.30

func _launch():
	var aligned := absf(ship-gate)<=tolerance
	var launch := clock>=deadline+auto_fire if cpu(sender) else post_buffer>0 or held(sender,"x")
	if aligned and launch:
		stage = Stage.FLIGHT
		after = 0.0
		start_y = ship
		error = absf(gate-ship)
		burst(Vector2(SHIP_X+117,ship),GOLD,10)
		sfx("rocket",0.85)
	elif clock>=LIMIT:
		_lose("RETURN TO SENDER")

func _land():
	stage = Stage.LANDED
	after = 0.0
	delivered += 1
	var bullseye := error<17
	scores[pilot] += 3 if bullseye else 2
	scores[sender] += 2
	if error>TOLERANCE:
		for i in n:
			if helpers[i]:
				scores[i] += 1
	burst(Vector2(GATE_X,gate),GOLD,20)
	popup(Vector2(GATE_X-60,gate-41),"SPECIAL DELIVERY!" if bullseye else "SIGNED!",GOLD)
	sfx("combo" if bullseye else "whoop",0.77)

func step(dt: float):
	clock += dt
	after += dt
	shield_glow = maxf(0,shield_glow-dt)
	impact = maxf(0,impact-dt)
	if stage in [Stage.INBOUND,Stage.READY]:
		_update_gate()
		_steer(dt)
		_assist()
		# Early taps survive the station change from shield to launcher.
		# Holding X lets the pilot time release by lining up the nose.
		shield_buffer = 0.35 if tap(guard) else shield_buffer-dt
		post_buffer = 0.48 if tap(sender,"x") else post_buffer-dt
		if stage==Stage.INBOUND:
			_defend()
		if stage==Stage.READY:
			_launch()
	elif stage==Stage.FLIGHT:
		if after>=FLY:
			_land()
	elif after>=(0.62 if stage==Stage.LANDED else 0.88):
		if stop+1>=COUNT:
			_complete()
			return
		_next()
	if left<=0:
		_complete()
		return
	_pose()
	_status()

func _complete():
	finish(range(n) if delivered>=TARGET else [],"%d of %d delivered. %s"%[delivered,COUNT,"Five stars!" if delivered>=TARGET else "No forwarding address."])

func _desk(i: int) -> float:
	var gap := minf(224.0,1232.0/n)
	return 640.0+(i-(n-1)*0.5)*gap

func _pose():
	for i in n:
		var r = crew[i]
		var pose := "hold" if i in [guard,sender] or helpers[i] else "idle"
		r.position = Vector2(_desk(i)+11,653)
		r.scale = Vector2.ONE*0.67
		r.rotation = 0.0
		if stage==Stage.LOST:
			pose = "stumble"
		elif stage==Stage.LANDED:
			pose = "win"
		if i==pilot:
			r.position = _van_pos()+Vector2(50,5).rotated(pitch)
			r.rotation = pitch
			r.scale = Vector2.ONE*0.44
			pose = "hold"
		r.pose(pose,elapsed,1)

func _status():
	var cue := "P%d  •  LINE UP WITH THE RING"%(pilot+1)
	match stage:
		Stage.INBOUND:
			if deadline-clock<=1.12:
				cue = "P%d  •  SHIELD NOW!"%(guard+1) if not shielded else "SHIELD UP!"
		Stage.READY:
			cue = "P%d  •  LAUNCH NOW!"%(sender+1) if absf(gate-ship)<=tolerance else "P%d  •  FLY %s"%[pilot+1,"UP" if gate<ship else "DOWN"]
		Stage.FLIGHT: cue = "OUT FOR DELIVERY"
		Stage.LANDED: cue = "NEXT CREW!"
		Stage.LOST: cue = "POSTAGE DUE"
	status = "%d / %d DELIVERED    •    %s    •    STOP %d / %d"%[delivered,TARGET,cue,stop+1,COUNT]

func _van_pos() -> Vector2:
	var bump := 0.0 if reduced else impact*12*sin(clock*34)
	return Vector2(SHIP_X,ship+bump)

func _space():
	draw_texture(ORBIT,Vector2.ZERO)
	var shift := 0.0 if reduced else elapsed*5.1
	draw_texture_rect(SATURN,Rect2(486-shift,103,453,264),false,Color("d2c1dc"))
	for i in 85:
		var x := fposmod(i*149+i*i*41-shift*(2+i%8),1280)
		var y := 95+fmod(i*i*113+247*i,443)
		var c: Color = [Color("9adffb"),Color("f8c9cd"),PAPER][i%3]
		if i%6:
			draw_circle(Vector2(x,y),1.2+i%3*0.36,c)
		else:
			twinkle(Vector2(x,y),4+i%6,c)

func _dock():
	var gap := gate-ship
	var aligned := absf(gap)<=tolerance
	var col := LIME if aligned else SKY
	if stage in [Stage.INBOUND,Stage.READY]:
		draw_dashed_line(Vector2(SHIP_X+110,ship),Vector2(GATE_X-46,ship),Color(col,0.8),4,14,true,true)
		if not aligned:
			var dir := signf(gap)
			var pos := Vector2(SHIP_X+149,ship)
			draw_line(pos+Vector2(0,dir*22),pos+Vector2(0,dir*51),INK,13,true)
			draw_line(pos+Vector2(0,dir*22),pos+Vector2(0,dir*51),GOLD,7,true)
			poly([pos.x-15,pos.y+48*dir,pos.x+15,pos.y+48*dir,pos.x,pos.y+68*dir],INK)
			poly([pos.x-9,pos.y+50*dir,pos.x+9,pos.y+50*dir,pos.x,pos.y+62*dir],GOLD)
	var at := Vector2(GATE_X,gate)
	draw_rect(Rect2(GATE_X-154,gate-tolerance,217,tolerance*2),Color(col,0.16))
	draw_texture_rect(PORCH,Rect2(1045,gate-104,196,203),false)
	for s in [-1,1]:
		var y: float = gate+s*tolerance
		draw_line(Vector2(GATE_X-164,y),Vector2(GATE_X+54,y),INK,6,true)
		draw_line(Vector2(GATE_X-164,y),Vector2(GATE_X+54,y),col,3,true)
	# The ellipse's inside height matches the actual delivery tolerance.
	var ring := PackedVector2Array()
	for j in 49:
		ring.append(at+Vector2.from_angle(j*TAU/48.0)*Vector2(31,tolerance+6))
	draw_polyline(ring,INK,18,true)
	draw_polyline(ring,col,10,true)
	for j in 4:
		var angle := j*PI/2+(0.0 if reduced else clock*1.7)
		var lamp := at+Vector2.from_angle(angle)*Vector2(31,tolerance+6)
		draw_circle(lamp,6,INK)
		draw_circle(lamp,4,PAPER)
	if stage==Stage.LANDED:
		draw_texture_rect(PARCEL,Rect2(1054,gate-17,75,67),false)

func _hazard():
	var f := clampf(clock/deadline,0,1)
	var y := clampf(ship+arc*sin(f*PI),164,475)
	var x := lerpf(1042,SHIP_X+150,f)
	var pos := Vector2(x,y)
	var warning := deadline-clock<=1.12
	var col := SKY if shielded else RED
	if not reduced:
		for h in 4:
			var tail := pos+Vector2(23+h*25,-h*5+4*sin(clock*18+h))
			draw_circle(tail,38-h*7,Color(1.0,0.47+h*0.08,0.21,0.66-h*0.12))
	draw_set_transform(pos,0 if reduced else sin(7*clock)*0.20,Vector2.ONE*0.82)
	draw_texture(ROCK,Vector2(-60,-60))
	draw_set_transform(Vector2.ZERO)
	if warning:
		draw_arc(pos,53,-PI/2,-PI/2+TAU*(deadline-clock)/1.12,45,col,5,true)
	if not shielded:
		var tag_y := clampf(y-76,131,482)
		if y<204:
			tag_y = y+74
		tile(x-76,tag_y-18,152,36,INK,col,3,14,2)
		word(x-46,tag_y,"P%d"%(guard+1),22,tint(guard))
		word(x+23,tag_y,"SHIELD!" if warning else "READY",23,RED if warning else PAPER,88,true)

func _van():
	var pos := _van_pos()
	draw_set_transform(pos,pitch,Vector2.ONE*0.83)
	var flame := 0.0 if reduced else 12.0*sin(elapsed*23)
	poly([-139,-41,-188,-24,-174,-17,-230+flame,0,-184,17,-198,23,-139,41],Color("ff663e"))
	poly([-139,-26,-185,-12,-166,-9,-206+flame,0,-181,10,-139,23],Color("ffe356"))
	poly([-139,-17,-173,0,-139,16],PAPER)
	draw_texture(VAN,Vector2(-154,-94))
	draw_set_transform(Vector2.ZERO)
	if (stage==Stage.INBOUND and shielded) or shield_glow>0:
		draw_set_transform(pos,0,Vector2(1,0.72))
		pos = Vector2.ZERO
		draw_circle(pos,141,Color("77ebff2e"))
		draw_arc(pos,141,0,TAU,60,SKY,4,true)
		draw_arc(pos,142,-0.83,0.83,22,PAPER,10,true)
		for j in 6:
			var a := j*TAU/6+(0.0 if reduced else elapsed*0.9)
			twinkle(pos+Vector2.from_angle(a)*141,7,SKY)
		draw_set_transform(Vector2.ZERO)
		pos = _van_pos()
	tile(pos.x-84,pos.y-93,94,32,INK,tint(pilot),2,11)
	word(pos.x-37,pos.y-77,"P%d  PILOT"%(pilot+1),19,tint(pilot),82,true)

func _package():
	var f := clampf(after/FLY,0,1)
	var pos := Vector2(lerpf(SHIP_X+114,GATE_X+108,f),lerpf(start_y,gate,f)-33*sin(f*PI))
	draw_line(pos+Vector2(-119,-4),pos,GOLD,9,true)
	draw_line(pos+Vector2(-78,10),pos+Vector2(0,10),PAPER,5,true)
	draw_set_transform(pos,0 if reduced else f*TAU,Vector2.ONE*0.67)
	draw_texture(PARCEL,Vector2(-50,-45))
	draw_set_transform(Vector2.ZERO)

func _bridge():
	# Separate station badges remain in seat order as duty rotates.
	poly([0,543,112,543,151,563,1129,563,1168,543,1280,543,1280,720,0,720],INK)
	var w := minf(224.0,1232.0/n)-9
	for i in n:
		var x := _desk(i)
		var c := tint(i)
		var title := "HOLD TO HELP"
		var hot: bool = false
		if i==pilot:
			title = "PILOT"
			hot = stage in [Stage.INBOUND,Stage.READY]
		elif i==guard and (sender!=i or stage==Stage.INBOUND):
			title = "SHIELD UP" if shielded else "ARMED" if shield_buffer>0 or held(i) else "SHIELD"
			hot = stage==Stage.INBOUND and (clock>=deadline-1.12 or shield_buffer>0 or held(i))
		elif i==sender:
			title = "LAUNCH"
			if stage in [Stage.INBOUND,Stage.READY] and (post_buffer>0 or held(i,"x")):
				title = "QUEUED"
			elif stage==Stage.READY:
				title = "LAUNCH!"
			hot = stage==Stage.READY
		elif helpers[i]:
			title = "ASSISTING"
			draw_line(Vector2(x-38,552),Vector2(x+38,552),c,5,true)
		var accent := c if hot else Color("908ce0")
		tile(x-w/2,562,w,145,Color("17234f"),accent,3,22)
		tile(x-w/2+10,574,w-20,83,Color("303568"))
		tile(x-w/2+6,558,47,31,INK,c,2,10)
		word(x-w/2+29,574,"P%d"%(i+1),20,c)
		tile(x-w/2+5,662,w-10,38,c if hot else INK)
		word(x,680,title,23,INK if hot else PAPER,w-17,true)
		if i==pilot:
			draw_texture_rect(VAN,Rect2(x-47,588,94,57),false)
		if hot:
			draw_circle(Vector2(x+w/2-17,580),6,LIME)
	if n<5:
		for side in [-1,1]:
			var x: float = 640+side*(320+n*(w+9)*0.25)
			for j in 4:
				tile(x-37,598+18*j,74.0,8.0,Color("384179"))
				tile(x-37,598+18*j,50+16*sin(j*2.7+clock*5),8.0,SKY if side==1 else GOLD)

func _draw():
	_space()
	_dock()
	_van()
	if stage==Stage.INBOUND:
		_hazard()
	elif stage==Stage.READY:
		var col := LIME if absf(gate-ship)<=tolerance else GOLD
		tile(496,126,288,65,INK,col,3,23,4)
		word(640,150,"P%d   •   %s"%[sender+1,"LAUNCH!" if absf(gate-ship)<=tolerance else "HOLD TO LAUNCH"],25,col,264,true)
		tile(512,171,maxf(1,256*(LIMIT-clock)/(LIMIT-deadline)),7,col)
	elif stage==Stage.FLIGHT:
		_package()
	_bridge()
