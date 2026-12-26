extends "res://core/arena.gd"

const Impact=preload("res://games/office/impact.gd")
const FLOOR_Y=574.0
const GOLD=Color("ffde54")
const CHAIR_SPEED=324.0
const APPROVALS=["GRANTED!","SEE YA!","OOO!","FINALLY!"]
const REJECTIONS=["DENIED!","REPLY ALL!","MONDAY!","REVIEWED!"]

var tray:Sprite2D
var counter:=1.0
var staff:Array[CharacterBody2D]=[]
var employees:Array[Dictionary]=[]
var chairs:Array[RigidBody2D]=[]
var forms:Array[Dictionary]=[]
var hits:Array=[]
# One layer above bodies and below the forms and player tags. Keep contact
# marks in world space so they stay behind as the victim sails away.
var impacts:=Node2D.new()
var stamp:=PackedVector2Array([
	Vector2(-42,-9),Vector2(-16,-13),Vector2(-20,-38),Vector2(-3,-19),
	Vector2(10,-43),Vector2(12,-16),Vector2(42,-21),Vector2(20,-3),
	Vector2(45,11),Vector2(16,12),Vector2(17,37),Vector2(0,20),
	Vector2(-15,41),Vector2(-14,12),Vector2(-42,23),Vector2(-20,1)])
const WIND_TIME=[.23,.14,.065]
const CHAIR_STREAKS=[-23,0,23]
const SWEEP=Color("ffef92")
const TAG_OFFSETS=[0,-54,54,-108,108,162,-162]
var tag_spots:=PackedVector2Array()
var overtime:=false
var filed:=0
var tray_delay:=0.0
const STARTER_GUARD=1.12

static func info() -> Dictionary:
	return {
		"id":"office","title":"Office Mayhem","mode":"Free","min":2,"max":8,
		"duration":40,"tagline":"Paid leave. Unpaid consequences.",
		"rules":["Grab a PTO form. Reach the lit tray.",
			"Swat rivals to steal their paperwork.",
			"Jump chairs. Gold forms score twice!"],
		"controls":["Run","Jump","Swat"],
		"roles":["Employee"],"metric":"POINTS",
		"assets":["res://games/office/bg.svg","res://games/office/foreground.svg",
			"res://games/office/tray.svg","res://games/office/form.svg",
			"res://games/office/staple.svg","res://games/office/chair.svg","res://games/office/priority.svg","res://games/office/file_arrow.svg"],
		"color":"ffb757"
	}

func _box(body:PhysicsBody2D,at:Vector2,size:Vector2):
	var shape=CollisionShape2D.new()
	shape.position=at
	shape.shape=RectangleShape2D.new()
	shape.shape.size=size
	body.add_child(shape)

func begin() -> void:
	var art=info().assets
	picture(art[0],self,Vector2(640,360)).z_index=-8
	picture(art[1],self,Vector2(640,360)).z_index=38
	# Mirror the opening tray, airborne paperwork and chair together so the
	# same seat does not get the unobstructed approach every round.
	counter=1 if randf()<.5 else -1
	tray=picture(art[2],self,Vector2(640+506*counter,530))
	tray.z_index=-4
	var room=StaticBody2D.new()
	add_child(room)
	_box(room,Vector2(640,FLOOR_Y+20),Vector2(1280,40))
	_box(room,Vector2(6,345),Vector2(40,650))
	_box(room,Vector2(1274,345),Vector2(40,650))
	var size=1.55 if n<=4 else (1.31 if n<7 else 1.14)
	for i in n:
		var b=CharacterBody2D.new()
		b.collision_layer=2
		b.collision_mask=1
		b.position=Vector2(190+900.0*i/(n-1),FLOOR_Y)
		_box(b,Vector2(0,-45),Vector2(48,90))
		add_child(b)
		staff.append(b)
		var pivot=Node2D.new()
		b.add_child(pivot)
		pivot.position=Vector2(0,-55*size)
		var rig=actor(i,pivot,-pivot.position,size,false)
		var item=picture(art[4],b,Vector2.ZERO,1.08)
		item.visible=false
		var badge=tag(i,b,Vector2(0,-131*size))
		employees.append({"pivot":pivot,"rig":rig,"badge":badge,"weapon":item,
			"stun":0.0,"guard":0.0,"cool":0.0,"swing":0.0,"buffer":0.0,"think":i*.021,
			"contact":Vector2.ZERO,"kickback":0.0,"landing":0.0,"move":0.0,"windup":0.0,"request":0.0,"face":1.0 if b.position.x<640 else -1.0,"impact":Impact.new(rig,pivot)})
	# Separate the first drops so a full couch can split into two contests.
	for k in (2 if n>=4 else 1):
		var lane=0 if n<4 else (1 if k==0 else -1)
		var form=picture(art[3],self,Vector2(640+lane*226*counter,248))
		form.z_index=22
		var seal=picture(art[6],form,Vector2(11,-27))
		seal.visible=false
		var hint=picture(art[7],self,Vector2.ZERO)
		hint.z_index=25
		hint.visible=false
		forms.append({"hint":hint,"pic":form,"seal":seal,"priority":false,"owner":-1,"delay":0.0,"v":Vector2(counter*(-55 if k==0 else 96),150)})
	_add_chair(640-345*counter,counter)
	if n>4:
		_add_chair(640+256*counter,-counter)
	tag_spots.resize(n)
	impacts.z_index=18
	add_child(impacts)
	impacts.draw.connect(_draw_impacts)
	_update_status()

func _add_chair(x:float,direction:float):
	var chair=RigidBody2D.new()
	chair.collision_layer=4
	chair.collision_mask=4
	chair.gravity_scale=0
	chair.lock_rotation=true
	chair.can_sleep=false
	chair.linear_damp_mode=RigidBody2D.DAMP_MODE_REPLACE
	chair.linear_damp=0
	chair.physics_material_override=PhysicsMaterial.new()
	chair.physics_material_override.bounce=1.0
	chair.physics_material_override.friction=0.0
	chair.position=Vector2(x,FLOOR_Y-54)
	chair.linear_velocity=Vector2(direction*CHAIR_SPEED,0)
	chair.z_index=10
	_box(chair,Vector2.ZERO,Vector2(87,87))
	add_child(chair)
	picture(info().assets[5],chair,Vector2.ZERO,.86)
	chairs.append(chair)

func _carrying(i:int) -> int:
	for k in forms.size():
		if forms[k].owner==i:
			return k
	return -1

func _update_status():
	var direction="RIGHT" if counter>0 else "LEFT"
	var urgent=forms.any(func(f): return f.priority)
	status=("OVERTIME    •    " if overtime else "")+"FILE  "+direction+("    •    GOLD  ×2" if urgent else "")

func _bot(i:int) -> Vector3:
	var at=staff[i].position
	var c=employees[i]
	var carrying=_carrying(i)>=0
	var target=tray.position
	if not carrying:
		var best=INF
		for f in forms:
			var dest=f.pic.position
			if f.owner>=0:
				dest=staff[f.owner].position
				dest.x+=counter*(36+difficulty*25)
			var cost=absf(dest.x-at.x)-(.0 if not f.priority else 61.0)
			if forms.size()>1 and f==forms[i%2]:
				cost-=316
			if cost<best:
				best=cost
				target=dest
	var run=signf(target.x-at.x) if absf(target.x-at.x)>12 else 0.0
	var hit=false
	var jump=false
	for j in n:
		if i==j:
			continue
		var d=staff[j].position-at
		var in_front=d.x*run>=-10
		if in_front and absf(d.x)<(74+19*difficulty) and absf(d.y)<98:
			if carrying and c.cool>.1:
				jump=true
			elif (carrying or _carrying(j)>=0 or absf(target.x-at.x)<102) and employees[j].guard<=0:
				hit=true
				run=signf(d.x)
	for chair in chairs:
		var dx=chair.position.x-at.x
		var approaching=(chair.linear_velocity.x-staff[i].velocity.x)*dx<0
		if approaching and absf(dx)<125+42*difficulty:
			if absf(dx)<96 and c.cool<=0 and not carrying:
				hit=true
				run=signf(dx)
			else:
				jump=true
	if not carrying and absf(target.x-at.x)<95 and target.y<420:
		jump=true
	return Vector3(run,float(jump),float(hit))

func _move(i:int,dt:float):
	var b=staff[i]
	var c=employees[i]
	var winding=c.windup>0
	for key in ["stun","guard","cool","swing","buffer","think","request","windup"]:
		c[key]=maxf(c[key]-dt,0)
	var motion=stick(i).x
	var jump=tap(i)
	var swat=tap(i,"x")
	if cpu(i):
		if c.think<=0:
			var decision=_bot(i)
			c.move=decision.x
			jump=decision.y>0
			swat=decision.z>0
			c.think=randf_range(.19,.28)-difficulty*.071
		motion=c.move
	if not cpu(i):
		if swat:
			c.request=.14
		if jump:
			c.buffer=.15
	if c.stun<=0:
		if absf(motion)>.12 and c.swing<=0 and not winding:
			c.face=signf(motion)
		if jump:
			c.buffer=.13
		if c.buffer>0 and b.is_on_floor():
			b.velocity.y=-760.0
			c.buffer=0
			sfx("jump",.55 if cpu(i) else .85)
		# A CPU commits to the facing shown by its raised stapler. A timely
		# counter or jump can interrupt it, even in a crowd.
		if cpu(i) and swat and not winding and c.cool<=0:
			c.windup=WIND_TIME[difficulty]
		if (winding and c.windup<=0) or (c.request>0 and c.cool<=0):
			c.request=0.0
			c.cool=1.16
			c.swing=.25
			sfx("dash",.41 if cpu(i) else .8)
			hits.append(i)
		var speed=315.0 if _carrying(i)>=0 else 384.0
		if cpu(i):
			speed*=.72+difficulty*.139
		var push=0.0
		for j in n:
			if i==j:
				continue
			var d=b.position-staff[j].position
			if absf(d.y)<88 and absf(d.x)<91:
				push+=signf(d.x)*(91-absf(d.x))*2.58
		var rate=3050 if cpu(i) else (9120 if motion*b.velocity.x<0 else (6950 if absf(motion)<.01 else 4930))
		b.velocity.x=move_toward(b.velocity.x,speed*motion+clampf(push,-190,190),dt*rate)
	else:
		b.velocity.x=move_toward(b.velocity.x,0,dt*575)
	b.velocity.y+=dt*1620
	var falling=b.velocity.y
	b.move_and_slide()
	c.landing=maxf(0,c.landing-dt)
	if falling>355 and b.is_on_floor():
		c.landing=.145

# A new courier has time to read the arrow and get clear of the pack.
# This applies to every seat, including bots, until its first delivery.
func _protect(i:int,base:float):
	var c=employees[i]
	c.guard=maxf(c.guard,STARTER_GUARD if scores[i]==0 else base)

func _tumble(i:int,direction:float,source:int):
	var c=employees[i]
	if c.guard>0:
		return
	var b=staff[i]
	var k=_carrying(i)
	if k>=0:
		var f=forms[k]
		if source>=0 and _carrying(source)<0:
			f.owner=source
			_protect(source,.76)
			sfx("pickup")
		else:
			f.owner=-1
			f.delay=.23
			f.pic.position=b.position-Vector2(0,86)
			f.v=Vector2(-direction*172,-344)
		if n<=4:
			popup(b.position-Vector2(0,265),REJECTIONS.pick_random(),GOLD)
	c.contact=b.position-Vector2(19*direction,69)
	c.kickback=direction
	c.stun=.54
	c.guard=1.14
	c.swing=0.0
	c.windup=0.0
	var incoming=b.velocity
	b.velocity=Vector2(483*direction,-511)
	if not reduced:
		c.impact.strike(incoming,b.velocity,c.face)
	burst(b.position-Vector2(0,63),GOLD,12)
	# A player-caused collision stays audible over an eight-seat scrap.
	var personal=not cpu(i) or (source>=0 and not cpu(source))
	sfx("hit",1.0 if personal else .61)
	if k>=0:
		sfx("squawk",.78)

func _strike(i:int):
	var b=staff[i]
	var c=employees[i]
	if c.stun>0:
		return
	# A courier running through a shoulder-to-shoulder pile should not
	# evade a swing just because the two anchors swapped sides this tick.
	var close=0
	var forward=false
	for j in n:
		if i==j:
			continue
		var distance=staff[j].position-b.position
		if absf(distance.y)>100 or employees[j].guard>0:
			continue
		if absf(distance.x)<62 and distance.x*c.face<0:
			close+=1
		elif absf(distance.x)<145 and distance.x*c.face>=0:
			forward=true
	if close>0 and not forward:
		c.face*=-1
	for chair in chairs:
		var d=chair.position-b.position
		if d.x*c.face>=-18 and absf(d.x)<152 and d.y<69:
			chair.linear_velocity.x=c.face*692
			c.guard=maxf(.30,c.guard)
			burst(chair.position,GOLD)
			sfx("clang",.65 if cpu(i) else 1.0)
	for j in n:
		if i==j:
			continue
		var d=staff[j].position-b.position
		if d.x*c.face>=-24 and absf(d.x)<146 and absf(d.y)<111:
			_tumble(j,c.face,i)

func _roll(dt:float):
	for chair in chairs:
		var v=chair.linear_velocity.x
		var direction=-1.0 if v<0 else 1.0
		if chair.position.x<63 or chair.position.x>1217:
			direction=1.0 if chair.position.x<63 else -1.0
			chair.position.x=clampf(chair.position.x,63,1217)
		var speed=move_toward(absf(v),CHAIR_SPEED,dt*214)
		chair.linear_velocity=Vector2(speed*direction,0)
		var sprite=chair.get_child(1)
		sprite.flip_h=direction>0
		sprite.rotation=0 if reduced else direction*.14*smoothstep(338,648,speed)
		for i in n:
			if absf(staff[i].position.x-chair.position.x)<48 and staff[i].position.y>FLOOR_Y-93:
				_tumble(i,direction,-1)

func _file(k:int):
	var f=forms[k]
	var i=f.owner
	var bonus=f.priority
	scores[i]+=2 if bonus else 1
	filed+=1
	burst(tray.position-Vector2(0,77),GOLD,19)
	popup(tray.position-Vector2(0,134),"+2 PTO!" if bonus else APPROVALS.pick_random(),tint(i))
	sfx("combo" if bonus else "score")
	# Let a second courier at the same end file without losing a point
	# to the order in which the forms array was processed.
	if tray_delay<=0:
		tray_delay=.64 if forms.size()>1 else .08
	f.priority=filed%4==2
	f.seal.visible=f.priority
	f.pic.self_modulate=Color("ffdb47") if f.priority else Color.WHITE
	f.owner=-1
	var landing=randf_range(510,770)+counter*87
	if forms.size()>1:
		var other=forms[1-k]
		var other_x=staff[other.owner].position.x if other.owner>=0 else other.pic.position.x
		landing=randf_range(300,491) if other_x>640 else randf_range(789,980)
	f.pic.position=Vector2(landing,151)
	f.pic.reset_physics_interpolation()
	f.delay=.28
	f.v=Vector2(counter*60,180)
	_update_status()

func _paperwork(dt:float):
	if tray_delay>0:
		tray_delay-=dt
		if tray_delay<=0:
			counter*=-1
			tray.position.x=640+counter*506
			tray.reset_physics_interpolation()
			_update_status()
	for k in forms.size():
		var f=forms[k]
		var pic=f.pic
		f.hint.visible=false
		f.delay=maxf(0,f.delay-dt)
		if f.owner>=0:
			var i=f.owner
			var at=staff[i].position
			pic.position=at+Vector2(employees[i].face*64,-79)
			pic.position.x=clampf(pic.position.x,49,1231)
			pic.rotation=employees[i].face*.25
			if absf(at.x-tray.position.x)<97 and at.y>FLOOR_Y-182:
				_file(k)
			elif tray_delay<=0:
				f.hint.visible=true
				f.hint.position=pic.position+Vector2(0,51)
				f.hint.flip_h=counter<0
				f.hint.modulate=tint(i)
			continue
		f.v.y+=965*dt
		pic.position+=f.v*dt
		pic.rotation=sin(elapsed*7+k)*.28
		if pic.position.x<44 or pic.position.x>1236:
			pic.position.x=clampf(pic.position.x,44,1236)
			f.v.x*=-1
		if pic.position.y>=FLOOR_Y-39:
			pic.position.y=FLOOR_Y-39
			f.v.y=-absf(f.v.y)*.31 if absf(f.v.y)>120 else 0.0
			f.v.x=move_toward(f.v.x,0,1200*dt)
		if f.delay>0:
			continue
		var best=INF
		for i in n:
			if employees[i].stun>0 or _carrying(i)>=0:
				continue
			var delta=staff[i].position-Vector2(0,68)-pic.position
			if absf(delta.x)<67 and absf(delta.y)<99 and delta.length()<best:
				f.owner=i
				best=delta.length()
		if f.owner>=0:
			_protect(f.owner,.64)
			sfx("pickup")
			burst(pic.position,tint(f.owner),6)

func _pose(i:int,dt:float):
	var c=employees[i]
	var b=staff[i]
	var state="move" if absf(b.velocity.x)>55 else "idle"
	if c.stun>0:
		state="stumble"
	elif _carrying(i)>=0 or c.swing>0:
		state="carry" if state=="move" else "hold"
	elif not b.is_on_floor():
		state="jump"
	c.rig.pose(state,elapsed,c.face)
	c.impact.follow(dt,b.velocity)
	c.weapon.visible=c.swing>0 or c.windup>0
	# Anticipation belongs only to a CPU windup. A pad strike is already
	# live on this tick, so show the stapler at full reach immediately.
	var dip=0.0 if reduced else .104*sin(PI*c.landing/.145)
	var tilt=0.0
	if c.windup>0:
		var pull=0.0 if reduced else smoothstep(0,1,1-c.windup/WIND_TIME[difficulty])
		c.weapon.position=Vector2(c.face*(57-15*pull),-97-17*pull)
		c.weapon.rotation=(-1.08-.42*pull)*c.face
		tilt=-.137*pull
	elif c.swing>0:
		var age=1.0-c.swing*4.0
		var snap=0.0 if reduced else 1.0-smoothstep(.12,.95,age)
		var arc=0.0 if reduced else sin(PI*smoothstep(0,.82,age))
		c.weapon.position=Vector2(c.face*(80+17*snap),-80+12*arc)
		c.weapon.rotation=(.15-.27*snap+.38*arc)*c.face
		tilt=.155*snap-.046*arc
		dip+=.044*snap
	c.weapon.flip_h=c.face<0
	c.pivot.rotation+=tilt*c.face
	c.pivot.scale=Vector2(1.0+.55*dip,1.0-dip)
	c.pivot.position.y=-55*c.rig.scale.y*(1.0-dip)
	b.z_index=14 if _carrying(i)>=0 else (11 if c.stun>0 else 1)
	c.badge.position=Vector2(0,maxf(139-b.position.y,-131*c.rig.scale.y))

func step(dt:float) -> void:
	hits.clear()
	for i in n:
		_move(i,dt)
	hits.shuffle()
	for i in hits:
		_strike(i)
	_roll(dt)
	_paperwork(dt)
	for i in n:
		_pose(i,dt)
	_separate_tags()
	impacts.queue_redraw()
	if not overtime and left<10:
		overtime=true
		_add_chair(63 if chairs[0].position.x>640 else 1217,1 if chairs[0].position.x>640 else -1)
		_update_status()
		sfx("alarm")
	if left<=0:
		finish(leaders() if filed>0 else [],"%d forms filed. HR is on vacation."%filed)

func _draw():
	if not tray:
		return
	var tx=tray.position.x
	var pulse=0.0 if reduced else sin(elapsed*5)*5
	draw_circle(Vector2(tx,438),81,Color("ffe26659"))
	poly([tx-14,367+pulse,tx+14,367+pulse,tx,390+pulse],INK)
	poly([tx-9,367+pulse,tx+9,367+pulse,tx,384+pulse],GOLD)
	tile(tx-51,329+pulse,102,40,INK,GOLD,3,9)
	label_at(Vector2(tx,350+pulse),"LAST CALL" if tray_delay>.0 else "IN TRAY",18 if tray_delay>0 else 22,GOLD,0)
	for chair in chairs:
		var v=chair.linear_velocity.x
		if absf(v)<400 or reduced:
			continue
		var edge=chair.position-Vector2(54*signf(v),0)
		var strength=smoothstep(400,663,absf(v))
		for height in CHAIR_STREAKS:
			var p=edge+Vector2(0,height)
			var length=(35+63*strength-absf(height))*signf(v)
			draw_line(p,p-Vector2(length,0),INK,7,true)
			draw_line(p,p-Vector2(length,0),GOLD,3,true)
	for i in n:
		var b=staff[i]
		var c=employees[i]
		draw_set_transform(Vector2(b.position.x,FLOOR_Y),0,Vector2(1,.17))
		draw_circle(Vector2.ZERO,60,Color("47253188"))
		draw_arc(Vector2.ZERO,60,PI,PI+TAU*(1-c.cool/1.16),40,tint(i),6,true)
		draw_set_transform(Vector2.ZERO)
		if c.swing>0 or c.windup>0:
			var center=b.position-Vector2(0,82)
			# Mirror the whole arc so both directions sweep downward.
			draw_set_transform(center,0,Vector2(c.face,1))
			if c.windup>0:
				draw_arc(Vector2.ZERO,141,-.57,.37,12,INK,7,true)
				draw_arc(Vector2.ZERO,141,-.57,.37,12,GOLD,3,true)
			else:
				var fade=smoothstep(0,.19,c.swing)
				var fall=0.0 if reduced else smoothstep(0,.24,.25-c.swing)
				draw_arc(Vector2.ZERO,136,-.9+fall,.34+.43*fall,16,Color(INK,fade),11,true)
				draw_arc(Vector2.ZERO,136,-.9+fall,.34+.43*fall,16,Color(SWEEP,fade),6,true)
				draw_arc(Vector2.ZERO,122,-.7+fall,.24+.4*fall,14,Color(PAPER,fade),4,true)
			draw_set_transform(Vector2.ZERO)
		if c.landing>0 and not reduced:
			var p=1.0-c.landing/.145
			var distance=22+47*p
			var width=21*(1-p)
			var at=b.position-Vector2(0,3)
			draw_line(at+Vector2(distance,0),at+Vector2(distance+width,-6),PAPER,4,true)
			draw_line(at-Vector2(distance,0),at-Vector2(distance+width,6),PAPER,4,true)
		if c.guard>0 and c.stun<=0:
			draw_arc(b.position-Vector2(0,81),85,0,TAU,32,tint(i),3,true)
	for f in forms:
		var at=f.pic.position
		if f.owner<0:
			draw_circle(at,47+pulse,Color("fff5759c"))
			for j in 4:
				twinkle(at+Vector2.from_angle(PI*j/2+(0 if reduced else elapsed*2))*52,10,GOLD)
	if not reduced:
		for j in 6:
			var x=fposmod(327*j+elapsed*117,1410)-65
			var y=159+fposmod(elapsed*46+89*j,322)
			draw_set_transform(Vector2(x,y),sin(elapsed*3+j)*.77)
			draw_rect(Rect2(-23,-14,46,28),Color("fff8ef"))
			draw_rect(Rect2(-23,-14,46,28),INK,false,2,true)
		draw_set_transform(Vector2.ZERO)

func _draw_impacts():
	for i in n:
		var c=employees[i]
		if c.windup>0:
			var cue=staff[i].position+Vector2(105*c.face,-135)
			cue.x=clampf(cue.x,20,1260)
			impacts.draw_circle(cue,15,INK)
			impacts.draw_line(cue-Vector2(0,9),cue+Vector2(0,2),GOLD,5)
			impacts.draw_circle(cue+Vector2(0,8),2.6,GOLD)
		if c.stun<=.36:
			continue
		var age=clampf((.54-c.stun)/.18,0,1)
		var power=.62 if reduced else .89+.29*sin(PI*age)
		var fade=1.0-smoothstep(.25,1.0,age)
		var radius=Vector2.ONE*power
		var angle=.28*c.kickback
		impacts.draw_set_transform(c.contact,angle,radius)
		impacts.draw_colored_polygon(stamp,Color(INK,fade))
		impacts.draw_set_transform(c.contact,angle,radius*.79)
		impacts.draw_colored_polygon(stamp,Color(GOLD,fade))
		impacts.draw_set_transform(c.contact,angle,radius*.46)
		impacts.draw_colored_polygon(stamp,Color(PAPER,fade))
		impacts.draw_set_transform(Vector2.ZERO)

# Give stacked player markers separate space in the middle of a pile-up.
func _separate_tags():
	for i in n:
		var marker=employees[i].badge
		var preferred=marker.global_position
		var best=preferred
		var best_cost=INF
		for offset in TAG_OFFSETS:
			var p=preferred+Vector2(offset,0)
			if p.x<26 or p.x>1254:
				continue
			var cost=absf(offset)
			for j in i:
				var other=tag_spots[j]
				if absf(other.x-p.x)<48 and absf(other.y-p.y)<46:
					cost+=220
			if cost<best_cost:
				best_cost=cost
				best=p
		marker.global_position=best
		tag_spots[i]=best
