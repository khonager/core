extends "res://core/arena.gd"
# The hose, sprites, and target checks share one bearing. Ghosts keep their
# own inertia plus a separate velocity from the suction, even after escape.
const PATH="res://games/vacuum/"
const HUB=Vector2(640,436)
const AQUA=Color("69ffde")
const PINK=Color("ff637b")
const GOLD=Color("ffdb65")
const TURN=3.86
const LUNGE=.24
const RELOAD=2.2
const WASH=5.75
const POWER=4.35
const FLOW=.91
const REAPPEAR=1.22
const CATCH=134.0
const SLOTS=[0,1,-1,2,-2,3,-3]
var ghosts=[]
var motor
var nozzle
var rider
var solo_tag
var sock
var sock_from=HUB
var sock_time=0.0
var cone:=PackedVector2Array()
var aim=Vector2.RIGHT
var bearing=0.0
var suction=false
var gulp=0.0
var empty_time=1.22
var filter_time=2.60
var overdrive=0.0
var turbo_wait=0.0
var clogged=0.0
var screen=0.0
var caught=0
var goal=5
var thought=0.0
var target=-1
var active_motor=false
var tag_spots:=PackedVector2Array()
var air_time=0.0
var lock=0.0
var motor_hint=Vector2.RIGHT

static func info()->Dictionary:
	return {"id":"vacuum","title":"Vacuum of Doom","mode":"Solo","min":4,"max":8,
		"duration":36,"tagline":"For best results, remove all souls.",
		"objective":"Vacuum hits its catch goal or ghosts win on time.",
		"rules":["Aim the hose. Hold A to catch ghosts.",
			"Ghosts dash out of the suction.",
			"Throw socks in the cone to clog it."],
		"controls":["Aim / Float","Pull / Dash","Turbo / Sock"],
		"roles":["Ghost","Vacuum"],"metric":"CLOGS","score_labels":["CLOGS","CATCH"],"prop":PATH+"motor.svg",
		"assets":[PATH+"bg.svg",PATH+"motor.svg",PATH+"nozzle.svg",PATH+"sock.svg",PATH+"wisp.svg"],
		"color":"6cebc9"}

func begin():
	goal=5+int((n-4)/2)
	# More ghosts bring a larger supply of socks. A wider bag empties
	# faster and keeps the filter up longer after each obstruction.
	empty_time=1.22-maxi(0,n-5)*.102
	filter_time=2.60+maxi(0,n-5)*.316
	cone.resize(31)
	tag_spots.resize(n)
	picture(PATH+"bg.svg",self,Vector2(640,360)).z_index=-12
	nozzle=picture(PATH+"nozzle.svg",self,HUB+Vector2(89,0),.78)
	nozzle.z_index=2
	motor=picture(PATH+"motor.svg",self,HUB,.82)
	motor.z_index=3
	rider=actor(solo,self,HUB-Vector2(0,41),.97,false)
	rider.z_index=1
	solo_tag=tag(solo,self,HUB-Vector2(0,168))
	sock=picture(PATH+"sock.svg",self,HUB,.59)
	sock.z_index=15
	sock.hide()
	var j=0
	for i in n:
		if i==solo:
			ghosts.append({})
			continue
		var b=CharacterBody2D.new()
		b.motion_mode=CharacterBody2D.MOTION_MODE_FLOATING
		b.collision_layer=0
		b.collision_mask=0
		b.position=_start(j)
		b.z_index=6
		add_child(b)
		var wisp=picture(PATH+"wisp.svg",b,Vector2(0,8),.69 if n<=5 else .56)
		var rig=actor(i,b,Vector2.ZERO,.81 if n<=5 else .68,false)
		var marker=tag(i,b,Vector2(0,-108 if n<=5 else -92))
		marker.scale=Vector2.ONE*.89
		ghosts.append({"b":b,"rig":rig,"wisp":wisp,"tag":marker,"row":j,
			"move":Vector2.ZERO,"drift":Vector2.ZERO,"pull":Vector2.ZERO,
			"side":1.0 if b.position.x<640 else -1.0,"sense":.18+j*.064,
			"dash":0.0,"heading":Vector2.RIGHT,"cool":0.0,"sock":0.0,"immune":0.0,"grip":0.0,
			"wait":0.0,"dash_buffer":0.0,"sock_buffer":0.0})
		j+=1
	_update_title()

func _start(j:int):
	var angle=.23+TAU*j/(n-1)+caught*.8
	return HUB+Vector2(cos(angle)*497,sin(angle)*176)

func _inside(at:Vector2)->bool:
	return aim.dot(HUB.direction_to(at))>(.74 if overdrive>0 else .842)

func _control_motor(dt):
	thought-=dt
	if thought<=0 or target<0 or ghosts[target].wait>0:
		thought=randf_range(.12,.23)-.032*difficulty
		var best=INF
		for i in n:
			if i==solo or ghosts[i].wait>0:
				continue
			var g=ghosts[i]
			var offset=g.b.position-HUB
			var cost=offset.length()+absf(offset.angle_to(aim))*132+g.immune*345
			if i==target:
				cost-=68
			if cost<best:
				best=cost
				target=i
		if target<0:
			return Vector2.RIGHT
		var prey=ghosts[target]
		var path=prey.b.position+prey.b.velocity*(.04+.045*difficulty)
		var wobble=.32-.105*difficulty
		motor_hint=HUB.direction_to(path).rotated(randf_range(-wobble,wobble))
	return motor_hint

func _drive(dt):
	gulp=maxf(0,gulp-dt)
	overdrive=maxf(0,overdrive-dt)
	turbo_wait=maxf(0,turbo_wait-dt)
	clogged=maxf(0,clogged-dt)
	screen=maxf(0,screen-dt)
	lock=maxf(0,lock-dt)
	var axis=stick(solo)
	var pull=held(solo) or tap(solo)
	var turbo=tap(solo,"x")
	var robot=cpu(solo)
	if robot:
		axis=_control_motor(dt)
		pull=elapsed>.68
		turbo=pull and elapsed>1.24 and target>=0 and _inside(ghosts[target].b.position)
	if axis.length()>.15:
		var rate=(2.19+.42*difficulty) if robot else TURN
		if not pull:
			rate*=1.48
		bearing=rotate_toward(bearing,axis.angle(),rate*dt)
		aim=Vector2.from_angle(bearing)
	if turbo:
		lock=.17
	if lock>0 and turbo_wait<=0 and clogged<=0 and gulp<=0:
		lock=0.0
		turbo_wait=POWER
		overdrive=FLOW
		sfx("charge",.86)
	var next=(pull or overdrive>0) and clogged<=0 and gulp<=0
	if next and not suction:
		sfx("airlock",.68)
	suction=next
	active_motor=active_motor or suction
	if suction:
		air_time+=dt
	nozzle.position=HUB+aim*90
	nozzle.rotation=bearing
	nozzle.modulate=Color("b29bb1") if clogged>0 else (Color("ffb873") if overdrive>0 else Color.WHITE)
	motor.position=HUB+Vector2(0,0 if reduced else sin(elapsed*8)*(3 if suction else 1.5))
	motor.rotation=0 if reduced else (.12*sin(elapsed*15) if clogged>0 else -.061*aim.x)
	rider.pose("stumble" if clogged>0 else ("win" if overdrive>0 else "hold"),elapsed,signf(aim.x))
	rider.position=motor.position-Vector2(0,41)

func _bot(g,dt:float):
	g.sense-=dt
	var dash=false
	var toss=false
	if g.sense<=0:
		g.sense=randf_range(.22,.44)-difficulty*.068
		var pos=g.b.position
		var out=HUB.direction_to(pos)
		var turn=signf(aim.cross(out))
		if turn==0:
			turn=1.0
		var away=-out.orthogonal()*turn
		var risk=suction and aim.dot(out)>.77
		if risk:
			g.move=(away*.82+out*.56).normalized()
			toss=screen<=0 and g.sock<=0 and randf()<.22+difficulty*.13
			dash=not toss and g.cool<=0 and randf()<.31+difficulty*.15
		else:
			var sign0=1 if g.row%2==0 else -1
			g.move=(out*.23+out.orthogonal()*sign0*.88).normalized()
		if pos.y<266 and g.move.y<0 or pos.y>606 and g.move.y>0:
			g.move.y*=.17
			g.move.x=signf(pos.x-HUB.x)
		if absf(pos.x-HUB.x)>495 and absf(g.move.y)<.55:
			g.move.y=turn
	return [g.move,dash,toss]

func _eat(i:int):
	var g=ghosts[i]
	caught+=1
	scores[solo]=caught
	gulp=empty_time
	suction=false
	overdrive=0
	g.wait=REAPPEAR
	g.grip=0.0
	g.dash=0
	g.pull=Vector2.ZERO
	g.drift=Vector2.ZERO
	burst(g.b.position,PINK,12)
	popup(HUB+Vector2(0,109),"P%d  VACUUMED!"%(i+1),GOLD)
	sfx("chomp")

func _jam(i:int):
	var g=ghosts[i]
	g.sock=WASH
	g.sock_buffer=0
	scores[i]+=1
	sock_time=.31
	sock_from=g.b.position-Vector2(0,32)
	sock.show()
	clogged=1.17
	screen=filter_time
	overdrive=0
	suction=false
	popup(HUB+Vector2(0,100),"P%d  CLOG!"%(i+1),AQUA)
	burst(nozzle.position,AQUA,12)
	sfx("zip")
	sfx("groan",.92)

func _float(i,dt):
	var g=ghosts[i]
	var b=g.b
	g.immune=maxf(0,g.immune-dt)
	g.sock=maxf(0,g.sock-dt)
	g.cool=maxf(0,g.cool-dt)
	g.dash=maxf(0,g.dash-dt)
	g.sock_buffer=maxf(0,g.sock_buffer-dt)
	g.dash_buffer=maxf(0,g.dash_buffer-dt)
	if g.wait>0:
		g.wait=maxf(0,g.wait-dt)
		if g.wait>0:
			var shrink=clampf(1-(REAPPEAR-g.wait)*6,0,1)
			b.visible=shrink>.06
			g.tag.hide()
			if not reduced and b.visible:
				b.position=b.position.lerp(HUB,.23)
				b.scale=Vector2.ONE*shrink
			return
		b.position=_start(g.row)
		b.scale=Vector2.ONE
		b.reset_physics_interpolation()
		b.show()
		g.tag.show()
		g.immune=1.3
		g.cool=0
	var move=stick(i)
	var dash=tap(i)
	var toss=tap(i,"x")
	if cpu(i):
		var action=_bot(g,dt)
		move=action[0]
		dash=action[1]
		toss=action[2]
	if dash:
		g.dash_buffer=.15
	if toss:
		g.sock_buffer=.24
	var exposed=suction and _inside(b.position) and g.immune<=0
	if exposed and g.sock_buffer>0 and g.sock<=0 and screen<=0:
		_jam(i)
		exposed=false
	if g.dash_buffer>0 and g.cool<=0:
		g.dash_buffer=0
		g.cool=RELOAD
		g.dash=LUNGE
		g.heading=move.normalized() if move.length()>.15 else HUB.direction_to(b.position)
		g.pull=Vector2.ZERO
		sfx("dash",.49)
	var speed=198.0 if not cpu(i) else 152+16*difficulty
	g.drift=g.drift.move_toward(move.limit_length()*speed,dt*925)
	var out=HUB.direction_to(b.position)
	if g.dash>0:
		g.drift=g.heading*491
		exposed=false
	if exposed:
		var force=(523 if overdrive>0 else 334)+maxi(0,n-5)*7
		g.pull=g.pull.move_toward(-out*force,dt*(1390 if overdrive>0 else 795))
	else:
		g.pull=g.pull.move_toward(Vector2.ZERO,dt*1560)
	var push=Vector2.ZERO
	for j in n:
		if j==solo or j==i or ghosts[j].wait>0:
			continue
		var d=b.position-ghosts[j].b.position
		if d.length_squared()<4900:
			push+=d.normalized()*(70-d.length())*2.65
	b.velocity=g.drift+g.pull+push.limit_length(100)
	b.move_and_slide()
	b.position=b.position.clamp(Vector2(86,246),Vector2(1194,625))
	var radius=HUB.distance_to(b.position)
	if radius<CATCH and exposed and _inside(b.position):
		g.grip+=dt
		if g.grip>=.19:
			_eat(i)
			return
	else:
		g.grip=0.0
	if radius<CATCH:
		b.position=HUB+HUB.direction_to(b.position)*CATCH
	if absf(g.drift.x)>25:
		g.side=signf(g.drift.x)
	var state="stumble" if exposed else ("jump" if g.dash>0 else ("ride" if g.drift.length()>63 else "idle"))
	g.rig.pose(state,elapsed,g.side)
	var bob=0 if reduced else 5*sin(elapsed*4+i)
	g.rig.position.y=bob
	g.wisp.position.y=5+bob
	g.rig.rotation=0 if reduced else clampf(b.velocity.x*.00044,-.22,.22)
	g.wisp.modulate=PINK if exposed else Color.WHITE

func _spread():
	var used=0
	for i in n:
		if i==solo or ghosts[i].wait>0:
			continue
		var g=ghosts[i]
		var at=g.b.position-Vector2(0,108 if n<=5 else 92)
		at.y=maxf(at.y,141)
		if absf(at.x-640)<252 and at.y<192:
			at.y=194
			at.x+=56 if at.x>640 else -56
		var best=INF
		for slide in SLOTS:
			var p=at+Vector2(45*slide,0)
			if p.x<32 or p.x>1248:
				continue
			var cost=absf(slide)
			for j in used:
				if absf(tag_spots[j].x-p.x)<43 and absf(tag_spots[j].y-p.y)<37:
					cost+=90
			if p.y<191 and absf(p.x-640)<252:
				cost+=180
			if absf(solo_tag.position.x-p.x)<48 and absf(solo_tag.position.y-p.y)<39:
				cost+=90
			if cost<best:
				best=cost
				tag_spots[used]=p
		g.tag.position=tag_spots[used]-g.b.position
		used+=1

func _update_title():
	var text="EMPTYING BAG" if gulp>0 else "CLOGGED!" if clogged>0 else ("TURBO!" if overdrive>0 else ("FILTER ON" if screen>0 else ("DASH OR SOCK!" if suction else "AIM & PULL")))
	status="P%d VACUUM    •    %d / %d CAUGHT    •    %s"%[solo+1,caught,goal,text]

func step(dt):
	_drive(dt)
	for i in n:
		if i!=solo:
			_float(i,dt)
	if sock.visible:
		sock_time=maxf(0,sock_time-dt)
		var t=1-sock_time/.31
		sock.position=sock_from.lerp(nozzle.position+aim*33,t)
		sock.rotation=0 if reduced else TAU*t
		sock.visible=clogged>0
	_spread()
	_update_title()
	if caught>=goal:
		finish([solo],"P%d cleaned up %d ghosts!"%[solo+1,caught])
	elif left<=0:
		var crew=range(n).filter(func(i):return i!=solo)
		finish(crew if active_motor else [],"Ghosts survived! %d / %d caught."%[caught,goal] if active_motor else "The vacuum stayed unplugged.")

# Cut the light at the carpet edge, including under the upper HUD. The
# same cone angle drives the wind and the live catch and clog tests.
func _edge(ray:Vector2)->Vector2:
	var dx=582/maxf(.0001,absf(ray.x))
	var dy=(239 if ray.y>=0 else 238)/maxf(.0001,absf(ray.y))
	return HUB+ray*minf(dx,dy)

func _draw():
	if not motor:
		return
	var color=AQUA if not suction else (GOLD if overdrive>0 else PINK)
	var spread=.738 if overdrive>0 else .569
	if gulp>0:
		draw_arc(HUB,112,-PI/2,TAU*gulp/empty_time-PI/2,46,PINK,8,true)
	elif clogged<=0:
		cone[0]=HUB
		for j in 30:
			cone[j+1]=_edge(aim.rotated(spread*(2.0*j/29-1)))
		draw_colored_polygon(cone,Color(color,.24 if suction else .09))
		for side in [-1,1]:
			var edge=aim.rotated(spread*side)
			draw_line(HUB+edge*75,_edge(edge),Color(color,.75),4,true)
		if suction:
			for j in 6:
				var t=fposmod(.16667*j+(0 if reduced else air_time*.71),1)
				var reach=HUB.distance_to(_edge(aim))-36
				var r=lerpf(reach,114,t)
				var mid=HUB+aim*r
				var extent=minf(67,r*.33)
				var wing=aim.orthogonal()*extent
				for side in [-1,1]:
					var end=mid+wing*side+aim*42
					draw_line(mid,end.clamp(Vector2(60,199),Vector2(1220,675)),Color(color,.25+.55*t),5,true)
	draw_arc(HUB,111,-PI/2,TAU*(1-turbo_wait/POWER)-PI/2,46,GOLD,5,true)
	if screen>0 and clogged<=0:
		draw_arc(HUB,119,0,TAU,46,AQUA,6,true)
	for i in n:
		if i==solo or ghosts[i].wait>0:
			continue
		var g=ghosts[i]
		var p=g.b.position
		draw_set_transform(p+Vector2(0,15),0,Vector2(1,.35))
		draw_circle(Vector2.ZERO,40,Color("100c29c9"))
		draw_arc(Vector2.ZERO,40,-PI/2,TAU*(1-g.cool/RELOAD)-PI/2,30,tint(i),7,true)
		draw_set_transform(Vector2.ZERO)
		if g.grip>0:
			draw_arc(p-Vector2(0,34),51,-PI/2,TAU*g.grip/.19-PI/2,30,PINK,6,true)
		if g.dash>0 or g.immune>0:
			draw_arc(p-Vector2(0,34),53,0,TAU,24,AQUA,3,true)
		if g.sock<=0:
			draw_texture_rect(sock.texture,Rect2(p.x+28,p.y-39,26,32),false,Color.WHITE if screen<=0 else Color("807595"))
		else:
			draw_arc(p+Vector2(42,-26),11,-PI/2,TAU*(1-g.sock/WASH)-PI/2,18,PINK,4,true)
	tile(411,111,458,49,INK,color,3,12)
	word(507,135,"CATCH %d"%goal,24,color,154,true)
	for i in goal:
		tile(603+i*36,123,27,25,color if i<caught else Color("39243f"),color,2,6)
	word(640,688,"EMPTYING BAG" if gulp>0 else "CLOGGED" if clogged>0 else ("TURBO READY" if turbo_wait<=0 else "TURBO   %0.1f s"%turbo_wait),21,AQUA if clogged>0 else GOLD,244,true,5)
