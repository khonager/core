extends "res://core/arena.gd"

# Each golfer has a separate green. Coordinates represent the ball centre,
# with the rails inset by R. Reflection across a rail gives a true bank aim.
const PATH="res://games/putt/"
const WIDTH=450.0
const R=9.0
const BUN=21.0
const CUP=17.0
const DRAG=560.0
const RANGE=670.0
const LIP=405.0
const BUILD=1.17
const GOLD=Color("ffe360")
const MINT=Color("6bf5cc")
const PINK=Color("ff77a9")
const VERGE=Color("157584")
const GREENS=[Color("36c6b6"),Color("62c7db"),Color("69d399")]
const NAMES=["DIRECT","TOP","BOTTOM"]

static func info()->Dictionary:
	return {"id":"putt","title":"Putt Purgatory","mode":"Free","min":2,"max":8,"duration":45,
		"tagline":"Even the afterlife has a dress code.",
		"objective":"Sink the most cups. Release in gold.",
		"rules":["Left or right trims your aim.","Switch rails to dodge angry buns.","Build power. Release in the gold band."],
		"controls":["Trim aim","Hold / putt","Bank aim"],"roles":["Golfer"],"metric":"CUPS",
		"assets":[PATH+"dusk.svg",PATH+"cup.svg",PATH+"bun.svg"],"color":"71ebce"}

var lanes=[]
var zoom=1.0
var height=108.0
var cup_art
var bun_art

func begin():
	picture(PATH+"dusk.svg",self,Vector2(640,360)).z_index=-12
	cup_art=load(PATH+"cup.svg")
	bun_art=load(PATH+"bun.svg")
	zoom=2.0 if n==2 else 1.0
	var cols=1 if n==2 else 2
	var stride=602.0/ceili(float(n)/cols)
	height=stride/zoom-46.0
	for i in n:
		var x=640 if i==n-1 and n%2 else (i%cols+.5)*1280/cols
		var y=110+(floori(float(i)/cols)+.5)*stride
		var origin=Vector2(x-159*zoom,y-height*.5*zoom)
		var size=minf(.92,(height-31)/123)
		var rig=actor(i,self,origin+Vector2(-107,height*.5+size*57)*zoom,size*zoom,false)
		lanes.append({"rig":rig,"origin":origin,"ball":Vector2.ZERO,"cup":Vector2.ZERO,
			"v":Vector2.ZERO,"buns":[],"power":0.0,"held_time":0.0,"aim":Vector2.RIGHT,
			"route":0,"trim":0.0,"sink":0.0,"plan":0,"react":0.0,"target":0.0,"age":0.0,
			"bump":0.0,"fast":0.0,"swat":0.0})
		_tee(i)
	status="MOST CUPS WINS    •    X   SWITCH RAIL    •    RELEASE IN GOLD"

func _tee(i:int):
	var c=lanes[i]
	var h=height
	var flip=scores[i]%10>=5
	var hole=scores[i]%5
	c.buns.clear()
	c.ball=Vector2(37,h*.5)
	c.cup=Vector2(408,h*.5)
	match hole:
		0:
			c.buns=[Vector2(216,h*.13),Vector2(265,h*.87)]
		1:
			c.buns=[Vector2(220,h*.5)]
		2:
			c.ball.y=h*.7
			c.cup=Vector2(384,h*.34)
			c.buns=[Vector2(220,h*.5),Vector2(175,h*.91)]
		3:
			c.ball.y=h*.34
			c.cup=Vector2(409,h*.34)
			c.buns=[Vector2(161,h*.27),Vector2(304,h*.29)]
		4:
			c.ball.y=h*.73
			c.cup=Vector2(365,h*.5)
			c.buns=[Vector2(144,h*.69),Vector2(275,h*.78)]
	if flip:
		c.ball.y=h-c.ball.y
		c.cup.y=h-c.cup.y
		for k in c.buns.size():
			c.buns[k]=Vector2(c.buns[k].x,h-c.buns[k].y)
	c.fast=0.0
	c.bump=0.0
	c.v=Vector2.ZERO
	_prepare(i)

func _mirror(c,route:int)->Vector2:
	return Vector2(c.cup.x,[c.cup.y,-c.cup.y,2*height-c.cup.y][route])

func _rail(c,route:int)->Vector2:
	var target=_mirror(c,route)
	if route==0:
		return target
	var dy=(0.0 if route==1 else height)-c.ball.y
	return c.ball.lerp(target,dy/(target.y-c.ball.y))

func _block(c,route:int)->bool:
	var via=_rail(c,route)
	for p in c.buns:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p,c.ball,via))<BUN+R:
			return true
		if route!=0 and p.distance_to(Geometry2D.get_closest_point_to_segment(p,via,c.cup))<BUN+R:
			return true
	return false

func _prepare(i:int):
	var c=lanes[i]
	c.route=0
	c.age=0.0
	c.trim=0.0
	c.power=0.0
	c.held_time=0.0
	c.aim=c.ball.direction_to(c.cup)
	# Computers read the same lanes, then pick an angle and release window.
	# Re-evaluate after misses. Imperfect timing applies to every shot.
	c.plan=0
	for r in [0,1,2]:
		if not _block(c,r):
			c.plan=r
			break
	if randf()<[.22,.09,.025][difficulty]:
		c.plan=randi_range(0,2)
	var dist=c.ball.distance_to(_mirror(c,c.plan))
	var error=[.20,.135,.086][difficulty]
	c.target=clampf((dist+42.0)/RANGE+randf_range(-error,error),.03,.97)
	c.react=randf_range(.42,.91)*[1.37,1.0,.74][difficulty]+[.55,.35,.0][difficulty]

func _stroke(i:int,dt:float):
	var c=lanes[i]
	c.age+=dt
	var down=held(i) or tap(i)
	if cpu(i):
		if c.age>c.react*.66:
			c.route=c.plan
		down=c.age>=c.react and c.power<c.target
	else:
		if tap(i,"x"):
			c.route=(c.route+1)%3
			c.trim=0.0
			sfx("snap",.46)
		c.trim=wrapf(c.trim+stick(i).x*dt*1.65,-PI,PI)
	c.aim=c.ball.direction_to(_mirror(c,c.route)).rotated(c.trim)
	if down:
		c.held_time+=dt
		c.power=1.0-absf(fmod(c.held_time/BUILD,2.0)-1.0)
	elif c.held_time>0:
		c.v=c.aim*sqrt(2*DRAG*maxf(14,RANGE*c.power))
		c.swat=.19
		c.held_time=0.0
		c.power=0.0
		sfx("flipper",.42 if cpu(i) else .81)

func _roll(i:int,dt:float):
	var c=lanes[i]
	# Fixed-step travel with constant rolling resistance and short substeps.
	# Bounce rails preserve speed. Buns and hard lip hits dissipate energy.
	var steps=maxi(1,ceili(c.v.length()*dt/4))
	var sub=dt/steps
	for k in steps:
		var next=c.v.move_toward(Vector2.ZERO,DRAG*sub)
		c.ball+=(c.v+next)*(.5*sub)
		c.v=next
		for axis in 2:
			var edge=WIDTH if axis==0 else height
			if c.ball[axis]<0 or c.ball[axis]>edge:
				c.ball[axis]=absf(c.ball[axis]) if c.ball[axis]<0 else 2*edge-c.ball[axis]
				c.v[axis]*=-1
				if c.v.length()>120:
					sfx("rail",.32)
		for p in c.buns:
			var delta=c.ball-p
			if delta.length_squared()<(BUN+R)*(BUN+R):
				var normal=delta.normalized()
				c.ball=p+normal*(BUN+R)
				# Some buns overlap the back rail. Resolve the intersection
				# along that rail so a glancing shot cannot wedge behind one.
				if c.ball.y<0 or c.ball.y>height:
					c.ball.y=clampf(c.ball.y,0,height)
					var dy=c.ball.y-p.y
					var residual=sqrt(maxf(0,(BUN+R)*(BUN+R)-dy*dy))
					c.ball.x=p.x+(-residual if delta.x<0 else residual)
					normal=p.direction_to(c.ball)
				if c.v.dot(normal)<0:
					c.v=c.v.bounce(normal)*.64
					c.bump=.25
					sfx("bounce",.51)
		if c.ball.distance_squared_to(c.cup)<=CUP*CUP:
			if c.v.length()<=LIP:
				c.sink=.54
				c.ball=c.cup
				c.v=Vector2.ZERO
				scores[i]+=1
				burst(c.origin+c.cup*zoom,GOLD,7)
				sfx("pickup",.9)
				return
			var normal=c.cup.direction_to(c.ball)
			c.ball=c.cup+normal*(CUP+1)
			c.v=c.v.bounce(normal)*.53
			c.fast=.82
			sfx("rim",.62)
	if c.v.length_squared()<1.0:
		c.v=Vector2.ZERO
		_prepare(i)

func step(dt):
	for i in n:
		var c=lanes[i]
		c.bump=maxf(0,c.bump-dt)
		c.fast=maxf(0,c.fast-dt)
		c.swat=maxf(0,c.swat-dt)
		if c.sink>0:
			c.sink=maxf(0,c.sink-dt)
			if c.sink==0:
				_tee(i)
		elif c.v!=Vector2.ZERO:
			_roll(i,dt)
		else:
			_stroke(i,dt)
		var pose="idle"
		if c.sink>0: pose="win"
		elif c.bump>0 or c.fast>0: pose="stumble"
		elif c.swat>0: pose="jump"
		elif c.held_time>0: pose="hold"
		c.rig.pose(pose,elapsed,1)
		c.rig.rotation=0 if reduced else .38*c.swat-.12*c.power
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"%d cups. The buns demand a recount."%scores.max())

func _guide(c):
	# Reflected dashes show where the ball would travel. Stop at bumpers.
	var a=c.ball
	var v=c.aim
	var d=c.ball.distance_to(_mirror(c,c.route))
	for k in range(1,1+ceili(d/14)):
		var b=a+v*14
		if b.y<0 or b.y>height:
			b.y=absf(b.y) if b.y<0 else 2*height-b.y
			v.y*=-1
		if b.x<0 or b.x>WIDTH or b.distance_to(c.cup)<CUP:
			break
		for p in c.buns:
			if b.distance_to(p)<BUN+R:
				word(b.x,b.y,"×",26,PINK,28,false,4)
				return
		var color=GOLD if k*14<RANGE*c.power else PAPER
		draw_circle(b,4,INK)
		draw_circle(b,2.5,color)
		a=b

func _draw():
	for i in lanes.size():
		var c=lanes[i]
		draw_set_transform(c.origin,0,Vector2.ONE*zoom)
		var h=height
		var tc=tint(i)
		tile(-151,-19,620,h+38,INK,tc,3,17,3)
		tile(-14,-14,WIDTH+28,h+28,VERGE,PAPER,3,10)
		tile(-9,-9,WIDTH+18,h+18,GREENS[scores[i]%3],Color.TRANSPARENT,0,6)
		for j in 6:
			draw_rect(Rect2(j*78, -8,39,h+16),Color("efffff20"))
		for j in 5:
			twinkle(Vector2(73+j*74,13 if j%2==0 else h-13),6,Color("feffefa5"))
		word(-107,-3,"P%d"%[i+1],23,tc,69,true)
		var distance=c.ball.distance_to(_mirror(c,c.route))
		var meter=h+7
		var good_from=clampf((distance-CUP)/RANGE,0,1)
		var good_to=clampf((distance-CUP+LIP*LIP/(2*DRAG))/RANGE,0,1)
		var label=NAMES[c.route]
		if c.sink>0: label="+1 CUP"
		elif c.fast>0: label="SOFTER!"
		elif c.v!=Vector2.ZERO: label="ROLL"
		elif is_zero_approx(c.trim) and _block(c,c.route): label="X  BANK"
		elif absf(c.trim)>.01: label="FREE"
		var cue=GOLD if c.sink>0 else PAPER
		if label=="SOFTER!" or label=="X  BANK": cue=PINK
		elif c.held_time>0 and c.power>=good_from and c.power<=good_to:
			cue=GOLD
			label="RELEASE"
		word(-107,h+2,label,21,cue,76,true)
		tile(-58,-6,28,meter+6,Color("373553"),tc,2,6)
		if c.sink==0 and c.v==Vector2.ZERO:
			draw_rect(Rect2(-55,-3+meter*(1-good_to),22,meter*(good_to-good_from)),GOLD)
			var y=-3+meter*(1-c.power)
			draw_line(Vector2(-60,y),Vector2(-28,y),INK,9)
			draw_line(Vector2(-60,y),Vector2(-28,y),PAPER,5)
			_guide(c)
		for p in c.buns:
			draw_texture_rect(bun_art,Rect2(p-Vector2(23,23),Vector2(46,46)),false)
		draw_texture_rect(cup_art,Rect2(c.cup-Vector2(34,49),Vector2(68,71)),false)
		if c.sink>0:
			word(c.cup.x-64,c.cup.y,"+1",30,GOLD,52,true,5)
			for j in 4:
				twinkle(c.cup+Vector2.from_angle(PI*.5*j+.64)*31,8,GOLD)
		else:
			if not reduced and c.v.length()>145:
				draw_line(c.ball,c.ball-c.v*.046,Color("fff6de99"),11,true)
			draw_circle(c.ball,R+2,INK)
			draw_circle(c.ball,R,PAPER)
			draw_circle(c.ball+Vector2(2,2),5,tc)
			draw_circle(c.ball-Vector2(3,3),3,Color.WHITE)
		draw_set_transform(Vector2.ZERO)
