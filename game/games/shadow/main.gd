extends "res://core/arena.gd"

const Nightmare=preload("res://games/shadow/nightmare.gd")
const EXIT=Vector2(1113,226)
const GOLD=Color("ffda52")
const RED=Color("ff5065")
const BLOCKS=[
	Rect2(222,292,117,209),Rect2(816,207,90,198),
	Rect2(495,388,188,64),Rect2(913,475,126,115)
]
# A key that has made it past the gurney resets at a closer checkpoint.
# Give each its own hook so a triple tag never stacks three icons.
const STARTS=[[Vector2(132,270),Vector2(486,265)],
	[Vector2(568,605),Vector2(431,599)],[Vector2(120,610),Vector2(191,548)]]
const HOOKS=[Vector2(631,273),Vector2(681,510),Vector2(667,619)]
var docks:Array[Vector2]=[]
var on_hook:Array[bool]=[]
var returns:Array[float]=[]
var dropped:Array[Vector2]=[]
var recoveries:Array[int]=[]
const SPAWNS=[Vector2(419,356),Vector2(512,535),Vector2(1138,621),
	Vector2(215,590),Vector2(645,287),Vector2(106,412),Vector2(803,553)]
var world:=Node2D.new()
var bodies:Array[CharacterBody2D]=[]
var avatars:Array=[]
var badges:Array[Node2D]=[]
var dock_keys:Array[Sprite2D]=[]
var holders:Array[int]=[] # -2 delivered, -1 on pedestal, else slot
var counters:Array[Dictionary]=[]
var total:=0
var delivered:=0
var waypoints:Array[Vector2]=[]
var distances:Array[Array]=[]
var fear:=0.0
const TAG_OFFSETS=[0,-54,54,-108,108,162,-162]
var tag_spots:=PackedVector2Array()

static func info() -> Dictionary:
	return {
		"id":"shadow","title":"Shadow Chase","mode":"Solo","min":4,"max":8,
		"duration":38,"tagline":"Visiting hours ended in 1986.",
		"rules":["Crew! Deliver 3 keys. Dash past tags.",
			"Flash nearby to stun the Shadow.",
			"Shadow! Tag couriers. Run out the clock."],
		"controls":["Move","Dash","Flash / Howl"],
		"roles":["Survivor","Shadow"],"metric":"KEYS",
		"assets":["res://games/shadow/bg.svg","res://games/shadow/key.svg"],"color":"ae89f7"
	}

func begin() -> void:
	tag_spots.resize(n)
	picture(info().assets[0],self,Vector2(640,360)).z_index=-5
	world.y_sort_enabled=true
	add_child(world)
	for r in BLOCKS:
		var wall=StaticBody2D.new()
		wall.position=r.get_center()
		var shape=CollisionShape2D.new()
		shape.shape=RectangleShape2D.new()
		shape.shape.size=r.size
		wall.add_child(shape)
		world.add_child(wall)
	_make_graph()
	total=3
	for k in total:
		docks.append(STARTS[k].pick_random())
		on_hook.append(false)
		dropped.append(docks[k])
		returns.append(0.0)
		recoveries.append(0)
		dock_keys.append(picture(info().assets[1],world,docks[k]))
		holders.append(-1)
	var next=0
	for i in n:
		var body=CharacterBody2D.new()
		body.motion_mode=CharacterBody2D.MOTION_MODE_FLOATING
		body.collision_layer=2
		body.collision_mask=1
		var shape=CollisionShape2D.new()
		shape.shape=CircleShape2D.new()
		shape.shape.radius=14
		body.add_child(shape)
		world.add_child(body)
		bodies.append(body)
		if i==solo:
			body.position=Vector2(791,459)
			var monster=Nightmare.new()
			body.add_child(monster)
			avatars.append(monster)
			monster.scale=Vector2.ONE*1.22
			badges.append(tag(i,body,Vector2(0,-212)))
		else:
			body.position=SPAWNS[next]+Vector2(randf_range(-30,30),randf_range(-18,18))
			next+=1
			avatars.append(actor(i,body,Vector2.ZERO,1.01 if n<6 else .79,false))
			badges.append(tag(i,body,Vector2(0,-131)))
		counters.append({"cool":0.0,"ability":0.0,"stun":0.0,"guard":0.0,"dash":0.0,
			"beam":0.0,"heading":Vector2.RIGHT,"face":1.0,"move":Vector2.ZERO,"think":i*.03})
	_update_status()

func _clear(a:Vector2,b:Vector2,margin:float=13.8) -> bool:
	var center=(a+b)*.5
	var segment=(b-a)*.5
	var normal=segment.orthogonal()
	for r in BLOCKS:
		var extents:Vector2=r.size*.5+Vector2.ONE*margin
		var d:Vector2=center-r.get_center()
		if absf(d.x)>extents.x+absf(segment.x) or absf(d.y)>extents.y+absf(segment.y):
			continue
		if absf(normal.dot(d))<=normal.abs().dot(extents):
			return false
	return true

# Fixed visibility graph. Bots can route around the screens without having
# to chase moving humans through locked navigation mesh regions.
func _make_graph():
	for r in BLOCKS:
		var b=r.grow(20.0)
		for p in [b.position,b.end,Vector2(b.position.x,b.end.y),Vector2(b.end.x,b.position.y)]:
			if p.y>=219 and _clear(p,p):
				waypoints.append(p)
	for a in waypoints:
		var row=[]
		for b in waypoints:
			row.append(a.distance_to(b) if _clear(a,b) else INF)
		distances.append(row)
	for k in waypoints.size():
		for i in waypoints.size():
			for j in waypoints.size():
				distances[i][j]=minf(distances[i][j],distances[i][k]+distances[k][j])

func _route(a:Vector2,b:Vector2) -> Vector2:
	if _clear(a,b):
		return a.direction_to(b)
	var best=INF
	var point=b
	for i in waypoints.size():
		var p=waypoints[i]
		if not _clear(a,p) or p.distance_squared_to(a)<5:
			continue
		for j in waypoints.size():
			var q=waypoints[j]
			var cost=p.distance_to(a)+distances[i][j]+q.distance_to(b)
			if cost<best and _clear(q,b):
				best=cost
				point=p
	return a.direction_to(point)

func _bot(i:int) -> Vector2:
	var here=bodies[i].position
	var best=INF
	var target=EXIT
	if i==solo:
		for j in n:
			if j==solo:
				continue
			var to=bodies[j].position
			var cost=here.distance_to(to)
			if holders.has(j):
				cost=cost*.55+to.distance_to(EXIT)*.16-240
			if counters[j].guard>0.0:
				cost+=240
			if cost<best:
				best=cost
				target=to
	elif not holders.has(i):
		for k in total:
			if holders[k]!=-1:
				continue
			var cost=here.distance_to(docks[k])
			if n>=6:
				# Two available teammates already closer? Flank the hazard
				# instead of piling six people onto the last collectible.
				var closer=0
				for j in n:
					if j==i or j==solo or holders.has(j) or counters[j].stun>0:
						continue
					if bodies[j].position.distance_to(docks[k])+22<cost:
						closer+=1
				if closer>=2:
					continue
			if k==(i if i<solo else i-1)%total:
				cost-=480
			if cost<best:
				best=cost
				target=docks[k]
		if best==INF:
			# Escort the most exposed courier. Waiting at the monster's feet
			# makes it impossible to see which runner was just tagged.
			var risk=INF
			for courier in holders:
				if courier<0:
					continue
				var position_on_map=bodies[courier].position
				var distance=position_on_map.distance_to(bodies[solo].position)
				if distance<risk:
					risk=distance
					target=position_on_map.move_toward(bodies[solo].position,78)
			if n>=6:
				var arc=(i*2.39)+PI
				var flank=bodies[solo].position+Vector2.from_angle(arc)*123
				flank=flank.clamp(Vector2(68,234),Vector2(1212,654))
				if _clear(flank,flank):
					target=flank
				elif risk==INF:
					target=SPAWNS[i%SPAWNS.size()]
			if here.distance_to(target)<22:
				return Vector2.ZERO
	return _route(here,target)

func _near(i:int,r:float) -> bool:
	var a=bodies[i].position
	var b=bodies[solo].position
	return a.distance_to(b)<r and _clear(a,b,0)

func _act(i:int,dt:float):
	var c=counters[i]
	var p=bodies[i]
	for key in ["cool","ability","guard","stun","dash","beam","think"]:
		c[key]=maxf(c[key]-dt,0)
	var dash=tap(i)
	var ability=tap(i,"x")
	var motion=stick(i)
	if cpu(i):
		if c.think<=0:
			c.move=_bot(i)
			c.think=.145-.047*difficulty
			dash=holders.has(i) or (i==solo and elapsed>0.7) or _near(i,120)
			if i==solo:
				for j in n:
					if j!=i and counters[j].guard<=0 and _near(j,70+20*difficulty):
						ability=true
			else:
				ability=counters[solo].guard<=0 and _near(i,105+22*difficulty)
		motion=c.move
	if c.stun>0:
		motion=Vector2.ZERO
		c.dash=0.0
	else:
		if absf(motion.x)>.1:
			c.face=signf(motion.x)
		if dash and c.cool<=0 and motion.length()>.1:
			c.heading=motion.normalized()
			c.dash=.18
			c.cool=2.65
			sfx("dash",.6)
		if ability and c.ability<=0:
			c.ability=4.8 if i==solo else 4.7
			c.beam=.40
			if i==solo:
				fear=.42
				sfx("squawk")
			else:
				c.light_dir=p.position.direction_to(bodies[solo].position)
				sfx("click")
				if _near(i,186) and counters[solo].guard<=0:
					counters[solo].stun=.90
					counters[solo].guard=1.87
					fear=0.0
					burst(bodies[solo].position-Vector2(0,116),GOLD)
					sfx("buzz")
	var speed=214.0 if i==solo else (167.0 if holders.has(i) else 184.0)
	if cpu(i):
		speed*=.8+difficulty*.10
		if i==solo:
			speed*=.90+difficulty*.10
	p.velocity=motion.limit_length()*speed
	if i!=solo and cpu(i):
		for j in n:
			if j==solo or j==i:
				continue
			var d=p.position-bodies[j].position
			if d.length()<63:
				p.velocity+=d.normalized()*minf(69,(63-d.length())*2.7)
	if c.dash>0:
		p.velocity=c.heading*speed*2.35
	p.move_and_slide()
	p.position=p.position.clamp(Vector2(58,222),Vector2(1222,665))
	var tag_height=209 if i==solo else (129 if n<6 else 103)
	var tag_y=minf(tag_height,p.position.y-136)
	var tag_x=0.0 if tag_y>=tag_height else (-62.0 if p.position.x>640 else 62.0)
	badges[i].position=Vector2(tag_x,-tag_y)
	if n>=6 and i!=solo:
		p.z_index=2 if not cpu(i) else (1 if holders.has(i) else 0)
	if i==solo:
		avatars[i].scale=Vector2.ONE*minf(1.22,(p.position.y-80)/166)
		avatars[i].pose(elapsed,clampf(motion.length(),0,1),c.face,c.stun>0,fear>0)
	else:
		var state="move" if motion.length()>.1 else "idle"
		if (c.ability<=0 or c.beam>0) and _clear(p.position,bodies[solo].position,0):
			c.face=1.0 if bodies[solo].position.x>p.position.x else -1.0
			state="carry" if state=="move" else "hold"
		avatars[i].pose("stumble" if c.stun>0 else state,elapsed,c.face)

func _update_status():
	var carried=total-delivered-holders.count(-1)
	status="P%d   SHADOW      •      %d / %d   DELIVERED      •      %d   HELD"%[solo+1,delivered,total,carried]

func step(dt:float) -> void:
	var howl=fear>0 and fear<=dt
	fear=maxf(0,fear-dt)
	for i in n:
		_act(i,dt)
	_separate_tags()
	for i in n:
		if i==solo:
			continue
		var c=counters[i]
		var at=bodies[i].position
		var k=holders.find(i)
		if c.guard<=0 and c.dash<=0 and counters[solo].stun<=0 and _near(i,132 if howl else 44):
			c.guard=2.15
			c.stun=.85
			c.dash=0.0
			burst(at-Vector2(0,36),RED)
			if k>=0:
				scores[solo]+=1
				sfx("hit")
				holders[k]=-1
				returns[k]=.58
				recoveries[k]+=1
				dropped[k]=at
				if n<=5:
					popup(at-Vector2(0,54),"KEY LOST",GOLD)
			continue
		if c.stun>0:
			continue
		if k<0:
			for j in total:
				if holders[j]==-1 and returns[j]<=0 and at.distance_to(docks[j])<45:
					holders[j]=i
					c.guard=maxf(c.guard,minf(1.28,.44+.16*recoveries[j]))
					if recoveries[j]>=3:
						sfx("shield",.5)
					sfx("pickup")
					burst(at,GOLD,5)
					break
		elif at.distance_to(EXIT)<69:
			holders[k]=-2
			delivered+=1
			scores[i]+=1
			burst(EXIT,GOLD,14)
			sfx("score")
			popup(EXIT,"+1 KEY",GOLD)
		elif not on_hook[k] and at.x>=718:
			on_hook[k]=true
			docks[k]=HOOKS[k]
			burst(docks[k],GOLD,6)
			sfx("shield",.58)
	for k in total:
		var h=holders[k]
		var spr=dock_keys[k]
		spr.visible=h!=-2
		spr.scale=Vector2.ONE*(.64 if h>=0 else 1.0)
		spr.position=bodies[h].position+Vector2(41*counters[h].face,-49) if h>=0 else docks[k]+Vector2(0,4*sin(elapsed*3+k))
		spr.z_index=8 if h>=0 else 0
		if returns[k]>0:
			returns[k]=maxf(0,returns[k]-dt)
			if not reduced:
				var u=1.0-returns[k]/.58
				spr.position=dropped[k].lerp(docks[k],u)-Vector2(0,76*sin(PI*u))
				spr.z_index=10
			if returns[k]<=0:
				burst(docks[k],GOLD,5)
	_update_status()
	if delivered==total:
		finish(range(n).filter(func(i): return i!=solo),"Visiting hours are officially over.")
	elif left<=0:
		finish([solo],"P%d kept the night shift going. %d/3 keys."%[solo+1,delivered])

func _draw():
	label_at(Vector2(266,139),"HOSPITAL",19,Color("9493bd"),0)
	label_at(Vector2(266,163),"BASEMENT B1",16,Color("9493bd"),0)
	draw_circle(EXIT,65,Color("6bffc124"))
	draw_arc(EXIT,62,0,TAU,48,Color("70ffc9"),3,true)
	label_at(EXIT-Vector2(0,57),"EXIT",24,Color("7dffb0"))
	for k in total:
		if holders[k]==-2:
			continue
		if on_hook[k]:
			var spot=docks[k]
			draw_arc(spot,30,0,TAU,32,Color("ffdc5077"),3,true)
			if holders[k]>=0:
				draw_arc(spot-Vector2(10,4),8,0,TAU,24,Color("ffe48088"),4,true)
				draw_line(spot-Vector2(2,2),spot+Vector2(14,3),Color("ffe48088"),5,true)
				draw_line(spot+Vector2(10,1),spot+Vector2(8,9),Color("ffe48088"),5,true)
	for i in n:
		var c=counters[i]
		var p=bodies[i].position
		draw_set_transform(p,0,Vector2(1,.38))
		draw_circle(Vector2.ZERO,34,Color("05021287"))
		draw_arc(Vector2.ZERO,32,-PI/2,-PI/2+TAU*(1-c.cool/2.65),32,tint(i),5,true)
		draw_arc(Vector2.ZERO,40,-PI/2,-PI/2+TAU*(1-c.ability/(4.8 if i==solo else 4.7)),32,RED if i==solo else GOLD,4,true)
		draw_set_transform(Vector2.ZERO)
		if c.guard>0:
			draw_arc(p-Vector2(0,42),47,0,TAU,40,Color("e5e3fc77"),2,true)
			if i!=solo and holders.has(i):
				draw_arc(p-Vector2(0,42),48,-PI/2,-PI/2+TAU*minf(1,c.guard/1.28),40,Color("83f7e3"),4,true)
		if c.dash>0:
			# A courier ignores a tag for exactly the duration of this crescent.
			var dir=c.heading
			var center=p-Vector2(0,39)
			var color=RED if i==solo else Color("94ffed")
			var angle=dir.angle()
			draw_arc(center,51,angle-.94,angle+.94,20,INK,9,true)
			draw_arc(center,51,angle-.94,angle+.94,20,color,5,true)
			if not reduced:
				var cross=dir.orthogonal()
				var span=48*sin(PI*c.dash/.18)
				for k in 3:
					var edge=center-dir*24+cross*(k-1)*15
					draw_line(edge,edge-dir*(span+(22 if k==1 else 8)),tint(i),4,true)
		if i==solo:
			if fear>0:
				var progress=1.0-fear/.42
				draw_circle(p,132,Color("ff315337"))
				draw_arc(p,132,0,TAU,48,RED,3,true)
				if reduced:
					draw_arc(p,126,-PI/2,-PI/2+TAU*progress,48,GOLD,3,true)
				else:
					draw_arc(p,132*progress,0,TAU,40,RED,4,true)
				# Keep the danger boundary visible before the delayed howl lands.
				for k in 8:
					var d=Vector2.from_angle(k*TAU/8)
					draw_line(p+d*119,p+d*132,RED,6,true)
			continue
		var from=p-Vector2(0,48)
		var heading=from.direction_to(bodies[solo].position-Vector2(0,150))
		var length=minf(256,from.distance_to(bodies[solo].position-Vector2(0,150)))
		if c.beam>0:
			length=212
			heading=c.light_dir
		if (c.ability<=0 or c.beam>0) and _clear(p,bodies[solo].position,0):
			var width=.42 if c.beam>0 else .19
			var alpha=.61 if c.beam>0 and flashes else .23
			draw_line(from+heading*16,from+heading*43,INK,16,true)
			draw_line(from+heading*17,from+heading*42,Color("94746e"),8,true)
			draw_circle(from+heading*44,10,INK)
			draw_circle(from+heading*44,6,GOLD)
			var cone=PackedVector2Array([from,from+heading.rotated(-width)*length,from+heading.rotated(width)*length])
			if length>1 and heading.length()>.5:
				draw_colored_polygon(cone,Color(1.0,.90,.55,alpha))

# Give stacked player markers separate space in the middle of a pile-up.
func _separate_tags():
	for i in n:
		var marker=badges[i]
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
