extends "res://core/arena.gd"

const AQUA=Color("69fff1")
const GOLD=Color("ffdc53")
const GOAL=6
const GATES=[478.0,1046.0,1727.0,2338.0]
const CALLS=["Airport?","No tips.","I'm late!","Five stars?","No turns!"]
var route:=Curve2D.new()
var circuit:=0.0
var cabs:Array[CharacterBody2D]=[]
var drivers:Array[Dictionary]=[]
var clients:Array=[]
var passengers:Array=[]
var skid_marks:Array=[]
var tag_spots:Array[Vector2]=[]
var ramps:Array[Vector2]=[]
var leading=-1

static func info() -> Dictionary:
	return {
		"id":"taxi","title":"Totally Legal Taxi","mode":"Free","min":2,"max":8,
		"duration":50,"tagline":"Your fare includes one free scream.",
		"rules":["Point to drive clockwise. Follow arrows.",
			"Pass IN to load, then OUT to deliver.",
			"Hit boost strips. First to 6 fares wins!"],
		"controls":["Point to drive","Boost","Brake"],
		"roles":["Driver"],"metric":"FARES",
		"assets":["res://games/taxi/bg.svg","res://games/taxi/car.svg","res://games/taxi/lights.svg","res://games/taxi/boost.svg"],
		"color":"56e1df"
	}

func begin() -> void:
	picture(info().assets[0],self,Vector2(640,360)).z_index=-5
	route.bake_interval=4.0
	route.add_point(Vector2(237,220))
	var corners=[Vector2(1043,326),Vector2(1043,477),Vector2(237,477),Vector2(237,326)]
	for turn in 4:
		for k in 13:
			var theta=(turn-1+k/12.0)*PI*.5
			route.add_point(corners[turn]+Vector2.from_angle(theta)*106)
	circuit=route.get_baked_length()
	# Outer or inner lane changes on each heat. Cut the corner or take
	# the boost, but be ready to turn and don't pin another car at the wall.
	for strip in 2:
		var p=Vector2(865,220) if strip==0 else Vector2(448,583)
		p.y+=[-48,0,48].pick_random()
		ramps.append(p)
		var spr=picture(info().assets[3],self,p)
		spr.flip_h=strip==1
		spr.z_index=-2
	var grid=range(n)
	grid.shuffle()
	for i in n:
		var b=CharacterBody2D.new()
		b.motion_mode=CharacterBody2D.MOTION_MODE_FLOATING
		b.collision_layer=4
		b.collision_mask=4
		b.position=Vector2(536-95*floori(grid[i]/3.0),220+62*((grid[i]%3)-1))
		var shape=CollisionShape2D.new()
		shape.shape=CircleShape2D.new()
		shape.shape.radius=28
		b.add_child(shape)
		add_child(b)
		cabs.append(b)
		var chassis=Node2D.new()
		b.add_child(chassis)
		picture(info().assets[1],chassis,Vector2.ZERO).modulate=tint(i)
		picture(info().assets[2],chassis,Vector2.ZERO)
		var rig=actor(i,b,Vector2(-6,13),.50,false)
		rig.pose("portrait",0)
		var stamp=tag(i,b,Vector2(0,-39))
		stamp.scale=Vector2.ONE*.85
		var distance=route.get_closest_offset(b.position)
		drivers.append({"rig":rig,"car":chassis,"badge":stamp,
			"angle":0.0,"cool":0.0,"turbo":0.0,"bump":0.0,"progress":distance,
			"offset":distance,"gate":0,"wrong":0.0,"speed":randf_range(.96,1.04),
			"lane":(1-(grid[i]%3))*42.0,"swerve":0.0,
			"passenger":0.0,"seat":Vector2.ZERO,"boarding":false,"ramp":-1})
		var fare=actor((i+1)%n,self,Vector2.ZERO,.42,false)
		fare.z_index=9
		fare.hide()
		passengers.append(fare)
	for k in 2:
		var pos=Vector2(712,419) if k==0 else Vector2(561,448)
		clients.append(actor((k*2+1)%n,self,pos,.57,false))
	_markers()
	status="CLOCKWISE    •    FIRST TO 6 FARES"

func _point(offset:float) -> Vector2:
	return route.sample_baked(fposmod(offset,circuit))
func _normal(offset:float) -> Vector2:
	return (_point(offset+4)-_point(offset-4)).normalized().orthogonal()

func _bot(i:int) -> Vector2:
	var d=drivers[i]
	var ahead=d.offset+77+difficulty*7
	var lane=d.lane+sin(elapsed*1.6+i)*16+d.swerve
	for k in ramps.size():
		var horizontal=ramps[k].x-cabs[i].position.x
		var forward=horizontal*(1 if k==0 else -1)
		if forward>0 and forward<212 and absf(ramps[k].y-cabs[i].position.y)<82+difficulty*14:
			lane=lerpf(lane,(ramps[k]-_point(ahead)).dot(_normal(ahead)),.44+.17*difficulty)
	var aim=_point(ahead)+_normal(ahead)*clampf(lane,-52,52)
	return cabs[i].position.direction_to(aim)

func _drive(i:int,dt:float):
	var b=cabs[i]
	var d=drivers[i]
	for key in ["cool","turbo","bump"]:
		d[key]=maxf(0,d[key]-dt)
	d.swerve=move_toward(d.swerve,0,dt*74)
	var steer=stick(i)
	var boost=tap(i)
	var brake=held(i,"x")
	var top=325.0
	if cpu(i):
		steer=_bot(i)
		boost=absf(steer.x)>.95 and absf(steer.angle_to(Vector2.from_angle(d.angle)))<.17
		brake=false
		top*=d.speed*(.68+difficulty*.125)
	if boost and d.cool<=0 and steer.length()>.1:
		d.cool=3.0
		d.turbo=.62
		sfx("dash",.6)
	var turning=0.0
	if steer.length()>.1:
		turning=angle_difference(d.angle,steer.angle())
		d.angle+=clampf(turning,-1,1)*minf(1,dt*(12.5 if brake else 7.6))
	if brake:
		d.turbo=0
	if not cpu(i) and absf(steer.length())>.1:
		# Gentle corner assistance only while the driver points with traffic.
		var tangent=b.position.direction_to(_point(d.offset+114))
		if steer.normalized().dot(tangent)>.42:
			# Cardinal stick / D-pad turns need slightly more help than
			# smooth analog input, especially at the inside curb.
			var cardinal=absf(steer.x*steer.y)<.025
			d.angle=lerp_angle(d.angle,tangent.angle(),dt*(4.7 if cardinal else 2.7))
	var max_speed=top*(1.60 if d.turbo>0 else 1.0)*(.28 if brake else 1)
	var forward=Vector2.from_angle(d.angle)
	var target=forward*steer.length()*max_speed
	b.velocity=b.velocity.move_toward(target,dt*(1940 if brake else 1220))
	if absf(turning)>.6 and b.velocity.length()>200 and not reduced:
		skid_marks.append([b.position-forward*28,d.angle,1.0])
	var hit=b.move_and_collide(b.velocity*dt)
	if hit!=null:
		var other=hit.get_collider()
		var normal=hit.get_normal()
		var impact=maxf(0.0,(other.velocity-b.velocity).dot(normal))
		b.velocity=b.velocity.slide(normal)+normal*maxf(45,impact*.32)
		other.velocity-=normal*(impact*.55)
		# Separate nose-to-tail contacts laterally. This lets a driver get
		# around a stopped taxi without launching it down the straight.
		var tangent=normal.orthogonal()
		var inward=_point(d.offset)-b.position
		var side=signf(inward.dot(tangent))
		if side==0:
			side=1.0 if i%2 else -1.0
		b.velocity+=tangent*side*clampf(impact*.39,28,133)
		other.velocity-=tangent*side*minf(59,impact*.18)
		d.swerve=-92.0 if _normal(d.offset).dot(normal)<0 else 92.0
		if d.bump<=0 and impact>115:
			d.bump=.4
			sfx("hit",.65)
			burst(b.position,GOLD,4)
	var offset=route.get_closest_offset(b.position)
	var center=_point(offset)
	var push=b.position-center
	if push.length()>74:
		var normal=push.normalized()
		b.position=center+normal*74
		b.velocity=b.velocity.slide(normal)*.88-normal*55
		d.turbo=0.0
		if d.bump<=0:
			d.bump=.40
			burst(b.position,GOLD,4)
			sfx("near",.5)
	var change=wrapf(offset-d.offset,-circuit*.5,circuit*.5)
	d.progress+=change
	d.offset=offset
	for k in ramps.size():
		var strip_id=2*floori(d.progress/circuit)+k
		if d.ramp>=strip_id or change<=0 or brake:
			continue
		var dst=b.position-ramps[k]
		if absf(dst.x)<35 and absf(dst.y)<34:
			d.ramp=strip_id
			d.turbo=maxf(.44,d.turbo)
			d.cool=maxf(0,d.cool-.55)
			burst(b.position,Color("65ffa2"),6)
			sfx("zip",.42 if cpu(i) else .75)
	if change<-.7:
		d.wrong=minf(1,d.wrong+dt*1.5)
	else:
		d.wrong=maxf(0,d.wrong-dt*2)
	d.car.rotation=d.angle
	d.rig.position=forward*1+Vector2(0,12+sin(elapsed*17+i)*1.5)
	d.rig.pose("portrait",elapsed,1 if forward.x>=0 else -1)
	if d.progress>=GATES[d.gate%4]+floori(d.gate/4.0)*circuit:
		if d.gate%2==0:
			sfx("pickup",.65)
			if not cpu(i):
				popup(b.position-Vector2(0,64),CALLS.pick_random(),GOLD)
		else:
			scores[i]+=1
			sfx("score",.7)
			burst(b.position,tint(i),6)
		d.boarding=d.gate%2==0
		d.passenger=.43 if not reduced else .18
		var place=clients[0 if d.gate%4==0 else 1].position-Vector2(0,20)
		d.seat=place if d.boarding else b.position
		d.gate+=1
	_passenger(i,dt)

func _passenger(i:int,dt:float):
	var d=drivers[i]
	var person=passengers[i]
	var front=Vector2.from_angle(d.angle)
	var backseat=cabs[i].position-front*28+Vector2(0,6)
	person.visible=d.passenger>0 or d.boarding
	if not person.visible:
		return
	person.pose("jump" if d.passenger>0 else "portrait",elapsed,1 if front.x>0 else -1)
	if d.passenger>0:
		d.passenger=maxf(0,d.passenger-dt)
		var u=1.0-d.passenger/(.18 if reduced else .43)
		var dest=backseat if d.boarding else Vector2(820 if d.gate%4==2 else 457,402)
		person.position=d.seat.lerp(dest,u)-Vector2(0,sin(u*PI)*64-22)
		person.scale=Vector2.ONE*(.36+sin(u*PI)*.21)
		if d.passenger==0.0 and not d.boarding:
			burst(dest,AQUA,4)
	else:
		person.position=backseat
		person.scale=Vector2.ONE*.32

func _markers():
	tag_spots.clear()
	for i in n:
		var d=drivers[i]
		var b=cabs[i]
		var bestcost=INF
		var best=Vector2.ZERO
		for candidate in [Vector2(0,-42),Vector2(0,73),Vector2(-52,-22),Vector2(52,-22),Vector2(-46,56),Vector2(46,56)]:
			var trial=b.position+candidate
			if trial.y<126 or trial.y>700 or trial.x<28 or trial.x>1252:
				continue
			var cost=candidate.length()
			for p in tag_spots:
				if absf(p.x-trial.x)<41 and absf(p.y-trial.y)<38:
					cost+=220
			for c in cabs:
				if c!=b and c.position.distance_to(trial-Vector2(0,13))<51:
					cost+=65
			if cost<bestcost:
				bestcost=cost
				best=trial
		d.badge.position=best-b.position
		tag_spots.append(best)

func step(dt:float) -> void:
	for j in range(skid_marks.size()-1,-1,-1):
		skid_marks[j][2]-=dt
		if skid_marks[j][2]<=0:
			skid_marks.remove_at(j)
	for i in n:
		_drive(i,dt)
	_markers()
	leading=0
	for i in range(1,n):
		if drivers[i].progress>drivers[leading].progress:
			leading=i
	status="CLOCKWISE    •    FIRST TO 6 FARES" if scores.max()<5 else "FINAL FARE    •    P%d LEADS"%(leading+1)
	for k in clients.size():
		clients[k].pose("emote",elapsed,1-k*2)
	if scores.max()>=GOAL or left<=0:
		if scores.max()==0:
			finish([],"No fares. The bus was faster.")
			return
		var best=leaders()
		best.sort_custom(func(i,j): return drivers[i].progress>drivers[j].progress)
		var winner=best[0]
		finish([winner],"P%d earned %d fares. Zero receipts."%[winner+1,scores[winner]])

func _draw():
	if circuit<=0:
		return
	for mark in skid_marks:
		draw_set_transform(mark[0],mark[1])
		for side in [-16,16]:
			draw_line(Vector2(-9,side),Vector2(9,side),Color(0,0,.03,mark[2]*.28),3,true)
	draw_set_transform(Vector2.ZERO)
	for k in GATES.size():
		var p=_point(GATES[k])
		var col=GOLD if k%2==0 else AQUA
		var normal=_normal(GATES[k])
		var shift=(6.0*sin(elapsed*4)) if not reduced else 0.0
		for s in [-13,13]:
			draw_line(p-normal*98+normal.orthogonal()*s,p+normal*98+normal.orthogonal()*s,col,4,true)
		draw_line(p-normal*98,p+normal*98,Color(col,.16),23,true)
		for side in [-1,1]:
			var where=p+normal*side*82
			tile(where.x-34,where.y-16,68,32,INK,col,3,7)
			label_at(where,"IN" if k%2==0 else "OUT",20,col,0)
		var arrow=-normal.orthogonal()
		for q in [-1,1]:
			var center=p+normal*q*35+arrow*shift
			draw_polyline(PackedVector2Array([center-arrow*7+normal*10,center+arrow*4,center-arrow*7-normal*10]),col,5,true)
	if leading>=0 and elapsed>2.0:
		word(640,389,"P%d"%(leading+1),28,tint(leading),74,true,2)
		word(640,416,"LEADS",20,GOLD,72,true,2)
	else:
		word(640,390,"NIGHT",22,AQUA,74,true,2)
		word(640,415,"FARES",22,GOLD,72,true,2)
	for i in n:
		var d=drivers[i]
		var p=cabs[i].position
		var front=Vector2.from_angle(d.angle)
		var right=front.orthogonal()
		draw_line(p-front*28+Vector2(0,6),p+front*27+Vector2(0,6),Color("0c071a88"),52,true)
		for side in [-19,19]:
			var lamp=p+front*36+right*side
			var tip=lamp+front*74
			draw_colored_polygon(PackedVector2Array([lamp,tip-right*28,tip+right*28]),Color("fffcbb21"))
			if d.turbo>0:
				draw_line(lamp-front*76,lamp-front*109,AQUA,8,true)
				draw_line(lamp-front*76,lamp-front*105,Color.WHITE,3,true)
		if d.wrong>.6:
			label_at(p+Vector2(0,58),"TURN!",20,GOLD)
		if d.gate%2==1:
			var spot=p+Vector2(38,-26)
			draw_circle(spot,14,INK)
			draw_circle(spot,11,GOLD)
			label_at(spot,"$",18,INK,0)
		if d.cool>0:
			draw_line(p+Vector2(-22,38),p+Vector2(22,38),INK,6)
			draw_line(p+Vector2(-22,38),p+Vector2(-22+44*(1-d.cool/3),38),tint(i),4)
