extends "res://core/arena.gd"

const PATH := "res://games/train/"
const SKY := preload("res://games/train/midnight.svg")
const VILLAGE := preload("res://games/train/village.svg")
const ENGINE := preload("res://games/train/express.svg")
const WHEEL := preload("res://games/train/gear.svg")
const GHOST := preload("res://games/train/ghost.svg")
# The 2× SVG packs an unlit branch, a white highlight and straight track.
const RAILS := preload("res://games/train/rails.svg")
const BRANCH := Rect2(0,0,744,300)
const LIT := Rect2(0,300,744,300)
const STRAIGHT := Rect2(0,600,744,80)
const RAIL_RECT := Rect2(-4,-20,372,150)

const AMBER := Color("ffcb69")
const MINT := Color("71ffdd")
const ROSE := Color("ff6787")
const X := 175.0
const Y := 340.0
const LIFT := 109.0
const SPACE := 364.0
const PLATFORM := SPACE * 0.5
const COUNT := 14
const TARGET := 10

static func info() -> Dictionary:
	return {
		"id":"train", "title":"Last Train to Nowhere", "mode":"Co-op", "min":2, "max":8,
		"duration":48, "tagline":"Even the undead hate a replacement bus.",
		"rules":["Board 10 ghosts together.", "Set your fork up or down for the ghost.", "Partner whistles on A. Hold X to brake."],
		"controls":["Fork up/down", "Whistle", "Hold brake"], "roles":["Signaller", "Guard"],
		"assets":[PATH+"midnight.svg", PATH+"express.svg", PATH+"village.svg", PATH+"gear.svg", PATH+"ghost.svg", PATH+"rails.svg"],
		"prop":PATH+"ghost.svg", "metric":"TICKETS", "color":"72eedb"
	}

# Pair each operator with a different partner on their own whistles.
# A diametrically opposite partner would repeat the same duo both ways
# at six and eight seats, letting two empty desks share all their misses.
static func guard_offset(count: int) -> int:
	return count/2 + int(count>=6 and count%2==0)

class Stop:
	var at := 0.0
	var driver := 0
	var guard := 0
	var lane := 0
	var pick := 0
	var locked := false
	var rung := false
	var passed := false
	var perfect := false
	var bot_set := 0.0
	var bot_call := 0.0
	var wait := 0.0
	var buffer := 0.0

var rails := CanvasTexture.new()
var route: Array[Stop] = []
var crew := []
var lever := []
var result := []
var distance := -340.0
var brake := 3.6
var braking := false
var boarded := 0
var arrived := 0
var shake := 0.0
var last_call := -8.0


func begin():
	rails.diffuse_texture = RAILS
	rails.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var dice := RandomNumberGenerator.new()
	dice.seed = randi()
	for k in COUNT:
		var s := Stop.new()
		s.at = k*SPACE
		s.driver = k % n
		s.guard = (k + guard_offset(n)) % n
		s.lane = -1 if dice.randi()%2==0 else 1
		if k>1 and route[k-1].lane==s.lane and route[k-2].lane==s.lane:
			s.lane *= -1
		s.bot_set = [230,349,486][difficulty] + dice.randf_range(-80,120)
		s.bot_call = [0.94,0.65,0.43][difficulty] + dice.randf_range(-0.2,0.38)
		route.append(s)
	for i in n:
		var rig := actor(i,self,Vector2(_desk(i)+20,661),0.66,false)
		crew.append(rig)
		result.append(0.0)
		lever.append(0.0)
	_update_status()

func _width() -> float:
	return minf(224.0,1248.0/n)

func _desk(i: int) -> float:
	return 640.0+_width()*(i-(n-1)*0.5)

# The nearest unlocked fork belongs to its own operator. Planning a future
# turn never overwrites another seat's switch, even with 8 active operators.
func next_turn(i: int) -> Stop:
	for s in route:
		if s.at-distance>=1056:
			break
		if s.driver==i and not s.locked:
			return s
	return null

func boarding() -> Stop:
	if arrived>=COUNT:
		return null
	var s := route[arrived]
	return s if s.locked and not s.passed else null

func _switch(s: Stop, direction: int):
	if direction == 0 or s.pick == direction:
		return
	s.pick = direction
	sfx("signal",0.30 if cpu(s.driver) else 0.8)

func _whistle(s: Stop):
	if s.rung:
		return
	s.rung = true
	s.perfect = distance-s.at >= PLATFORM*0.62
	last_call = elapsed
	sfx("whistle",0.45 if cpu(s.guard) else 0.76)
	burst(Vector2(_desk(s.guard),587),tint(s.guard),6)

func _pickup(s: Stop):
	s.passed = true
	arrived += 1
	var success := s.pick==s.lane and s.rung
	var station := Vector2(X+35,Y+LIFT*s.lane-72)
	if success:
		boarded += 1
		scores[s.guard] += 3 if s.perfect else 2
		result[s.guard] = 0.65
		burst(station,MINT,14)
		popup(station, "FIRST CLASS!" if s.perfect else "ALL ABOARD!", MINT)
		sfx("combo" if s.perfect else "airlock",0.75)
	else:
		shake = 0.38
		popup(station,"WRONG LINE!" if s.pick!=s.lane else "NO WHISTLE!",ROSE)
		sfx("squawk",0.62)

func step(dt: float):
	var wants_brake := false
	for i in n:
		var s := next_turn(i)
		if s:
			if cpu(i):
				if s.at-distance<s.bot_set:
					_switch(s,s.lane)
			else:
				var y := stick(i).y
				if absf(y)>.47:
					_switch(s,int(signf(y)))
		result[i] -= dt
		lever[i] = move_toward(lever[i],float(s.pick) if s else 0.0,dt*9.0)
		wants_brake = wants_brake or held(i,"x")
	var was_braking := braking
	braking = brake>0 and wants_brake
	if braking:
		brake = maxf(0,brake-dt)
		if not was_braking:
			sfx("steam",0.57)
	shake = maxf(0,shake-dt)
	distance += dt*(118.0+elapsed*0.91)*(0.20 if braking else 1.0)
	if arrived<COUNT:
		var s := route[arrived]
		# A press just before the engine reaches the points still counts.
		s.buffer = 0.38 if tap(s.guard) else s.buffer-dt
		if not s.locked and distance>=s.at:
			s.locked = true
			if s.pick==s.lane:
				scores[s.driver] += 2
				result[s.driver] = 0.52
				sfx("rail",0.64)
			else:
				sfx("clang",0.55)
		if s.locked:
			s.wait += dt
			if (s.wait>=s.bot_call if cpu(s.guard) else s.buffer>0):
				_whistle(s)
			if distance>=s.at+PLATFORM:
				_pickup(s)
	for i in n:
		var pose := "win" if result[i]>0 else "hold" if next_turn(i) else "idle"
		crew[i].pose("stumble" if shake>0 else pose,elapsed,-1)
	_update_status()
	if arrived==COUNT or left<=0:
		finish(range(n) if boarded>=TARGET else [],"%d of %d ghosts aboard. %s" % [boarded,COUNT,"Next stop, eternity!" if boarded>=TARGET else "Send a bus."])

func _update_status():
	var s := boarding()
	var cue := "SET THE FORKS FOR THE GHOSTS"
	if s:
		cue = "P%d  •  WHISTLE NOW!"%(s.guard+1) if not s.rung else "WHISTLE SENT"
	elif arrived<COUNT:
		cue = "P%d  •  STEER %s"%[route[arrived].driver+1, "UP" if route[arrived].lane<0 else "DOWN"]
	status = "%d / %d ABOARD    •    %s    •    %d STOPS LEFT"%[boarded,TARGET,cue,COUNT-arrived]

# Branch geometry is shared by the ties, illuminated rail and wheelbase.
func _rise(u: float) -> float:
	return LIFT*smoothstep(0.0,0.78,1.0-absf(u-1.0))

func _rail_point(at: float) -> Vector2:
	var k := floori(at/SPACE)
	var lane := 0
	if k>=0 and k<COUNT:
		var s := route[k]
		lane = s.pick if s.pick else -s.lane
	return Vector2(X+at-distance,Y+lane*_rise((at-k*SPACE)/PLATFORM))

func _flat_rails(x: float, direction: int):
	# A single span used to leave the last wheel hanging over the valley
	# at the start. Only tile as far as the visible edge in each direction.
	while x > -SPACE and x < 1280:
		draw_texture_rect_region(rails,Rect2(x-4,Y-20,372,40),STRAIGHT)
		x += SPACE*direction

func _rail(p: Vector2, d: int, chosen: bool, target: bool):
	if p.x< -SPACE-4 or p.x>1284:
		return
	# Mirror the same artwork around the switch. The ride still follows
	# _rail_point and the tint changes immediately when a fork is set.
	draw_set_transform(p,0,Vector2(1,d))
	draw_texture_rect_region(rails,RAIL_RECT,BRANCH)
	if chosen:
		draw_texture_rect_region(rails,RAIL_RECT,LIT,MINT if target else ROSE)
	draw_set_transform(Vector2.ZERO)

func _switchboard(s: Stop,x: float):
	var c := tint(s.driver)
	var set_color := MINT if s.pick==s.lane else ROSE if s.pick else AMBER
	var k := s.pick if s.pick else s.lane
	var j := s.driver+1
	tile(x-49,Y-28,98,56,INK,c,3,15,4)
	word(x-18,Y,"P%d"%j,23,c)
	var a := Vector2(x+23,Y)
	if not s.pick:
		word(a.x,a.y,"?",26,AMBER)
	else:
		draw_line(a-Vector2(0,14*k),a+Vector2(0,6*k),set_color,6)
		poly([a.x,a.y+18*k,a.x-12,a.y+2*k,a.x+12,a.y+2*k],set_color)
	var base := Vector2(x-22,Y+36)
	draw_line(base,base+Vector2(44,0),INK,10)
	draw_line(base,base+Vector2(44*clampf((s.at-distance)/SPACE,0,1),0),c,5)

func _station(s: Stop,x: float):
	if s.passed and s.rung and s.pick==s.lane:
		return
	var y := Y+LIFT*s.lane
	var pos := Vector2(x+PLATFORM,y-44)
	if pos.x>1360 or pos.x< -85:
		return
	var bob := 0.0 if reduced else 5.0*sin(4*elapsed+s.driver)
	draw_circle(pos,43,Color("66ffe037"))
	draw_texture_rect(GHOST,Rect2(pos+Vector2(-35,-39+bob),Vector2(70,76)),false)
	if s.passed:
		label_at(pos-Vector2(0,51),"?!",22,ROSE)
		return
	var call_y := pos.y-57
	var cue := "SENT!" if s.rung else "CALL!" if s.locked else "READY" if s.at-distance<72 else "NEXT"
	var color := MINT if s.rung else AMBER if s.locked or s.at-distance<72 else PAPER
	tile(pos.x-61,call_y-16,122,32,INK,color,2,10,3)
	word(pos.x-34,call_y,"P%d"%(s.guard+1),19,tint(s.guard))
	word(pos.x+18,call_y,cue,20,color,66,true)
	if s.locked and not s.rung:
		draw_arc(pos,44,-PI*0.5,TAU*(1-(distance-s.at)/PLATFORM)-PI*0.5,32,AMBER,5,true)

func _engine():
	var front := _rail_point(distance)
	var rear := _rail_point(distance-102)
	var at := front.lerp(rear,0.5)
	var tilt := clampf((front-rear).angle(),-0.60,0.60)
	if not reduced:
		at.y += sin(elapsed*42)*shake*12
	var size := 0.74
	draw_set_transform(at,tilt,Vector2.ONE*size)
	if not reduced:
		for i in 6:
			var t := fmod(elapsed*1.35+i/6.0,1.0)
			draw_circle(Vector2(32-140*t,-100-39*t),9+19*t,Color(1.0,0.83,0.83,(1.0-t)*0.58))
		var echo := (elapsed-last_call)/0.42
		if echo<1:
			draw_arc(Vector2(42,-96),16+44*echo,-1.62,-0.12,18,AMBER,6,true)
	poly([65,-57,240,-79,240,-14,65,-32],Color("ffea8640"))
	draw_texture(ENGINE,Vector2(-98,-130))
	for j in 3:
		var center := Vector2(-60+j*53,-18)
		var rot := distance/14
		draw_set_transform(at+(center*size).rotated(tilt),tilt+rot,Vector2.ONE*size)
		draw_texture(WHEEL,Vector2(-24,-24))
	draw_set_transform(at,tilt,Vector2.ONE*size)
	var crank := Vector2(8,-8).rotated(distance/14)
	draw_line(Vector2(-60,-18)+crank,Vector2(46,-18)+crank,INK,9,true)
	draw_line(Vector2(-60,-18)+crank,Vector2(46,-18)+crank,Color("ffd682"),4,true)
	draw_set_transform(Vector2.ZERO)

func _depot():
	tile(-5,548,1290,184,INK,Color("8f5466"),5,0)
	for x in range(14,1280,48):
		draw_line(Vector2(x,557),Vector2(x-36,720),Color("2d2341"),15)
	var s := boarding()
	for i in n:
		var x := _desk(i)
		var w := _width()-8.0
		var c := tint(i)
		var turn := next_turn(i)
		var call: bool = s and not s.rung and s.guard==i
		var text := "ON DECK"
		var accent := Color("a99abb")
		if call:
			text = "WHISTLE!"
			accent = AMBER
		elif turn:
			text = "SET FORK" if turn.pick==0 else "UP" if turn.pick<0 else "DOWN"
			accent = c if not turn.pick else MINT if turn.pick==turn.lane else ROSE
		elif result[i]>0:
			text = "NICE!"
			accent = MINT
		tile(x-w/2,562,w,145,Color("392841"),accent,3,14)
		tile(x-w/2+6,566,42,29,INK,c,2,8)
		word(x-w/2+27,580,"P%d"%(i+1),18,c)
		var pivot := Vector2(x-37,653)
		var end := pivot+Vector2(0,-39).rotated(lever[i]*0.82)
		draw_line(pivot,end,INK,13,true)
		draw_line(pivot,end,Color("dfa78c"),7,true)
		draw_circle(end,14,INK)
		draw_circle(end,10,accent)
		draw_circle(end-Vector2(3,3),3,PAPER)
		tile(x-w/2+4,665,w-8,37,INK)
		word(x,683,text,24,accent,w-12,true)
		if call:
			twinkle(Vector2(x+53,580),10,AMBER)
	# The lamp row doubles as a route map. A hole in a punched ticket
	# means a passenger boarded. Missed stops show a cross.
	tile(16,494,200,40,INK,AMBER if braking else Color("aa7e9f"),2,12)
	word(59,514,"BRAKE",18,AMBER)
	tile(100,507,104,15,Color("584663"))
	tile(100,507,maxf(1,104*brake/3.6),15,ROSE if braking else AMBER)
	tile(229,502,1030,24,INK)
	for k in COUNT:
		var dot := Vector2(260+k*74,514)
		var stop := route[k]
		var hit := stop.pick==stop.lane and stop.rung
		draw_circle(dot,17,INK)
		if stop.passed:
			draw_circle(dot,12,MINT if hit else ROSE)
			if hit:
				draw_circle(dot,4,INK)
			else:
				for side in [-1,1]:
					draw_line(dot+Vector2(-6,side*6),dot+Vector2(6,-side*6),INK,4,true)
		elif k==arrived:
			draw_circle(dot,13,AMBER)
			poly([dot.x-5,507,dot.x+7,514,dot.x-5,521],INK)
		else:
			draw_circle(dot,7,Color("77658b"))
	if n<=4:
		for side in [-1,1]:
			var center: float = 640+side*(320+n*_width()*0.25)
			var radius := 54.0 if n<4 else 36.0
			var dial := Vector2(center,635)
			draw_circle(dial,radius+6,INK)
			draw_circle(dial,radius+2,AMBER)
			draw_circle(dial,radius-3,Color("332441"))
			for j in 12:
				var tick := Vector2.RIGHT.rotated(j*TAU/12)
				draw_line(dial+tick*(radius-10),dial+tick*(radius-3),AMBER,3)
			draw_line(dial,dial+Vector2.UP.rotated(elapsed*TAU/60)*(radius-13),PAPER,4,true)
			draw_line(dial,dial+Vector2.UP.rotated(side*1.1)*radius*0.43,ROSE,5,true)
			draw_circle(dial,5,AMBER)

func _draw():
	draw_texture(SKY,Vector2.ZERO)
	var scroll := 0.0 if reduced else fposmod((distance+340)*0.17,1280)
	draw_texture(VILLAGE,Vector2(-scroll,150))
	draw_texture(VILLAGE,Vector2(1280-scroll,150))
	# Approach and departure viaducts.
	_flat_rails(X-SPACE-distance,-1)
	_flat_rails(X+COUNT*SPACE-distance,1)
	for s in route:
		var p := Vector2(X+s.at-distance,Y)
		if p.x< -SPACE-40 or p.x>1320:
			continue
		poly([p.x-18,Y,p.x+18,Y,p.x+29,546,p.x-29,546],Color("221831"))
		draw_line(Vector2(p.x-58,548),p,Color("271936"),9,true)
		draw_line(Vector2(p.x+58,548),p,Color("271936"),9,true)
		for j in 5:
			draw_line(p+Vector2(-17,52+j*31),p+Vector2(18,52+j*31),Color("684057"),3)
		for d in [-1,1]:
			_rail(p,d,s.pick==d,s.lane==d)
		if not s.locked and p.x<1231:
			_switchboard(s,p.x)
		_station(s,p.x)
	_engine()
	_depot()
