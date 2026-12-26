extends "res://core/arena.gd"

const PATH="res://games/slice/"
const COLORS=[Color("7ae4ff"),Color("ff9765")]
const MID=Vector2(640,390)
var pizza:RigidBody2D
var pizza_art:Sprite2D
var skaters=[]
var tally=[0,0]
var serve=0.0
var last_touch=-1
var drought=0.0
var hot=false
var banner=""
var whistle=0.0
var flight=0.0
var fast=false
var serve_count=0
# A short history of real puck positions bends around wall rebounds instead
# of projecting a streak backwards through a rail. Slots reused every tick.
const HISTORY=8
const HEAT=Color("ff872d")
const CREAM=Color("ffefad")
var trail:=PackedVector2Array()
var tip:=0
var length_used:=0
var tag_spots:=PackedVector2Array()
var pointer:=PackedVector2Array([Vector2(12,0),Vector2(-7,10),Vector2(-7,-10)])
var kick_mark:=PackedVector2Array([Vector2(-44,-6),Vector2(-12,-11),Vector2(-16,-32),
	Vector2(4,-17),Vector2(19,-38),Vector2(17,-9),Vector2(40,2),
	Vector2(12,11),Vector2(19,34),Vector2(-5,17),Vector2(-30,34),Vector2(-19,7)])
var mark_at:=Vector2.ZERO
var mark_angle:=0.0
var mark_time:=0.0
var mark_power:=false
var mark_color:=PAPER
var goal_at:=Vector2.ZERO
var goal_team:=0
var contact:=Node2D.new()

static func info()->Dictionary:
	return {"id":"slice","title":"Last Slice","mode":"Teams","min":2,"max":8,"duration":42,
		"tagline":"Two mouths. One slice. No sharing.",
		"rules":["Team A shoots right. B shoots left.","Release the stick to auto-aim a kick.","Dash and kick together for power."],
		"controls":["Skate & aim","Kick","Dash"],"roles":["A","B"],"side_hint":"A  SHOOTS  RIGHT     •     B  SHOOTS  LEFT",
		"assets":[PATH+"bg.svg", PATH+"pizza.svg"],"color":"ffb158","metric":"GOALS"}

func shape(body:PhysicsBody2D,r:float):
	var c=CollisionShape2D.new()
	c.shape=CircleShape2D.new()
	c.shape.radius=r
	body.add_child(c)

func rail(x:float,y:float,w:float,h:float):
	var body=StaticBody2D.new()
	var c=CollisionShape2D.new()
	c.shape=RectangleShape2D.new()
	c.shape.size=Vector2(w,h)
	body.position=Vector2(x,y)
	body.collision_layer=1
	body.collision_mask=0
	body.add_child(c)
	add_child(body)

func line_up(i:int)->Vector2:
	var team=i%2
	var rank=i/2
	var mates=(n+1-team)/2
	var lineup=[[Vector2(330,390)],[Vector2(415,390),Vector2(249,505)],[Vector2(423,287),Vector2(193,402),Vector2(442,515)],[Vector2(491,383),Vector2(192,390),Vector2(330,248),Vector2(330,557)]]
	var at=lineup[mates-1][rank]
	if team:
		at.x=1280-at.x
	return at

func begin():
	trail.resize(HISTORY)
	tag_spots.resize(n)
	picture(PATH+"bg.svg",self,MID-Vector2(0,30),2.0/3).z_index=-5
	rail(640,99,1300,44)
	rail(640,671,1300,46)
	for x in [57,1223]:
		rail(x,196,40,208)
		rail(x,573,40,182)
	for i in n:
		var b=CharacterBody2D.new()
		b.motion_mode=CharacterBody2D.MOTION_MODE_FLOATING
		b.collision_layer=2
		b.collision_mask=3
		shape(b,26)
		add_child(b)
		var art=actor(i,b,Vector2(0,33),.82 if n<=4 else .68,false)
		var marker=tag(i,self,Vector2.ZERO)
		marker.scale=Vector2.ONE*(.93 if n<=4 else .82)
		marker.z_index=470
		skaters.append({"b":b,"art":art,"badge":marker,"shift":0.0,"lane":0,"queue":0.0,"aim":Vector2.ZERO,
			"v":Vector2.ZERO,"input":Vector2.ZERO,"shot":Vector2.RIGHT,"dir":Vector2.RIGHT,"dash":0.0,"kick":0.0,"lock":0.0,"stun":0.0})
	pizza=RigidBody2D.new()
	pizza.gravity_scale=0.0
	pizza.continuous_cd=RigidBody2D.CCD_MODE_CAST_SHAPE
	pizza.linear_damp=.46
	pizza.collision_layer=4
	pizza.collision_mask=1
	pizza.physics_material_override=PhysicsMaterial.new()
	pizza.physics_material_override.bounce=.86
	pizza.physics_material_override.friction=.02
	shape(pizza,29)
	add_child(pizza)
	pizza_art=picture(PATH+"pizza.svg",pizza,Vector2.ZERO,.325)
	pizza.z_index=80
	contact.z_index=79
	add_child(contact)
	contact.draw.connect(_draw_contact)
	reset_serve(0)

func reset_serve(delay:float):
	pizza.freeze=true
	pizza.position=MID
	pizza.reset_physics_interpolation()
	PhysicsServer2D.body_set_state(pizza.get_rid(),PhysicsServer2D.BODY_STATE_TRANSFORM,pizza.global_transform)
	pizza.linear_velocity=Vector2.ZERO
	pizza.angular_velocity=0.0
	serve=delay+.05
	serve_count+=1
	flight=0.0
	length_used=0
	mark_time=0.0
	fast=false
	last_touch=-1
	drought=0.0
	hot=false
	for i in n:
		var s=skaters[i]
		s.b.position=line_up(i)
		s.v=Vector2.ZERO
		s.dir=Vector2.RIGHT if i%2==0 else Vector2.LEFT
		s.dash=0.0
		s.kick=0.0
		s.lock=0.0
		s.stun=0.0
		s.queue=0.0
		s.input=Vector2.ZERO
		s.art.rotation=0
		s.art.position=Vector2(0,33)
		s.shift=0.0
		s.lane=0
		s.badge.position=s.b.position-Vector2(0,76 if n<=4 else 58)
		s.b.reset_physics_interpolation()
		s.badge.reset_physics_interpolation()

func bot(i:int,s:Dictionary,net:Vector2,offset:Vector2)->Array:
	var own=Vector2(1280-net.x,390)
	var side=signf(net.x-640)
	var keeper=i/2==1 and n>=4
	var forecast=pizza.position+pizza.linear_velocity*(.05+difficulty*.05)
	var to_net=(net-forecast).normalized()
	var goal=forecast-to_net*40
	if keeper and drought<3.6 and absf(own.x-pizza.position.x)>315:
		goal=Vector2(own.x+side*105,clampf(forecast.y,315,470))
	elif i>=4:
		# Wingers play passing lanes when a teammate is closer to the slice.
		var covered=false
		for k in range(i%2,i,2):
			if skaters[k].b.position.distance_to(pizza.position)+40<offset.length():
				covered=true
				break
		if covered:
			goal+=Vector2(-side*109,137 if i<6 else -137)
			goal.y=clampf(goal.y,210,586)
		else:
			goal.y+=(1 if i<6 else -1)*minf(88,offset.length()*.22)
	if offset.dot(to_net)<0 and offset.length()<160:
		goal.y+=70*signf(s.b.position.y-pizza.position.y+.1)
	var motion=s.b.position.direction_to(goal)
	var shoot=offset.length()<[78,89,101][difficulty] and s.kick<=0
	# A reaction window, especially for keepers, lets the other side score.
	if sin(elapsed*5.2+i*7.9)<(-.32 if keeper else -.76)-.10*difficulty:
		shoot=false
	if shoot:
		motion=to_net.rotated(sin(elapsed*3+i*8)*[.43,.22,.11][difficulty])
	return [motion,shoot,offset.length()>340 and s.dash<=0 and difficulty>0 and not keeper]

func fire(i:int):
	var s=skaters[i]
	var forward=1 if i%2==0 else -1
	var net=Vector2(640+forward*560,390)
	var direction=s.aim
	if direction.length()<.22:
		direction=pizza.position.direction_to(net)
	var combo=s.lock>0
	fast=hot or combo
	var pace=1170 if fast else 790
	pizza.linear_velocity=direction.normalized()*pace
	pizza.angular_velocity=forward*(12 if fast else 8)
	s.dir=direction.normalized()
	s.kick=.48
	s.shot=s.dir
	mark_angle=direction.angle()
	mark_time=.17
	mark_at=pizza.position-direction.normalized()*19.0
	mark_color=COLORS[i%2]
	mark_power=fast
	length_used=0
	s.queue=0.0
	last_touch=i
	# Give the slice five physics ticks to clear a crowd. This also prevents
	# a second slot's collision or dash from overwriting the chosen shot.
	flight=.084
	sfx("launch" if fast else "hit",.82)
	burst(pizza.position,Color("ffe175"),12 if fast else 7)
	if combo and not cpu(i):
		popup(s.b.position-Vector2(0,47),"POWER!",COLORS[i%2])

func step(dt:float):
	whistle=maxf(0,whistle-dt)
	mark_time=maxf(0,mark_time-dt)
	if not reduced and serve<=0:
		tip=(tip+1)%HISTORY
		trail[tip]=pizza.position
		length_used=mini(length_used+1,HISTORY)
	contact.queue_redraw()
	flight=maxf(0,flight-dt)
	drought+=dt
	if drought>7 and not hot:
		hot=true
		sfx("alarm")
		popup(pizza.position,"EXTRA HOT!",Color("ffb557"))
	status="TEAM A    %d      /      %d    TEAM B       •       "%[tally[0],tally[1]]
	status+="HOT SLICE!   POWER KICKS" if hot else "MOST GOALS WINS"
	if serve>0:
		serve-=dt
		if serve<=0:
			pizza.freeze=false
			pizza.linear_velocity=Vector2(randf_range(-32,32),[-175,175].pick_random())
			pizza.angular_velocity=3.0
			sfx("whistle",.54)
	var candidate=-1
	var nearest=110.0
	for i in n:
		var s=skaters[i]
		var b=s.b
		var forward=1 if i%2==0 else -1
		var net=Vector2(640+forward*560,390)
		var off=pizza.position-b.position
		var intent=[stick(i),tap(i),tap(i,"x")] if not cpu(i) else bot(i,s,net,off)
		var motion=intent[0]
		s.input=motion
		for k in ["kick","dash","lock","stun"]:
			s[k]=maxf(0,s[k]-dt)
		if serve>0:
			motion=Vector2.ZERO
		elif s.stun<=0:
			if motion.length()>.12:
				s.dir=motion.normalized()
			if intent[2] and s.dash<=0:
				s.v=s.dir*645
				s.lock=.18
				s.dash=1.6
				sfx("dash")
				burst(b.position,COLORS[i%2],6)
			if intent[1] and s.kick<=.10:
				s.queue=.13
				s.aim=motion
			if s.queue>0:
				s.queue=maxf(0,s.queue-dt)
				var close=off.length()
				var tie=is_equal_approx(close,nearest) and i%2==serve_count%2
				if s.kick<=0 and flight<=0 and close<110 and (close<nearest or tie):
					candidate=i
					nearest=close
				elif s.queue<=0 and not cpu(i):
					sfx("near",.38)
		if s.lock<=0 and s.stun<=0:
			var speed=[178,225,249][difficulty] if cpu(i) else 267
			var accel=1100 if cpu(i) else (2450 if motion.dot(s.v)<0 else 1580)
			s.v=s.v.move_toward(motion*speed,dt*accel)
		b.velocity=s.v
		b.move_and_slide()
		b.position=b.position.clamp(Vector2(111,197),Vector2(1169,620))
		if off.length()<54 and serve<=0 and flight<=0 and s.kick<.41 and (not fast or pizza.linear_velocity.length()<640):
			var normal=off.normalized()
			var approach=(s.v-pizza.linear_velocity).dot(normal)
			if approach>0:
				pizza.linear_velocity+=normal*minf(880,approach*1.48)
				sfx("step",.7)
		if s.lock>0 and off.length()<65 and flight<=0:
			pizza.linear_velocity=off.normalized()*690
			last_touch=i
		if s.lock>0:
			for j in range(1-i%2,n,2):
				var other=skaters[j]
				if b.position.distance_to(other.b.position)<59 and other.stun<=0:
					other.v=b.position.direction_to(other.b.position)*380
					other.stun=.16
					other.queue=0.0
					sfx("squawk",.52)
	if candidate>=0 and skaters[candidate].stun<=0:
		fire(candidate)
	# Resolve shots and opposing dash contacts before posing, so the player
	# who wins a contested kick always gets the pose on the same tick.
	for i in n:
		var s=skaters[i]
		var state="stumble" if s.stun>0 else ("jump" if s.kick>.32 else ("move" if s.v.length()>10 else "idle"))
		var heading=s.shot if s.kick>.36 else s.dir
		s.art.pose(state,elapsed,signf(heading.x) if absf(heading.x)>.1 else (1.0 if i%2==0 else -1.0))
		_follow(s)
	if pizza.linear_velocity.length()<550:
		fast=false
	pizza.linear_velocity=pizza.linear_velocity.limit_length(1200 if fast else 840)
	_layout_badges()
	if serve<=0 and (pizza.position.y<154 or pizza.position.y>615) and (pizza.linear_velocity.length()<165 or absf(pizza.linear_velocity.x)<165):
		pizza.linear_velocity=pizza.position.direction_to(MID)*370
	if serve<=0 and (pizza.position.x<58 or pizza.position.x>1222):
		var team=int(pizza.position.x<58)
		tally[team]+=1
		for i in range(team,n,2):
			scores[i]=tally[team]
		banner=("TEAM A" if team==0 else "TEAM B")+"   +1"
		if last_touch>=0 and last_touch%2==team:
			banner+="     •     P%d SCORES!"%(last_touch+1)
		whistle=1.12
		goal_at=pizza.position
		goal_team=team
		burst(pizza.position,COLORS[team],25)
		sfx("chomp",.83)
		reset_serve(1.05)
	if left<=0:
		var winners=range(n).filter(func(i): return tally[i%2]==tally.max() and tally[i%2]>0)
		finish(winners,"A   %d    /    %d   B      •      The bill is on its way."%[tally[0],tally[1]])

# Only the art recoils. Movement, queued input and collision anchors never
# read the visual offset. A glancing stun and a successful kick look different.
func _follow(s):
	if reduced:
		return
	var angle=0.0
	var offset=Vector2.ZERO
	if s.stun>0:
		var ratio=sin(PI*s.stun/.16)
		angle=signf(s.v.x)*.31*ratio
		offset.y=-7*ratio
	elif s.kick>.27:
		var t=1-(s.kick-.27)/.21
		var strength=1-smoothstep(.04,1,t)
		var recoil=sin(PI*t)
		angle=s.shot.x*(.22*strength-.17*recoil)
		offset=s.shot*(7*strength-4*recoil)-Vector2(0,7*recoil)
	elif s.lock>0:
		var strength=smoothstep(0,.085,s.lock)
		angle=clampf(s.v.x/645.0,-1,1)*.23*strength
		offset=Vector2(0,-4*strength)
	s.art.rotation=angle
	s.art.position=Vector2(0,33)+offset

func _layout_badges():
	for i in n:
		var s=skaters[i]
		var at=s.b.position-Vector2(0,76 if n<=4 else 58)
		at.y=maxf(138,at.y)
		# A second skater immediately behind this one can disappear behind
		# the lower badge. Keep a stable side until the pair separates.
		var obstruction=false
		var margin=8 if s.lane!=0 else 0
		for j in n:
			if j==i:
				continue
			var face=skaters[j].b.position-Vector2(0,32 if n<=4 else 22)
			if absf(face.x-at.x)<39+margin and absf(face.y-at.y+15)<30+margin:
				obstruction=true
				break
		if obstruction and s.lane==0:
			s.lane=-1 if at.x<640 else 1
		elif not obstruction:
			s.lane=0
		var target=s.lane*58
		s.shift=target if reduced else move_toward(s.shift,target,15)
		at.x+=s.shift
		# Keep slot numbers readable through face-offs, especially in pairs.
		for j in i:
			var neighbor=tag_spots[j]
			if absf(neighbor.x-at.x)<43 and absf(neighbor.y-at.y)<31:
				at.x=neighbor.x+(44 if at.x>=neighbor.x else -44)
		at.x=clampf(at.x,40,1240)
		tag_spots[i]=at
		s.badge.position=at

func _draw():
	for i in n:
		var s=skaters[i]
		var at=s.b.position
		draw_circle(at+Vector2(0,14),30,Color("172c4a99"))
		draw_arc(at,35,0,TAU,36,COLORS[i%2],4,true)
		var local=not cpu(i)
		var dir=s.dir
		var tone=COLORS[i%2]
		if s.lock>0 and not reduced:
			var behind=-s.v.normalized()
			var cross=behind.orthogonal()
			var length=62*s.lock/.18
			for j in 3:
				var p=at+behind*29+cross*(j-1)*15
				draw_line(p,p+behind*(length+(9 if j==1 else 0)),tone,5,true)
		if local:
			var angle=TAU*(1-s.dash/1.6)
			draw_arc(at,41,0,TAU,36,INK,5,true)
			draw_arc(at,41,-PI*.5,-PI*.5+angle,36,tint(i),3,true)
			if s.kick<=.10 and at.distance_squared_to(pizza.position)<12100 and serve<=0:
				# Neutral kick aims at the net. A buffered kick has already
				# captured its direction, including a neutral stick.
				var aim=s.aim if s.queue>0 else s.input
				dir=pizza.position.direction_to(Vector2(1200 if i%2==0 else 80,390)) if aim.length()<.22 else aim.normalized()
				tone=CREAM if s.lock>0 or hot else LIME
				draw_arc(at,49,-PI*.16,PI*1.16,28,tone,4,true)
				var mark=(pizza.position+dir*64).clamp(Vector2(19,111),Vector2(1261,652))
				draw_set_transform(mark,dir.angle(),Vector2.ONE*1.4)
				draw_colored_polygon(pointer,INK)
				draw_set_transform(mark,dir.angle())
				draw_colored_polygon(pointer,tint(i))
				draw_set_transform(Vector2.ZERO)
		draw_set_transform(at+dir*44,dir.angle())
		draw_colored_polygon(pointer,tone)
		draw_set_transform(Vector2.ZERO)
		var side=1-i%2*2
		var badge=at+Vector2(side*35,25)
		draw_circle(badge,16,INK)
		word(badge.x,badge.y,"A" if i%2==0 else "B",20,COLORS[i%2])
		if s.kick>.3:
			var ratio=(s.kick-.30)/.18
			var reach=93 if reduced else 111-ratio*37
			draw_arc(at,reach,s.shot.angle()-.78,s.shot.angle()+.78,20,Color(INK,ratio),9,true)
			draw_arc(at,reach,s.shot.angle()-.78,s.shot.angle()+.78,20,Color(PAPER,ratio),5,true)
	if pizza:
		if not reduced and length_used>1 and pizza.linear_velocity.length_squared()>275000:
			var color=HEAT if fast else (COLORS[last_touch%2] if last_touch>=0 else CREAM)
			for i in range(1,length_used):
				var weight=1.0-i/float(HISTORY)
				var a=trail[(tip-i+1+HISTORY)%HISTORY]
				var b=trail[(tip-i+HISTORY)%HISTORY]
				draw_line(b,a,Color(color,.17+.63*weight),weight*(40 if fast else 27),true)
				if fast:
					draw_line(b,a,Color(CREAM,weight),weight*15,true)
		draw_circle(pizza.position,42,Color("ff5222ca") if hot else Color("ffcb5b66"))
		draw_arc(pizza.position,40,0,TAU,36,Color("fff7a4"),3,true)
	word(310,158,"TEAM  A     >>>",28,COLORS[0],254,true,5)
	word(970,158,"<<<     TEAM  B",28,COLORS[1],254,true,5)
	var cue="STICK NEUTRAL   +   A      /      AUTO-AIM" if elapsed<10 else "X   +   A      /      POWER KICK"
	word(640,681,banner if whistle>0 else cue,24,LIME if whistle>0 else PAPER,640,true,4)

func _draw_contact():
	for i in n:
		var s=skaters[i]
		var dx=s.badge.position.x-s.b.position.x
		if absf(dx)>23:
			var start=s.badge.position+Vector2(0,8)
			var end=s.b.position+Vector2(signf(dx)*17,-47 if n<=4 else -34)
			contact.draw_line(start,end,INK,5,true)
			contact.draw_line(start,end,tint(i),2,true)
	if mark_time>0:
		var fade=smoothstep(0,.14,mark_time)
		var scale0=.65 if reduced else (1.3 if mark_power else .94)*(.71+.38*fade)
		contact.draw_set_transform(mark_at,mark_angle,Vector2.ONE*scale0)
		contact.draw_colored_polygon(kick_mark,Color(INK,fade))
		contact.draw_set_transform(mark_at,mark_angle,Vector2.ONE*scale0*.8)
		contact.draw_colored_polygon(kick_mark,Color(HEAT if mark_power else mark_color,fade))
		contact.draw_set_transform(mark_at,mark_angle,Vector2.ONE*scale0*.49)
		contact.draw_colored_polygon(kick_mark,Color(CREAM,fade))
		contact.draw_set_transform(Vector2.ZERO)
	if whistle>.68:
		var t=(1.12-whistle)/.44
		var side=1 if goal_team==1 else -1
		var radius=63 if reduced else 34+72*smoothstep(0,1,t)
		var center=goal_at
		var angle=PI if side<0 else 0.0
		contact.draw_arc(center,radius,angle-1.42,angle+1.42,23,Color(COLORS[goal_team],1-t),9,true)
		contact.draw_arc(center,radius*.79,angle-1.31,angle+1.31,17,Color(PAPER,1-t),5,true)
