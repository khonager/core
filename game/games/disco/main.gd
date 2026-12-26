extends "res://core/arena.gd"
# Cue times are seconds, independent of sound, frame rate or viewport size.
const ROOT := "res://games/disco/"
const ART := [ROOT+"club.svg", ROOT+"dj.svg", ROOT+"stop.svg", ROOT+"spark.svg"]
const DIRS := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
const TERMS := ["LEFT", "RIGHT", "UP", "DOWN", "JUMP", "SPIN", "FREEZE"]
const COLORS := ["61effa","61effa","61effa","61effa","c5fc53","ff93ef","ff716c"]
const COUNTS := 32
const HOLD := 6
const WINDOW := 0.30
const BUFFER := 0.065
const PERFECT := 0.125
const TARGET := Vector2(498,267)
const SKY := Color("71f1fb")
const GOLD := Color("ffdb65")
const PINK := Color("ff7dde")
const RED := Color("ff7566")
var dj: Sprite2D
var stop_icon: Texture2D
var spark: Texture2D
var dancers: Array = []
var lane := 0.0
var moves: Array[int] = []
var schedule: Array[float] = []
var beat := -1
var delta := -1.0
var signal_sent := false
var crowd := 0

static func info() -> Dictionary:
	return {
		"id":"disco", "title":"Disco Malfunction", "mode":"Free", "min":2, "max":8,
		"duration":36, "tagline":"A mirror ball with control issues.",
		"rules":["Hit each cue in the ring.", "Centre +2. Close +1. Chain five +2.", "Red hand? Let go and freeze!"],
		"controls":["Pose", "Jump", "Spin"],
		"roles":["Dancer"], "metric":"STYLE", "color":"fc8ee2",
		"assets":ART, "prop":ART[1]
	}

func begin() -> void:
	picture(ART[0], self, Vector2(640, 360)).z_index = -20
	dj = picture(ART[1], self, Vector2(161,268), 0.83)
	stop_icon = load(ART[2])
	spark = load(ART[3])
	var clock := 1.7
	# Each phrase includes all four tilts, a jump, a spin and a freeze.
	# Two neighbouring cues never need the same command.
	for part in 4:
		var hand := [0,1,2,3,4,5,randi_range(0,5)]
		hand.shuffle()
		var freeze_at := randi_range(4,6)
		for j in 8:
			schedule.append(clock)
			clock += [1.30,1.10,0.96,0.88][part]
			if j == freeze_at:
				moves.append(HOLD)
			else:
				if not moves.is_empty() and moves.back()==hand.back():
					hand.push_front(hand.pop_back())
				if not moves.is_empty() and moves.back()==hand.back():
					hand[-1] = (hand.back() + randi_range(1,5)) % 6
				moves.append(hand.pop_back())
	lane = minf(1192.0/n, 254.0)
	for i in n:
		var x := 640.0 + (i-(n-1)*0.5)*lane
		var rig = actor(i,self,Vector2(x,606),1.08,false)
		dancers.append({"rig":rig,"x":x,"latch":-1,"chain":0,"judged":false,
			"result":"READY","col":PAPER,"move":-1,"since":-1.0,"armed":false,
			"delay":0.0,"choice":-1,"buffer":-1})
	_next()

func _next() -> void:
	beat += 1
	signal_sent = false
	crowd = 0
	if beat >= COUNTS:
		status = "Last pose!     •     The DJ needs a lie down."
		return
	status = "POSE   %d / %d     •     Centre +2     •     Close +1     •     Five in a row +2" % [beat+1,COUNTS]
	for i in n:
		var d = dancers[i]
		d.judged = false
		d.buffer = -1
		if cpu(i):
			var speed: float = [0.46,0.30,0.19][difficulty]
			d.delay = randf_range(-speed*0.52,speed)
			var wrong: bool = randf() < [0.31,0.19,0.084][difficulty] + (beat/8)*0.022
			if moves[beat] == HOLD:
				d.choice = -1 if not wrong else randi_range(0,5)
			else:
				d.choice = moves[beat] if not wrong else (moves[beat]+randi_range(1,5))%6

func _read(i: int, d: Dictionary) -> int:
	# Two thresholds reject stick drift. Deliberate changes of direction
	# count without demanding a frame of neutral between different poses.
	var axis := stick(i)
	var last: int = d.latch
	var dim := int(absf(axis.y)>absf(axis.x))
	var candidate := -1
	if axis.length()<0.23:
		d.latch = -1
	elif absf(axis[dim])>0.46:
		var direction := dim*2+int(axis[dim]>0.0)
		if last<0 or last/2==dim or absf(axis[dim])>absf(axis[1-dim])+0.13:
			d.latch = direction
			if direction!=last: candidate = direction
	if tap(i): return 4
	if tap(i,"x"): return 5
	# A d-pad tap can begin and end between physics samples.
	for k in 4:
		if tap(i,["left","right","up","down"][k]): return k
	return candidate

func _judge(i: int, d: Dictionary, chosen: int, offset: float) -> void:
	d.judged = true
	d.since = elapsed
	d.move = chosen
	var freeze := moves[beat] == HOLD
	if chosen != moves[beat] or (freeze and not d.armed):
		d.chain = 0
		d.col = RED
		d.result = "MISS" if chosen < 0 else ("STILL" if freeze and chosen==HOLD else "OOPS")
		if chosen == HOLD: d.col = PAPER
		if chosen >= 0 and chosen != HOLD and not cpu(i): sfx("buzz",0.48)
		return
	d.armed = not freeze
	d.chain += 1
	crowd += 1
	var perfect := absf(offset)<=PERFECT or freeze
	var extra: bool = d.chain % 5 == 0
	var gain := (2 if perfect else 1) + (2 if extra else 0)
	d.col = GOLD if extra else (LIME if perfect else SKY)
	d.result = ("FIVE" if extra else ("ICE" if freeze else ("ACE" if perfect else ("EARLY" if offset<0 else "LATE")))) + " +%d"%gain
	scores[i] += gain
	if extra or (perfect and not cpu(i)):
		burst(Vector2(d.x,511),tint(i),11 if extra else 6)
	if extra and crowd == 1: sfx("combo",0.69)
	elif not cpu(i) and crowd<=2: sfx("pop" if perfect else "click",0.64)

func _listen(i: int, d: Dictionary) -> void:
	if d.judged:
		if not cpu(i): _read(i,d)
		return
	var freeze := moves[beat] == HOLD
	var pressed := -1
	if not cpu(i):
		pressed = _read(i,d)
	elif d.choice >= 0 and delta >= d.delay:
		pressed = d.choice
	if delta < -WINDOW:
		if not freeze and delta >= -WINDOW-BUFFER and pressed>=0:
			d.buffer = pressed
		return
	if freeze:
		var moving: bool = pressed >= 0 or held(i) or held(i,"x") or held(i,"y") or stick(i).length()>0.45
		if moving: _judge(i,d,0,delta)
		elif delta>=WINDOW: _judge(i,d,HOLD,delta)
		return
	if pressed<0: pressed = d.buffer
	if pressed>=0:
		_judge(i,d,pressed,delta)
	elif delta>=WINDOW:
		_judge(i,d,-1,delta)

func _pose(i: int, d: Dictionary) -> void:
	var age: float = elapsed-d.since
	var f := clampf(age/0.53,0,1)
	var pulse := sin(PI*f)
	var angle := 0.0
	var lift := 0.0
	var state := "idle"
	var face := 1 if d.x < 640 else -1
	var size := 1.07 if n<7 else 1.04
	if f<1:
		if d.col==RED:
			state = "stumble"
		else:
			match d.move:
				0,1:
					face = -1 if d.move==0 else 1
					state = "hold"
					angle = 0.30*pulse*face
				2:
					state = "win"
				3:
					state = "ride"
					lift = -13*pulse
				4:
					state = "jump"
					lift = 22*pulse
					angle = -0.29*pulse*face
				5:
					state = "emote"
					angle = 0.28*pulse*face
					if not reduced:
						size *= 1.0-0.15*pulse
						if f>0.25 and f<0.76: face *= -1
				HOLD:
					state = "hold"
	if not reduced:
		d.rig.rotation = angle
		d.rig.position.y = 610 - lift - 3.5*sin(elapsed*6.2 + i*0.8)
		d.rig.scale = Vector2.ONE*size
		if d.move==5 and f<1 and d.col!=RED:
			d.rig.scale.x *= maxf(0.20,absf(cos(TAU*f)))
	d.rig.pose(state,elapsed,face)

func step(_dt: float) -> void:
	if beat < COUNTS:
		delta = elapsed-schedule[beat]
		if not signal_sent and delta >= -WINDOW:
			signal_sent = true
			if moves[beat]==HOLD: sfx("scratch",0.85)
			else: sfx("snap",0.48)
		for i in n:
			_listen(i,dancers[i])
		if delta>=WINDOW:
			_next()
			if beat<COUNTS: delta = elapsed-schedule[beat]
	for i in n:
		_pose(i,dancers[i])
	if not reduced:
		dj.position.y = 268+sin(elapsed*4.4)*7.0
		dj.rotation = 0.10*sin(elapsed*5.2)
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"The dance floor has called in sick.")

func _cue(move: int, center: Vector2, radius: float, active: bool) -> void:
	var shade := Color(COLORS[move])
	draw_circle(center+Vector2(0,6),radius+5,INK,true,-1,true)
	draw_circle(center,radius+4,INK,true,-1,true)
	draw_circle(center,radius,shade,true,-1,true)
	draw_arc(center,radius-6,0,TAU,48,Color("ffffff90"),3,true)
	if move < 4:
		draw_set_transform(center,DIRS[move].angle(),Vector2.ONE*radius/64)
		poly([-42,-14,0,-14,0,-40,48,0,0,40,0,14,-42,14], INK)
		draw_set_transform(Vector2.ZERO)
	elif move == HOLD:
		var r := Vector2.ONE*radius*0.92
		draw_texture_rect(stop_icon,Rect2(center-r,2*r),false)
	else:
		word(center.x,center.y, "A" if move==4 else "X",int(radius*1.27),INK,radius*1.6)
	var y := 364.0 if active else 355.0
	var scale_x := 150 if active else 133
	tile(center.x-scale_x/2,y-18,scale_x,36,INK,shade,2,11)
	word(center.x,y,TERMS[move],26 if active else 22,shade,scale_x-7,true)

func _strip() -> void:
	tile(298,160,912,235,Color("191537"),PINK,5,39,7)
	for i in 12:
		var x := 330+i*76
		poly([x+8,236,x-15,267,x+8,298,x+23,298,x,267,x+23,236],Color("392769"))
	# Fixed target, with a matching time bar in reduced motion mode.
	var ready := beat<COUNTS and absf(delta)<=WINDOW
	var target := GOLD if ready else PAPER
	var radius := 85.0
	if not reduced:
		radius += 6.0 * (1.0-smoothstep(0.0,WINDOW,absf(delta)))
	draw_circle(TARGET,radius+7,INK)
	draw_circle(TARGET,radius,Color("442747"))
	draw_arc(TARGET,radius,0,TAU,68,target,7,true)
	draw_arc(TARGET,radius-12,0,TAU,68,PINK,3,true)
	tile(TARGET.x-102,112,204,53,target,INK,4,15,4)
	var text := "HIT!" if ready else "LINE UP"
	if beat==COUNTS: text = "TAKE A BOW"
	elif moves[beat]==HOLD: text = "FREEZE!" if ready else "LET GO"
	word(TARGET.x,138,text,31,INK,187,true)
	word(969,134,"COMING UP",23,PAPER,291,true,5)
	for k in range(mini(beat+3,COUNTS)-1,beat-1,-1):
		var x := TARGET.x + (k-beat)*236.0 if reduced else TARGET.x+(schedule[k]-elapsed)*226.0
		if x > 1150: continue
		_cue(moves[k],Vector2(x,TARGET.y),66 if k==beat else 52,k==beat)
	if beat==COUNTS:
		word(830,269,"GIVE IT UP FOR YOUR KNEES!",42,GOLD,509,true,6)
		draw_texture_rect(spark,Rect2(428,197,140,140),false)
		return
	var moving := moves[beat]!=HOLD
	var line := "TILT   /   A  JUMP   /   X  SPIN" if moving else "Let go! Freeze after a hit for +2."
	tile(336,406,868,48,INK,SKY if moving else RED,3,14,4)
	word(912,429,line,26 if session.settings.large else 24,PAPER,535,true)
	draw_line(Vector2(369,429),Vector2(625,429),Color("645b91"),13)
	draw_line(Vector2(447,429),Vector2(549,429),LIME if moving else RED,13)
	draw_line(Vector2(477,429),Vector2(519,429),GOLD,16)
	var marker := Vector2(498+clampf(delta*170,-129,127),429)
	draw_circle(marker,14,INK)
	draw_circle(marker,10,PAPER)

func _draw() -> void:
	if dancers.is_empty(): return
	_strip()
	var section := mini(beat/8,3)
	tile(64,405,188,47,INK,GOLD,3,14,4)
	word(158,428,["WARM UP","GET DOWN","FASTER!","FRENZY!"][section],27,GOLD,170,true)
	for i in n:
		var d = dancers[i]
		var x: float = d.x
		var w := minf(lane-9,213)
		var fresh: bool = elapsed-d.since<0.62 or beat>=COUNTS
		var hue_i := tint(i)
		var shade: Color = d.col if fresh else hue_i
		draw_set_transform(Vector2(x,608),0,Vector2(1,0.23))
		draw_circle(Vector2.ZERO,w*0.51,INK)
		draw_circle(Vector2.ZERO,w*0.45,shade if fresh else Color("534788"))
		draw_set_transform(Vector2.ZERO)
		var points: int = d.chain%5
		if d.chain>0 and points==0 and fresh: points=5
		for j in 5:
			var start := x - (w-15)*0.5 + j * (w-15) / 5.0
			tile(start,627,(w-15)/5.0-2,14,GOLD if j<points else Color("45366a"),INK,2,5)
		tile(x-w/2,648,w,54,INK,hue_i,3,14,4)
		tile(x-w/2+4,652,47,46,hue_i,Color.TRANSPARENT,0,10)
		word(x-w/2+27,675,"P%d"%(i+1),26,INK,43,true)
		var label: String = d.result if fresh else ("STOP!" if moves[beat]==HOLD else "READY")
		word(x+25,675,label,26 if session.settings.large else 24,shade if fresh else PAPER,w-60,true)
