extends "res://core/arena.gd"

const PATH="res://games/curling/"
const COLORS=[Color("75edff"),Color("ff9175")]
const GOLD=Color("ffda57")
const HEATS=5
const PERIOD=7.0
const CUT=2.75
const BELL=5.78
const FRICTION=311.0
const RADIUS=39.0
const BULL=49
const LOW=273.0
const HIGH=795.0
const BUILD=1.12
const SPOTS=[Vector2(640,424),Vector2(640,364),Vector2(640,484),Vector2(640,400),Vector2(640,454)]
const TEAM=["A","B"]
var chairs=[]
var center=SPOTS[0]
var house
var heat=0
var clock=0.0
var settled=false
var tally=[0,0]
var lead=-1
var second=-1
var banner=""
var marks:=PackedVector2Array()
var bump_lock=0.0
var last_bump=Vector2.ZERO
var bump_age=0.0

static func info()->Dictionary:
	return {"id":"curling","title":"Couch Curling","mode":"Teams","min":2,"max":8,
		"duration":35,"tagline":"Sitting down is a contact sport.",
		"objective":"Five heats. Closest +1. Gold center +2.",
		"rules":["Aim at the gold star. Neutral centers.",
			"Hold to build power. Release to slide.",
			"Brake once or bump a rival off target."],
		"controls":["Aim","Hold / Launch","Brake"],
		"roles":["A","B"],"metric":"PTS","side_hint":"A STARTS LEFT   •   B STARTS RIGHT",
		"prop":PATH+"chair.svg","assets":[PATH+"bg.svg",PATH+"chair.svg",PATH+"arms.svg",PATH+"house.svg"],
		"color":"86e5ff"}

func _rail(pos:Vector2,dimensions:Vector2):
	var body=StaticBody2D.new()
	var hitbox=CollisionShape2D.new()
	hitbox.shape=RectangleShape2D.new()
	hitbox.shape.size=dimensions
	body.position=pos
	body.collision_layer=1
	body.collision_mask=0
	body.add_child(hitbox)
	add_child(body)

func begin():
	picture(PATH+"bg.svg",self,Vector2(640,360)).z_index=-12
	house=picture(PATH+"house.svg",self,center)
	house.z_index=-8
	_rail(Vector2(640,172),Vector2(1280,40))
	_rail(Vector2(640,683),Vector2(1280,40))
	_rail(Vector2(24,425),Vector2(40,566))
	_rail(Vector2(1256,425),Vector2(40,566))
	marks.resize(n)
	for i in n:
		var side=1 if i%2==0 else -1
		var b=CharacterBody2D.new()
		b.motion_mode=CharacterBody2D.MOTION_MODE_FLOATING
		b.collision_layer=2
		b.collision_mask=1
		var hitbox=CollisionShape2D.new()
		hitbox.shape=CircleShape2D.new()
		hitbox.shape.radius=RADIUS
		b.add_child(hitbox)
		add_child(b)
		var pivot=Node2D.new()
		b.add_child(pivot)
		var back=picture(PATH+"chair.svg",pivot,Vector2(0,-14),.62)
		back.flip_h=side<0
		back.modulate=COLORS[i%2]
		var rig=actor(i,pivot,Vector2(-6*side,8),.84 if n<=4 else .74,false)
		var arms=picture(PATH+"arms.svg",pivot,Vector2(0,5),.62)
		arms.modulate=COLORS[i%2]
		var badge=tag(i,self,Vector2.ZERO)
		badge.scale=Vector2.ONE*.85
		badge.z_index=460
		chairs.append({"b":b,"rig":rig,"pivot":pivot,"badge":badge,"v":Vector2.ZERO,
			"braked":false,"launched":false,"charging":false,"power":0.0,
			"side":side,"aim":Vector2.RIGHT,"at":0.0,"brain":0.0,"error":0.0,
			"bonk":0.0,"tilt":0.0,"skid":0.0,"lag":0.0,"assist":false,"tag_x":0.0})
	_reset()

func _reset():
	center=SPOTS[heat]
	house.position=center
	house.reset_physics_interpolation()
	settled=false
	lead=-1
	second=-1
	bump_age=0.0
	bump_lock=0.0
	for i in n:
		var c=chairs[i]
		var players=int((n+1-i%2)/2)
		var rank=(int(i/2)+heat)%players
		var y=423.0 if players==1 else 268.0+331.0*rank/(players-1)
		c.b.position=Vector2(640-477*c.side,y)
		c.b.reset_physics_interpolation()
		c.v=Vector2.ZERO
		c.power=0.0
		c.charging=false
		c.launched=false
		c.braked=false
		c.bonk=0.0
		c.skid=0.0
		c.tilt=0.0
		c.aim=c.b.position.direction_to(center)
		c.at=randf_range(.21,1.59)
		c.error=randf_range(-1,1)*[.224,.137,.072][difficulty]
		c.assist=randf()<.24+.16*difficulty
		var ideal=sqrt(2*FRICTION*c.b.position.distance_to(center))
		c.brain=clampf((ideal-LOW)/(HIGH-LOW)+randf_range(-.146,.172)*(1.12-.29*difficulty)+(.16 if c.assist else 0.0),.05,.96)
		c.lag=randf_range(.13,.38)-.048*difficulty
		c.pivot.rotation=0.0
		c.pivot.scale=Vector2.ONE
		c.rig.pose("ride",elapsed,c.side)
		c.tag_x=63.0 if n>=7 else 0.0
		c.badge.position=c.b.position+Vector2(c.side*c.tag_x,-53 if n>=7 else -91)
		c.badge.reset_physics_interpolation()
		c.b.modulate=Color.WHITE
		c.b.z_index=1
	_title()

func _title():
	var action="HOLD & RELEASE" if clock<CUT else "BRAKE ONCE!"
	status="HEAT %d / %d    •    A  %d   /   %d  B    •    %s"%[heat+1,HEATS,tally[0],tally[1],banner if settled else action]

func _launch(i):
	var c=chairs[i]
	c.launched=true
	c.charging=false
	c.v=c.aim*lerpf(LOW,HIGH,c.power)
	c.skid=.22
	c.b.z_index=3
	burst(c.b.position,COLORS[i%2],5)
	sfx("launch",.72)

func _aim(i:int,dt:float):
	var c=chairs[i]
	var control=stick(i)
	var down=held(i) or tap(i)
	var direct=c.b.position.direction_to(center)
	if cpu(i):
		control=direct.rotated(c.error)
		down=clock>=c.at and c.power<c.brain
	if clock>=CUT:
		if c.charging:
			_launch(i)
		else:
			c.b.modulate=Color("a4bbc9")
		return
	# A centered stick provides a valid default shot. Both teams can pick
	# a bank angle but never fire backwards outside the rink.
	if control.length()<.18:
		c.aim=direct
	else:
		c.aim=Vector2(maxf(.35,absf(control.x))*c.side,control.y).normalized()
	if down:
		if not c.charging:
			c.charging=true
			if not cpu(i):
				sfx("charge",.45)
		c.power=minf(1,c.power+dt/BUILD)
	elif c.charging:
		_launch(i)

func _slide(i:int,dt:float):
	var c=chairs[i]
	var b=c.b
	var brake=tap(i,"x")
	if cpu(i):
		var offset=center-b.position
		var drift=c.v.length_squared()/(2*FRICTION)
		brake=c.assist and c.v.length()>150 and offset.dot(c.v)>0 and offset.length()<drift*.19+c.v.length()*c.lag*.5
	if brake and not c.braked and c.v.length()>10:
		c.braked=true
		c.v*=.43
		c.skid=.32
		burst(b.position,Color.WHITE,6)
		sfx("dash",.6)
	c.v=c.v.move_toward(Vector2.ZERO,FRICTION*dt)
	if c.v.length_squared()<.09:
		return
	var hit=b.move_and_collide(c.v*dt)
	if hit:
		c.v=c.v.bounce(hit.get_normal())*.73
		b.move_and_collide(hit.get_remainder().bounce(hit.get_normal())*.73)
		c.bonk=.22
		if c.v.length()>85:
			sfx("rail",.58)

func _contacts():
	# Symmetric mass and impulse. Swept wall collisions use Godot, then
	# overlapping active chair discs share penetration and exchange momentum.
	for i in n:
		var a=chairs[i]
		if not a.launched:
			continue
		for j in range(i+1,n):
			var b=chairs[j]
			if not b.launched:
				continue
			var d=b.b.position-a.b.position
			if d.length_squared()>=4*RADIUS*RADIUS:
				continue
			var axis=d.normalized() if d.length_squared()>.001 else Vector2.RIGHT
			var shift=axis*(2*RADIUS-d.length())*.5
			a.b.move_and_collide(-shift)
			b.b.move_and_collide(shift)
			var approach=(a.v-b.v).dot(axis)
			if approach<=0:
				continue
			var impulse=axis*approach*.91
			a.v-=impulse
			b.v+=impulse
			if approach>95:
				a.bonk=.22
				b.bonk=.22
				if bump_lock<=0:
					bump_lock=.087
					last_bump=(b.b.position+a.b.position)*.5
					bump_age=.16
					sfx("bumper",minf(1,approach*.002+.34))
					burst(last_bump,GOLD,7)

func _award():
	settled=true
	var best=INF
	lead=-1
	second=-1
	for i in n:
		if not chairs[i].launched:
			continue
		var distance=chairs[i].b.position.distance_to(center)
		if distance<best-.05:
			best=distance
			lead=i
			second=-1
		elif absf(distance-best)<=.05 and i%2!=lead%2:
			second=i
	if lead<0:
		banner="NO LAUNCH"
		_title()
		return
	var pts=2 if best<=BULL else 1
	tally[lead%2]+=pts
	banner="P%d   •   %s +%d"%[lead+1,TEAM[lead%2],pts]
	if second>=0:
		tally[second%2]+=pts
		banner="TIE   •   BOTH +%d"%pts
	for i in n:
		scores[i]=tally[i%2]
		if i==lead or i==second:
			burst(chairs[i].b.position,GOLD,13)
			chairs[i].b.z_index=6
	sfx("score")
	_title()

func _pose(i:int,dt:float):
	var c=chairs[i]
	c.skid=maxf(0,c.skid-dt)
	c.bonk=maxf(0,c.bonk-dt)
	var won=i==lead or i==second
	var angle=0.0 if reduced else clampf(c.v.x*.00031,-.18,.18)
	var punch=0.0 if reduced else sin(PI*c.bonk/.22)
	c.tilt=lerpf(c.tilt,angle,minf(1,dt*18))
	c.pivot.rotation=c.tilt-c.side*.17*punch
	var dip=.105*punch+(.067*c.power if c.charging and not reduced else 0.0)
	c.pivot.scale=Vector2(1+dip*.55,1-dip)
	c.rig.pose("win" if won else ("stumble" if c.bonk>0 else "ride"),elapsed,c.side)
	var stack=n>=7 and not c.launched
	c.tag_x=move_toward(c.tag_x,63.0 if stack else 0.0,dt*817)
	var at=c.b.position+Vector2(c.side*c.tag_x,-96 if n<=4 else -86+c.tag_x*.52)
	at.y=maxf(137,at.y)
	for j in i:
		if absf(at.x-marks[j].x)<43 and absf(at.y-marks[j].y)<34:
			at.x=marks[j].x+signf(at.x-marks[j].x+.01)*45
	marks[i]=at
	c.badge.position=at

func step(dt):
	clock=elapsed-heat*PERIOD
	if clock>=PERIOD and heat<HEATS-1:
		heat+=1
		clock-=PERIOD
		_reset()
		sfx("whistle",.61)
	bump_lock=maxf(0,bump_lock-dt)
	bump_age=maxf(0,bump_age-dt)
	if not settled:
		for i in n:
			if not chairs[i].launched:
				_aim(i,dt)
			if chairs[i].launched:
				_slide(i,dt)
		_contacts()
		if clock>=BELL:
			_award()
		elif clock>=CUT and clock<CUT+dt:
			_title()
	for i in n:
		_pose(i,dt)
	if left<=0:
		var winners=range(n).filter(func(i):return tally[i%2]==tally.max() and tally[i%2]>0)
		finish(winners,"A   %d    /    %d   B     •     Five heats on the ice."%[tally[0],tally[1]])

func _guide(i:int):
	var c=chairs[i]
	var at=c.b.position
	var color=COLORS[i%2]
	if not c.launched and clock<CUT:
		if not cpu(i):
			var gap=LOW+(HIGH-LOW)*c.power
			var distance=minf(784,gap*gap/(2*FRICTION)) if c.charging else 235.0
			var limit=(624-at.y) if c.aim.y>0 else (at.y-231)
			var end=at+c.aim*minf(distance,limit/maxf(absf(c.aim.y),.001))
			var dots=maxi(2,int(end.distance_to(at)/29))
			for j in range(1,dots):
				var point=at.lerp(end,float(j)/dots)
				draw_circle(point,5,INK)
				draw_circle(point,3,color)
			draw_circle(end,11,INK)
			draw_circle(end,7,tint(i))
		# Meters stay outside the launch rail instead of behind the next rider.
		var rail=at+Vector2(-80*c.side,-15)
		tile(rail.x-10,rail.y-46,20,92,INK,color,2,6)
		if c.power>0:
			draw_rect(Rect2(rail.x-6,rail.y+42-84*c.power,12,84*c.power),GOLD)
	elif c.launched and not settled and not reduced and c.v.length_squared()>42000:
		var trail=-c.v.normalized()
		var normal=trail.orthogonal()
		for k in 3:
			var p=at+normal*(k-1)*16+trail*31
			draw_line(p,p+trail*(c.v.length()*.105+(18 if k==1 else 0)),Color("f9ffffca"),6,true)
	if c.skid>0 and c.braked and not reduced:
		draw_arc(at,52-c.skid*41,0,TAU,20,Color(PAPER,c.skid*3),5,true)
	draw_set_transform(at+Vector2(0,31),0,Vector2(1,.32))
	draw_circle(Vector2.ZERO,47,Color("18264f91"))
	draw_arc(Vector2.ZERO,43,0,TAU,24,GOLD if i==lead or i==second else color,8,true)
	draw_set_transform(Vector2.ZERO)
	var badge=at+Vector2(-c.side*47,18)
	draw_circle(badge,16,INK)
	word(badge.x,badge.y,TEAM[i%2],20,color,29,true)
	if c.launched and not c.braked and not settled:
		draw_arc(badge,19,0,TAU,24,tint(i),4,true)

func _draw():
	if not house:
		return
	var t=clampf(1-clock/CUT,0,1)
	tile(401,110,478,58,INK,GOLD if settled else PAPER,3,14)
	word(467,139,"A  %d"%tally[0],31,COLORS[0],92,true)
	word(814,139,"B  %d"%tally[1],31,COLORS[1],92,true)
	var cue=banner if settled else ("LAUNCH   %.1f"%maxf(0,CUT-clock) if clock<CUT else "CLOSEST WINS")
	word(640,135,cue,25,GOLD if settled else PAPER,219,true)
	if not settled:
		draw_rect(Rect2(536,153,208*(t if clock<CUT else clampf((BELL-clock)/(BELL-CUT),0,1)),5),GOLD)
	for i in n:
		_guide(i)
	if settled and lead>=0:
		for i in n:
			if i==lead or i==second:
				draw_arc(chairs[i].b.position,60,0,TAU,32,INK,10,true)
				draw_arc(chairs[i].b.position,60,0,TAU,32,GOLD,6,true)
	if bump_age>0:
		twinkle(last_bump,21 if reduced else 38*bump_age/.16,GOLD)
	tile(396,677,488,38,INK,Color.TRANSPARENT,0,9)
	word(640,696,"FIVE HEATS     •     CLOSEST +1     •     GOLD +2",22,PAPER,466,true,4)
