extends "res://core/arena.gd"

const HEARTS=6
const ROAD=643.0
const CENTERS=[212.0,640.0,1068.0]
const MINT=Color("69ffd7")
const SALMON=Color("ff5667")
const GOLD=Color("ffdc60")
const WARNING=1.09
const RECOVERY=2.24
const LABELS=["SUSHI","DONUT","CAT"]
var city=HEARTS
var monster=HEARTS
var giant:Node2D
var tail:Sprite2D
var giant_tag:Node2D
var buildings=[]
var pads=[]
var crew=[]
var solo_x=640.0
var zone=1
var target=-1
var charge=0.0
var reload_time=0.0
const PULSE_DELAY=.64
var roar_time=0.0
var roar_request=0.0
var wave=-1.0
var origin=0.0
var attack_block=-1
var blast=0.0
var air_at_contact=0.0
const WAVE_SIDES=[-1,1]
const TAG_OFFSETS=[0,-47,47,-94,94]
var tag_spots:=PackedVector2Array()
var last_pad=-1
var last_hit=false
var facing=1.0
var plan=1
var aim_x=640.0
var feint=false
var delay=0.0
var turn_count=0
var lead=-1
var intent_age=0.0
var buffered=0.0

static func info() -> Dictionary:
	return {
		"id":"kaiju","title":"Tiny Kaiju","mode":"Solo","min":4,"max":8,
		"duration":42,"tagline":"Half zipper. Half lizard. All deductible.",
		"rules":["Giant! Stomp a block. Roar to trip crew.",
			"Crew! Jump waves. Run to the gold pad.",
			"Hold block there to bounce it back."],
		"controls":["Move","Stomp / Jump","Roar / Block"],
		"roles":["Crew","Kaiju"],"metric":"HITS",
		"prop":"res://games/kaiju/badge.svg",
		"assets":["res://games/kaiju/bg.svg","res://games/kaiju/sushi.svg",
			"res://games/kaiju/donut.svg","res://games/kaiju/cat.svg",
			"res://games/kaiju/pad.svg","res://games/kaiju/tail.svg","res://games/kaiju/badge.svg"],
		"color":"ff9273"
	}

func begin():
	tag_spots.resize(n)
	var art=info().assets
	picture(art[0],self,Vector2(640,360)).z_index=-10
	for k in 3:
		var store=picture(art[k+1],self,Vector2(CENTERS[k],412),.95)
		store.z_index=-5
		buildings.append(store)
		for j in 2:
			var pad=picture(art[4],self,Vector2(CENTERS[k]+(j*2-1)*90,661))
			pad.z_index=-2
			pads.append(pad)
	tail=picture(art[5],self,Vector2(490,309))
	tail.z_index=-7
	giant=actor(solo,self,Vector2(solo_x,431),2.1,false)
	giant.z_index=-6
	giant_tag=tag(solo,self,Vector2(solo_x+108,204))
	var street=StaticBody2D.new()
	add_child(street)
	_box(street,Vector2(640,ROAD+20),Vector2(1400,40))
	var j=0
	for i in n:
		if i==solo:
			crew.append({})
			continue
		var b=CharacterBody2D.new()
		b.collision_layer=2
		b.collision_mask=1
		b.position=Vector2(146+j*988.0/(n-2),ROAD)
		_box(b,Vector2(0,-29),Vector2(38,58))
		add_child(b)
		var size=.91 if n<6 else .76
		var rig=actor(i,b,Vector2.ZERO,size,false)
		var mark=tag(i,b,Vector2(0,-130*size))
		mark.scale=Vector2.ONE*.91
		crew.append({"body":b,"rig":rig,"marker":mark,"home":b.position.x,"stun":0.0,
			"jump":0.0,"press":0.0,"wait":0.0,"move":0.0,"side":1.0,"immune":0.0})
		j+=1
	_refresh()

func _box(body:PhysicsBody2D,p:Vector2,size:Vector2):
	var c=CollisionShape2D.new()
	c.position=p
	c.shape=RectangleShape2D.new()
	c.shape.size=size
	body.add_child(c)

func district(x:float) -> int:
	return clampi(roundi((x-212)/428),0,2)

func _bot_giant(dt):
	# Look for a district whose two switches are poorly covered. The actual
	# contact is drawn only once the foot goes up.
	delay-=dt
	if delay<=0 and target<0:
		var best=-INF
		for k in 3:
			var gap=1280.0
			for i in n:
				if i!=solo:
					gap=minf(gap,absf(crew[i].body.position.x-CENTERS[k]))
			var rank=gap+randf_range(0,185-45*difficulty)
			if k==zone and turn_count>0:
				rank-=116
			if rank>best:
				best=rank
				plan=k
		var west=1280.0
		var east=1280.0
		for i in n:
			if i==solo:
				continue
			var x=crew[i].body.position.x
			west=minf(west,absf(x-CENTERS[plan]+90))
			east=minf(east,absf(x-CENTERS[plan]-90))
		aim_x=CENTERS[plan]+(-85 if west>east else 85)
		feint=randf()<.24+.24*difficulty
		delay=4.2
	var goal=aim_x
	var go=clampf((goal-solo_x)/42,-1,1)
	var roar=roar_time<=0 and ((not feint and reload_time<.10) or (feint and target>=0 and charge<.89))
	return [go,absf(goal-solo_x)<69 and intent_age>.28-.07*difficulty,roar]

func _giant_step(dt:float):
	reload_time=maxf(0,reload_time-dt)
	roar_time=maxf(0,roar_time-dt)
	roar_request=maxf(0,roar_request-dt)
	blast=maxf(0,blast-dt)
	buffered=maxf(0,buffered-dt)
	var move=stick(solo).x
	var attack=held(solo)
	var shout=tap(solo,"x") or held(solo,"x")
	if cpu(solo):
		var decision=_bot_giant(dt)
		move=decision[0]
		attack=decision[1]
		shout=decision[2]
	elif tap(solo):
		buffered=.21
	if shout:
		roar_request=.18
	if roar_request>0 and roar_time<=0:
		roar_request=0
		origin=solo_x
		wave=0.0
		roar_time=3.0
		sfx("roar")
	if wave>=0:
		wave+=dt
		if wave>2.12:
			wave=-1
	if target>=0:
		# The boot commits to its district, but the giant can lean into the next move.
		charge=maxf(0,charge-dt)
		solo_x=clampf(solo_x+move*dt*144,maxf(136,CENTERS[zone]-214),minf(1144,CENTERS[zone]+214))
		return
	if absf(move)>.13:
		facing=signf(move)
	solo_x=clampf(solo_x+move*362*dt,136,1144)
	var selected=district(solo_x)
	if zone!=selected:
		intent_age=0
	zone=selected
	intent_age+=dt
	if (attack or buffered>0) and reload_time<=0:
		target=zone*2+(1 if solo_x>=CENTERS[zone] else 0)
		# Keep one CPU on call. Their neighbours are still responsible for
		# other districts, and a local player can always beat them to it.
		lead=-1
		var distance=INF
		for j in n:
			if j==solo or not cpu(j) or crew[j].stun>0:
				continue
			var d=absf(crew[j].body.position.x-pads[target].position.x)
			if d<distance:
				distance=d
				lead=j
		charge=WARNING
		buffered=0
		for i in n:
			if i!=solo and cpu(i):
				crew[i].wait=randf_range(.39,.75)-difficulty*.077
		sfx("alarm",.6)
		turn_count+=1

func _robot(i,dt):
	var c=crew[i]
	var p=c.body.position
	c.wait-=dt
	var jump=false
	var press=false
	if c.wait<=0:
		var goal=c.home
		c.wait=randf_range(.12,.22)-difficulty*.036
		if target>=0 and i==lead:
			goal=pads[target].position.x
			press=absf(goal-p.x)<65 and charge<.43+difficulty*.053
		c.move=clampf((goal-p.x)/34,-1,1) if absf(p.x-goal)>14 else 0
		if wave>.42:
			var gap=absf(p.x-origin)-wave_radius()
			jump=gap>=0 and gap<110+difficulty*22 and randf()<.39+difficulty*.19
	return [c.move,jump,press]

func wave_radius():
	return maxf(0,wave-PULSE_DELAY)*658

func _defender(i:int,dt:float):
	var c=crew[i]
	var b=c.body
	for k in ["jump","press","stun","immune"]:
		c[k]=maxf(0,c[k]-dt)
	var move=stick(i).x
	var jump=tap(i)
	var block=tap(i,"x")
	if cpu(i):
		var command=_robot(i,dt)
		move=command[0]
		jump=command[1]
		block=command[2]
	if jump:
		c.jump=.14
	if block or (not cpu(i) and held(i,"x")):
		c.press=.20
	if c.stun<=0:
		if c.jump>0 and (b.is_on_floor() or b.position.y>=ROAD):
			c.jump=0
			b.velocity.y=-550
			sfx("jump",.47)
		if absf(move)>.15:
			c.side=signf(move)
		var speed=375 if not cpu(i) else 278+difficulty*32
		var push=0.0
		for j in n:
			if j==i or j==solo:
				continue
			var d=b.position-crew[j].body.position
			if absf(d.x)<72 and absf(d.y)<75:
				push+=signf(d.x)*(72-absf(d.x))*2.2
		b.velocity.x=move_toward(b.velocity.x,move*speed+clampf(push,-90,90),dt*3250)
	else:
		b.velocity.x=move_toward(b.velocity.x,0,dt*377)
	b.velocity.y+=dt*1660
	b.move_and_slide()
	b.position.x=clampf(b.position.x,45,1235)
	if wave>=PULSE_DELAY and c.immune<=0 and absf(absf(b.position.x-origin)-wave_radius())<32 and b.position.y>ROAD-41:
		c.stun=.96
		c.immune=1.1
		b.velocity=Vector2(275 if b.position.x>=origin else -275,-298)
		burst(b.position,GOLD,5)
		sfx("hit",.45)
	var state="move" if absf(b.velocity.x)>62 else "idle"
	if c.stun>0:
		state="stumble"
	elif not b.is_on_floor():
		state="jump"
	elif c.press>0:
		state="hold"
	c.rig.pose(state,elapsed,c.side)
	c.marker.position.y=-130*c.rig.scale.y

func _resolve():
	var nearest=INF
	var saver=-1
	for i in n:
		if i==solo:
			continue
		var c=crew[i]
		var distance=absf(c.body.position.x-pads[target].position.x)
		if c.press>0 and c.stun<=0 and c.body.is_on_floor() and charge<=.52 and distance<74 and distance<nearest:
			nearest=distance
			saver=i
	if saver<0 and charge>0:
		return
	last_hit=saver<0
	last_pad=target
	attack_block=zone
	var pos=pads[target].position
	if last_hit:
		city-=1
		scores[solo]+=1
		sfx("crack")
		popup(Vector2(CENTERS[zone],284),["OOPS!","STOMP!","CRUNCH!"].pick_random(),SALMON)
		burst(Vector2(CENTERS[zone],442),GOLD,20)
	else:
		monster-=1
		scores[saver]+=1
		sfx("shield")
		popup(Vector2(pos.x,361),"P%d BLOCK!"%(saver+1),MINT)
		burst(pos-Vector2(0,28),MINT,15)
	air_at_contact=giant.position.y-431
	blast=.64
	target=-1
	reload_time=RECOVERY
	delay=0.0

func _refresh():
	for j in pads.size():
		var active=j==target
		var hover=zone*2+(1 if solo_x>=CENTERS[zone] else 0)
		pads[j].modulate=GOLD if active else (Color("ff9996") if j==hover and target<0 else Color("94a7ba"))
		pads[j].scale.y=.72 if active else 1.0
	status="P%d KAIJU    •    %s"%[solo+1,LABELS[zone]]
	if target>=0:
		status+="    •    BLOCK ON GOLD!"
	elif wave>=0 and wave<1.6:
		status+="    •    JUMP THE WAVE!"
	else:
		status+="    •    ROAR "+("READY" if roar_time<=0 else "%ds"%ceili(roar_time))

func step(dt:float):
	_giant_step(dt)
	for i in n:
		if i!=solo:
			_defender(i,dt)
	if target>=0:
		_resolve()
	_spread_badges()
	var state="move" if absf(solo_x-giant.position.x)>1 else "idle"
	if wave>=0 and wave<.36:
		state="win"
	if charge>0 and target>=0:
		state="jump"
	if blast>0:
		state="win" if last_hit else "stumble"
	# Resolve on the original contact tick. A block can happen midair,
	# so take off from the actual pose and rebound instead of snapping.
	var lift=0.0
	var age=.64-blast
	var hit=0.0
	if not reduced:
		if target>=0:
			lift=-36*sin(PI*charge/WARNING)
		elif blast>0:
			var settle=1.0-smoothstep(.04,.52,age)
			if last_hit:
				hit=sin(age*18)*settle
				lift=17*hit+air_at_contact*settle
			else:
				lift=air_at_contact*settle-26*sin(PI*smoothstep(0,.47,age))
		giant.scale=Vector2(2.1+.11*hit,2.1-.13*hit)
	giant.position=Vector2(solo_x,431+lift)
	giant.pose(state,elapsed,facing)
	giant_tag.position=Vector2(solo_x+108,204+lift*.35)
	tail.position=giant.position+Vector2(-facing*136,-38)
	tail.flip_h=facing<0
	tail.rotation=0 if reduced else .09*sin(elapsed*5)
	for k in 3:
		if reduced:
			continue
		var force=hit if k==attack_block else 0.0
		buildings[k].position.y=412+13*force
		buildings[k].scale=Vector2(.95+.051*force,.95-.109*force)
	_refresh()
	if city<=0:
		finish([solo],"P%d flattened the %s district!"%[solo+1,LABELS[zone].to_lower()])
	elif monster<=0 or left<=0:
		var winners=range(n).filter(func(i): return i!=solo)
		finish(winners if turn_count else [],"City saved with %d HP left!"%city if turn_count else "Kaiju slept through the alarm.")

func _spread_badges():
	var count=0
	for i in n:
		if i==solo:
			continue
		var mark=crew[i].marker
		var x=crew[i].body.position.x
		var y=crew[i].body.position.y+mark.position.y
		var best=INF
		for offset in TAG_OFFSETS:
			var pos=Vector2(x+offset,y)
			if pos.x<31 or pos.x>1249:
				continue
			var cost=absf(offset)
			for j in count:
				var prev=tag_spots[j]
				if absf(prev.x-pos.x)<44 and absf(prev.y-pos.y)<37:
					cost+=200
			if cost<best:
				best=cost
				mark.position.x=offset
		tag_spots[count]=Vector2(x+mark.position.x,y)
		count+=1

func _meter(x,name,hp,col):
	tile(x,106,267,46,INK,col,3,12)
	word(x+52,129,name,21,col,88,true)
	for j in HEARTS:
		tile(x+104+25*j,118,20,22,col if j<hp else Color("4a364b"),col,1,4)

func _draw():
	if not giant:
		return
	_meter(22,"CITY",city,MINT)
	_meter(991,"KAIJU",monster,SALMON)
	for k in 3:
		var x=CENTERS[k]
		var focus=k==zone
		var color=SALMON if focus else Color("7c7b9b")
		if focus and target>=0:
			draw_rect(Rect2(x-182,518,364,158),Color("ff432a52"))
			var tx=pads[target].position.x
			for j in 4:
				draw_line(Vector2(tx-59+39*j,612),Vector2(tx-65+39*j,664),Color("fbd94a44"),25)
			var cue=MINT if charge<=.52 else GOLD
			draw_arc(Vector2(tx,631),76,-PI*.5,TAU*charge/WARNING-PI*.5,40,INK,12,true)
			draw_arc(Vector2(tx,631),76,-PI*.5,TAU*charge/WARNING-PI*.5,40,cue,7,true)
			tile(tx-41,324,82,43,INK,cue,3,14)
			word(tx,345,"X",30,cue,64,true)
			poly([tx-13,369,tx,388,tx+13,369],cue)
			# The pad and its overhead sign are separated by a busy street.
			# Keep the landing brackets visible even in a crowd.
			for side in WAVE_SIDES:
				var p=Vector2(tx+side*72,678)
				draw_line(p,p+Vector2(0,-29),cue,6)
				draw_line(p,p-Vector2(side*31,0),cue,6)
		tile(x-76,459,152,37,INK,color,3,10)
		word(x,478,LABELS[k],21,PAPER,130,true)
		if focus:
			var ratio=1-reload_time/RECOVERY
			draw_line(Vector2(x-68,493),Vector2(x-68+136*ratio,493),GOLD,4,true)
	for i in n:
		if i!=solo:
			var b=crew[i].body
			draw_set_transform(Vector2(b.position.x,ROAD),0,Vector2(1,.23))
			draw_circle(Vector2.ZERO,39,Color("14172e94"))
			draw_arc(Vector2.ZERO,39,0,TAU,32,tint(i),6,true)
			draw_set_transform(Vector2.ZERO)
	if wave>=0:
		if wave<PULSE_DELAY:
			label_at(Vector2(origin,412),"JUMP!",25,GOLD,7)
			var radius=30+88*(wave/PULSE_DELAY)
			draw_arc(Vector2(origin,630),radius,PI,TAU,32,SALMON,6,true)
		for s in WAVE_SIDES:
			if s==1 and wave<PULSE_DELAY:
				continue
			var x=origin+s*wave_radius()
			if x< -40 or x>1320:
				continue
			if wave>PULSE_DELAY and not reduced:
				var edge=Vector2(x-12*s,627)
				var tail_len=minf(66,wave_radius())
				draw_line(edge,edge-Vector2(tail_len*s,0),SALMON,8,true)
				draw_line(edge-Vector2(0,12),edge-Vector2(.72*tail_len*s,12),GOLD,4,true)
			poly([x-36,635,x-28,616,x-16,623,x-6,588,x+12,614,x+26,610,x+33,635],SALMON)
			poly([x-21,635,x-1,611,x+8,626,x+14,623,x+23,635],GOLD)
	if blast>0:
		var age=.64-blast
		var fade=smoothstep(0,.42,blast)
		if last_hit:
			var center=Vector2(CENTERS[attack_block],492)
			for side in WAVE_SIDES:
				var offset=0.0 if reduced else 38*smoothstep(0,.43,age)
				var start=center+Vector2(side*(113+offset),-36)
				draw_line(start,start+Vector2(40*side,-37),Color(SALMON,fade),9,true)
				draw_line(start+Vector2(3*side,22),start+Vector2(49*side,12),Color(GOLD,fade),7,true)
		else:
			var center=Vector2(pads[last_pad].position.x,530)
			var radius=151 if reduced else 105+68*smoothstep(0,.39,age)
			draw_arc(center,radius,PI,TAU,40,Color(INK,fade),12,true)
			draw_arc(center,radius,PI,TAU,40,Color(MINT,fade),7,true)
			draw_arc(center,radius-17,PI+.26,TAU-.26,36,Color(PAPER,fade),3,true)
