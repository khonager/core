extends "res://core/arena.gd"
## A cabinet is always simulated at its full local size. Only the view scales.
const DIR="res://games/pinball/"
const GOLD=Color("ffd565")
const SKY=Color("70d5ff")
const ICE=Color("72fff1")
const BLADE=[Vector2(52,383),Vector2(204,383)]
const STOPS=[Vector2(61,186),Vector2(195,186),Vector2(128,259)]
const RAIL=[Vector2(53,386),Vector2(12,345),Vector2(12,79),Vector2(77,14),Vector2(179,14),Vector2(244,79),Vector2(244,345),Vector2(203,386)]
const R=14.0
const FREQ=.34
const ANGLE=.395
const SIDES=[1.0,-1.0]
class Machine:
	var pos=Vector2(128,330)
	var vel=Vector2.ZERO
	var timer=.15
	var in_play=false
	var wind=[0.0,0.0]
	var flaps=[0.0,0.0]
	var charge=0.0
	var direction=0
	var contacts=0
	var power=1
	var armed=0
	var credit=[false,false,false,false]
	var lamps=[0.0,0.0,0.0,0.0]
	var heat=0.0
	var since=0.0
	var impact=0.0
	var pos_start=Vector2.ZERO
	var stage=Vector2.ZERO
	var rig
	var next=0.0
	var plan=0
	var tilt_dir=0
	var trail:Array[Vector2]=[]
	var msg=""
	var banner=0.0
var machines:Array[Machine]=[]
var bonus=Vector2(128,94)
var unit:=1.0
var art={}
var seed_shift=0.0
var packed=false

static func info()->Dictionary:
	return {"id":"pinball","title":"Possessed Pinball","mode":"Free","min":2,"max":8,
		"duration":39,"metric":"POINTS","roles":["Medium"],"color":"68f6d7",
		"tagline":"A spirit took the flippers. It wants overtime.",
		"rules":["Tap X or A to launch on your table.","X flips left. A flips right. Hit ghosts!","Nudge sideways. A clean flip recharges."],
		"controls":["Nudge","Right flip","Left flip"],
		"assets":[DIR+"crypt.svg",DIR+"cabinet.svg",DIR+"bell.svg",DIR+"ghost.svg",DIR+"orb.svg",DIR+"blade.svg"],
		"prop":DIR+"ghost.svg"}

func begin():
	seed_shift=randf()*TAU
	packed=n>4
	unit=.602 if packed else 1.0
	picture(DIR+"crypt.svg",self,Vector2(640,360)).z_index=-2
	for file in meta_info.assets:
		art[file.get_file().get_basename()]=load(file)
	var cols=ceili(n*.5) if packed else n
	for i in n:
		var m=Machine.new()
		var span=minf(400,1244.0/cols)
		var row=i/cols
		var x=640+span*(i%cols-(mini(n-row*cols,cols)-1)*.5)
		m.pos_start=Vector2(x-145,112+300*row)
		m.stage=m.pos_start+Vector2(9,8) if packed else Vector2(x-128,240)
		var spot=m.pos_start+Vector2(225,150) if packed else Vector2(x,231)
		m.rig=actor(i,self,spot,.75 if packed else .92,false)
		machines.append(m)
	status="TAP  X  OR  A  TO LAUNCH     •     GHOST +3     •     BELLS +1"

func _sound(i:int,id:String):
	sfx(id,.24 if cpu(i) else .78)

func _fling(i:int,m:Machine,dir:float):
	m.in_play=true
	m.pos=Vector2(128,330)
	m.vel=Vector2(dir*101+36*sin(elapsed*6+seed_shift),-846)
	m.since=0
	m.contacts=0
	m.power=1
	m.credit.fill(true)
	m.trail.clear()
	m.banner=0
	_sound(i,"launch")

func _drain(i:int,m:Machine):
	m.in_play=false
	m.timer=.64
	m.vel=Vector2.ZERO
	m.banner=.58
	m.msg="DRAIN!"
	m.trail.clear()
	_sound(i,"groan")

func _bounce(m:Machine,a:Vector2,b:Vector2,rad:float,motion:Vector2,elastic:float)->bool:
	var nearest=Geometry2D.get_closest_point_to_segment(m.pos,a,b)
	var delta=m.pos-nearest
	if delta.length_squared()>rad*rad:
		return false
	var normal=delta.normalized() if delta.length_squared()>.00001 else Vector2.UP
	m.pos=nearest+normal*(rad+.06)
	var closing=(m.vel-motion).dot(normal)
	if closing>=0:
		return false
	m.vel-=normal*closing*(1.0+elastic)
	return true

func _hit(m:Machine,i:int,b:int,p:Vector2):
	var d=m.pos-p
	var rad=R+(34.0 if b==3 else 25.0)
	if d.length_squared()>=rad*rad:
		return
	var outward=d.normalized() if d.length_squared()>.0001 else Vector2.DOWN
	m.pos=p+outward*(rad+.05)
	if m.vel.dot(outward)>0:
		return
	m.vel=m.vel.bounce(outward)*.84+outward*215
	m.vel=m.vel.limit_length(891)
	if not m.credit[b]:
		return
	m.credit[b]=false
	m.lamps[b]=.27
	var earned=(3 if b==3 else 1)*m.power
	scores[i]+=earned
	m.heat=.3
	m.msg="+%d"%earned
	m.banner=.49
	_sound(i,"combo" if b==3 else "bumper")
	burst(m.stage+p*unit,ICE if b==3 else GOLD,6)

func _substep(m:Machine,i:int,h:float):
	m.vel.y+=1070*h
	m.pos+=m.vel*h
	for j in RAIL.size()-1:
		_bounce(m,RAIL[j],RAIL[j+1],R,Vector2.ZERO,.91)
	for b in 4:
		_hit(m,i,b,bonus if b==3 else STOPS[b])
	for j in 2:
		var prior=m.flaps[j]
		m.wind[j]=maxf(0,m.wind[j]-h)
		var active=m.wind[j]>.17
		m.flaps[j]=move_toward(prior,1 if active else 0,h*(13.4 if active else 8.7))
		var alpha=ANGLE-m.flaps[j]*1.03
		var blade=Vector2(cos(alpha)*SIDES[j],sin(alpha))
		var radial=clampf((m.pos-BLADE[j]).dot(blade),0,60)
		var motion=Vector2(sin(alpha)*SIDES[j],-cos(alpha))*(m.flaps[j]-prior)*1.03/h*radial
		if _bounce(m,BLADE[j],BLADE[j]+60*blade,R+9,motion,.65):
			if active and m.pos.y<BLADE[j].y+30 and m.impact<=0:
				m.contacts+=1
				m.power=mini(3,1+m.contacts/3)
				m.since=0
				m.credit.fill(true)
				m.vel.y=-clampf(absf(m.vel.y)+380,745,987)
				m.vel.x=clampf(m.vel.x*.48+SIDES[j]*(280-7*radial),-467,467)
				m.impact=.13
				_sound(i,"flipper")
	m.vel=m.vel.limit_length(1060)

func _update(m:Machine,i:int,dt:float):
	m.timer=maxf(0,m.timer-dt)
	m.charge=maxf(0,m.charge-dt)
	m.impact=maxf(0,m.impact-dt)
	m.banner=maxf(0,m.banner-dt)
	m.heat=maxf(0,m.heat-dt)
	for j in 4:
		m.lamps[j]=maxf(0,m.lamps[j]-dt)
	var side=int(signf(stick(i).x)) if absf(stick(i).x)>.55 else 0
	var commands=[tap(i,"x"),tap(i,"a")]
	if cpu(i):
		m.next-=dt
		if m.next<=0:
			m.next=randf_range(.65,1.25)*[.20,.122,.074][difficulty]
			if not m.in_play:
				if m.timer<=0 and randf()<.38:
					commands[randi()%2]=true
			elif m.vel.y>0 and m.pos.y>270:
				var prediction=m.pos.x+.048*m.vel.x
				if absf(prediction-128)<40 and m.charge<=0 and randf()<.23+.21*difficulty:
					side=-1 if prediction<128 else 1
				if m.pos.y>301+difficulty*6 and randf()<.59+.17*difficulty:
					commands[int(prediction>128)]=true
	if not m.in_play:
		m.wind.fill(0.0)
		m.flaps.fill(0.0)
		m.rig.pose("lose" if m.timer>.1 else "idle",elapsed)
		if m.timer<=0 and (commands[0] or commands[1]):
			_fling(i,m,1 if commands[0] else -1)
		return
	for j in 2:
		if commands[j] and m.wind[j]<=.001:
			m.wind[j]=FREQ
			if not cpu(i):
				sfx("flipper",.35)
	if side!=0 and side!=m.direction and m.charge<=0:
		m.vel+=Vector2(side*285,-52)
		m.charge=1.10
		_sound(i,"zip")
	m.direction=side
	m.since+=dt
	if not reduced:
		m.trail.push_front(m.pos)
		if m.trail.size()>6:
			m.trail.pop_back()
	for j in 4:
		_substep(m,i,dt*.25)
	m.rig.pose("win" if m.heat>0 else ("hold" if m.pos.y>285 else "idle"),elapsed,-1 if m.pos.x<128 else 1)
	if m.pos.y>467 or m.since>9:
		_drain(i,m)

func step(dt:float):
	bonus.x=128+51*sin(seed_shift+elapsed*1.87)
	for i in n:
		_update(machines[i],i,dt)
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"The ghost has requested a transfer." if scores.max()>0 else "No launches. Excellent funeral.")

func _sprite(key:String,at:Vector2,width:float,rot:float=0,col:Color=Color.WHITE):
	var tex=art[key]
	var k=width/tex.get_width()
	draw_set_transform(at,rot,Vector2.ONE*k)
	draw_texture(tex,-tex.get_size()*.5,col)
	draw_set_transform(Vector2.ZERO)

func _draw():
	for i in n:
		var m=machines[i]
		var c=hue(i)
		var spot=m.pos_start
		var x=spot.x+(225 if packed else 145)
		var y=spot.y
		tile(spot.x,y,290,289 if packed else 592,Color("20152ff0"),c,4,18,5)
		if packed:
			tile(x-43,y+12,86,35,c,INK,2,11)
			word(x,y+29,"P%d"%(i+1),26,INK,72,true)
			word(x,y+179,"x%d"%m.power,33,GOLD,94,true)
		else:
			tile(spot.x+16,y+20,72,43,c,INK,3,11)
			word(spot.x+52,y+41,"P%d"%(i+1),30,INK,63,true)
			word(spot.x+239,y+42,"x%d"%m.power,34,GOLD,73,true)
		_sprite("cabinet",m.stage+Vector2(128,226)*unit,256*unit)
		for j in 4:
			var at=m.stage+(bonus if j==3 else STOPS[j])*unit
			var on=m.credit[j] or not m.in_play
			var size=77 if j==3 else 56
			if m.lamps[j]>0 and not reduced:
				size+=int(m.lamps[j]*39)
			draw_circle(at,unit*size*.63,Color(ICE if j==3 else GOLD,.21 if on else .04))
			_sprite("ghost" if j==3 else "bell",at,unit*size,0,Color.WHITE if on else Color("867795"))
		for j in 2:
			var angle=ANGLE-m.flaps[j]*1.03
			var tip=BLADE[j]+Vector2(cos(angle)*SIDES[j],sin(angle))*29
			_sprite("blade",m.stage+tip*unit,84*unit,angle if j==0 else PI-angle,SKY if j==0 else LIME)
			var p=m.stage+Vector2(44 if j==0 else 212,420)*unit
			word(p.x,p.y,"X" if j==0 else "A",21 if packed else 26,SKY if j==0 else LIME,37,true,4)
		if m.in_play:
			for j in m.trail.size():
				draw_circle(m.stage+m.trail[j]*unit,unit*(12-j),Color(PAPER,.25-.036*j))
			_sprite("orb",m.stage+m.pos*unit,36*unit)
		else:
			var p=m.stage+Vector2(128,315)*unit
			tile(p.x-68,p.y-19,136,38,INK,c,2,13)
			word(p.x,p.y,"TAP X OR A" if m.timer<=.10 else "OOPS!",22,c,122,true)
		var hint=Vector2(x,y+229) if packed else Vector2(x-94,y+106)
		var message=m.msg if m.banner>0 else ("NUDGE" if m.charge<=0 else "WAIT")
		var color=GOLD if m.banner>0 else (ICE if m.charge<=0 else LILAC)
		word(hint.x,hint.y,message,30 if m.banner>0 else 19,color,97,true,4)
		var at=Vector2(x,y+259) if packed else Vector2(x+94,y+110)
		tile(at.x-36,at.y-5,72,10,INK)
		tile(at.x-35,at.y-4,maxf(1,70*(1-m.charge/1.1)),8,color)
