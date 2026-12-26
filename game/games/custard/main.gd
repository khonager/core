extends "res://core/arena.gd"

# One pie per thrower per serving. The keeper can only read visible flight.
const SERVINGS=7
const PERIOD=4.0
const DEADLINE=2.96
const NET=242.0
const LAUNCH=532.0
const LOW=98.0
const HIGH=1182.0
const GOLD=Color("ffdc71")
const ROSE=Color("ff839a")
const FOAM=Color("fff2ce")
const PIE=preload("res://games/custard/pie.svg")

static func info()->Dictionary:
	return {
		"id":"custard","title":"Custard's Last Stand","mode":"Solo","min":4,"max":8,
		"duration":28,"tagline":"The customer is always ripe.",
		"rules":["Bakers aim left or right. One pie each!",
			"Throw fast or curl it past the tray.","Catcher slides, dashes or holds X wide."],
		"objective":"Bakers need half the pies past the tray.",
		"controls":["Aim / slide","Throw / dash","Curl / widen"],
		"roles":["Baker","Catcher"],"score_labels":["HITS","STOPS"],"metric":"PIES",
		"assets":["res://games/custard/bakery.svg","res://games/custard/pie.svg"],"color":"ffcc66"
	}

var crew=[]
var stations={}
var keeper
var x=640.0
var dash=0.0
var dash_dir=0.0
var reload=0.0
var wide=false
var reaction=0.0
var bot_aim=640.0
var bot_brace=false
var serving=0
var clock=0.0
var target=0
var hits=0
var stops=0
var deliveries=0
var receipt=0.0
var lock=false

func begin():
	picture(info().assets[0],self,Vector2(640,360)).z_index=-4
	crew=range(n).filter(func(i):return i!=solo)
	target=ceili(crew.size()*SERVINGS*.5)
	keeper=actor(solo,self,Vector2(x,NET-12),.84,false)
	for j in crew.size():
		var i=crew[j]
		var home=66.0+(j+.5)*1148.0/crew.size()
		var pie=Sprite2D.new()
		add_child(pie)
		pie.texture=PIE
		pie.z_index=6
		pie.scale=Vector2.ONE*.37
		stations[i]={"home":home,"aim":home,"actor":actor(i,self,Vector2(home,615),.78,false),
			"pie":pie,"fired":false,"resolved":false,"age":0.0,"curve":false,
			"wait":0.0,"goal":home,"result":""}
	serve()

func serve():
	serving+=1
	lock=false
	clock=0.0
	for i in crew:
		var b=stations[i]
		b.aim=b.home
		b.fired=false
		b.resolved=false
		b.pie.visible=false
		b.result=""
		b.wait=randf_range(.42,2.73)
		b.goal=randf_range(LOW,HIGH)
		# Stronger bakers stretch the tray toward the corners. The same
		# aiming speed and shot deadline apply to people and CPU seats.
		if difficulty>0:
			var edge=LOW if b.goal<640 else HIGH
			b.goal=lerpf(b.goal,edge,.16 if difficulty==1 else .34)
		b.curve=randf()<[.21,.38,.51][difficulty]
	if serving>1:
		sfx("ready",.6)
	update_status()

func update_status():
	status="SERVE %d / 7     •     BAKERS   %d / %d HITS     •     P%d   CATCHER     •     %s"%[
		serving,hits,target,solo+1,"THROW!" if clock<DEADLINE else "TRAYS UP!"]

func reach()->float:
	return 110.0+13*(n-4)+(75 if wide else 0)

func flight(b)->float:
	return .72 if b.curve else .46

func point(b,f:float)->Vector2:
	# A curled pie starts by veering away from its destination.
	var line=lerpf(b.home,b.aim,f)
	if b.curve:
		var bend=clampf(1280-b.aim,LOW,HIGH)
		line=lerpf(line,bend,3.2*f*(1.0-f)*(1.0-f))
	return Vector2(line,lerpf(LAUNCH,NET,f))

func read_flight():
	reaction=[.23,.145,.09][difficulty]
	bot_brace=false
	var best=INF
	bot_aim=640
	for i in crew:
		var b=stations[i]
		if not b.fired or b.resolved or b.age<[.178,.166,.105][difficulty]:
			continue
		var remaining=flight(b)-b.age
		var pos=b.pie.position
		var slope=(pos.x-b.home)/maxf(.001,b.age)
		var projected=clampf(pos.x+remaining*slope,LOW,HIGH)
		var cost=remaining+absf(projected-x)*.00036
		if cost<best:
			best=cost
			bot_aim=projected+randf_range(-1,1)*[97,49,18][difficulty]
			bot_brace=remaining<.2 and absf(projected-x)<reach()+60

func slide(dt):
	reaction-=dt
	reload=maxf(0,reload-dt)
	dash=maxf(0,dash-dt)
	receipt=maxf(0,receipt-dt)
	var direction=stick(solo).x
	var burst_now=tap(solo)
	var brace=held(solo,"x")
	if cpu(solo):
		if reaction<=0:
			read_flight()
		direction=clampf((bot_aim-x)/34.0,-1,1)
		burst_now=absf(bot_aim-x)>[420,318,233][difficulty]
		brace=bot_brace
	if burst_now and reload<=0 and absf(direction)>.12:
		dash=.15
		dash_dir=signf(direction)
		reload=.86
		sfx("dash",.72)
	wide=brace and dash<=0
	var speed=direction*(142 if wide else 808) if dash<=0 else dash_dir*1600
	x=clampf(x+dt*speed,64+reach(),1216-reach())
	keeper.position=Vector2(x,NET-12)
	keeper.pose("win" if receipt>0 else ("hold" if wide else ("move" if absf(speed)>1 else "idle")),elapsed,-1 if speed<0 else 1)

func throw_pie(b,curl:bool):
	b.fired=true
	b.curve=curl
	b.age=0.0
	b.pie.visible=true
	b.pie.position=point(b,0)
	b.pie.reset_physics_interpolation()
	deliveries+=1
	sfx("launch",.83)
	if curl:
		sfx("zip",.42)

func settle(i,b,unused:bool=false):
	b.resolved=true
	b.pie.visible=false
	var at=Vector2(b.aim,NET)
	if unused or absf(b.aim-x)<=reach():
		stops+=1
		scores[solo]=stops
		b.result="LATE" if unused else "CAUGHT"
		if not unused:
			receipt=.27
			burst(at,FOAM,6)
			popup(at+Vector2(0,46),"SAVE!",GOLD)
			sfx("hit",.8)
		return
	hits+=1
	b.result="HIT!"
	for p in crew:
		scores[p]=hits
	burst(at,tint(i),10)
	popup(at+Vector2(0,46),"P%d +1"%(i+1),tint(i))
	sfx("splash")
	update_status()

func step(dt):
	clock+=dt
	slide(dt)
	for i in crew:
		var b=stations[i]
		if not b.fired and not b.resolved:
			if clock>=DEADLINE:
				settle(i,b,true)
			elif cpu(i):
				b.aim=move_toward(b.aim,b.goal,dt*840)
				if clock>=b.wait:
					throw_pie(b,b.curve)
			else:
				b.aim=clampf(b.aim+stick(i).x*dt*840,LOW,HIGH)
				if tap(i) or tap(i,"x"):
					throw_pie(b,tap(i,"x"))
		if b.fired and not b.resolved:
			b.age+=dt
			var f=minf(1,b.age/flight(b))
			b.pie.position=point(b,f)
			b.pie.rotation=0 if reduced else sin(f*TAU)*(.84 if b.curve else .23)
			if f>=1:
				settle(i,b)
		var pose="hold"
		if b.resolved:
			pose="win" if b.result=="HIT!" else "lose"
		elif b.fired:
			pose="jump" if b.age<.2 else "idle"
		b.actor.pose(pose,elapsed,1 if b.aim>=b.home else -1)
	if not lock and clock>=DEADLINE:
		lock=true
		update_status()
		sfx("click",.63)
	if clock>=PERIOD-.0001 or left<=.001:
		if serving<SERVINGS:
			serve()
		elif deliveries==0:
			scores.fill(0)
			finish([],"No one threw a pie. The bakery survives.")
		else:
			finish(crew if hits>=target else [solo],"%d of %d pies got through. Bakers needed %d."%[hits,crew.size()*SERVINGS,target])

func _draw():
	# The tray spans exactly the scoring interval, including at either wall.
	var r=reach()
	tile(x-r,NET-14,r*2,28,FOAM if wide else Color("97edee"),INK,5,12,5)
	for edge in [x-r,x+r]:
		tile(edge-8,NET-22,16,37,GOLD,INK,4,7)
	tile(x-45,NET-16,90,32,INK,tint(solo),3,10)
	word(x,NET,"P%d"%(solo+1),23,tint(solo),74,true)
	tile(25,75,184,48,INK,tint(solo),3,13)
	word(117,99,"P%d   %s"%[solo+1,"WIDE" if wide else ("DASH" if reload<=0 else "REFILL")],23,tint(solo),169,true)
	if reload>0:
		draw_line(Vector2(38,117),Vector2(38+159*(1-reload/.86),117),GOLD,4)
	tile(1071,75,184,48,INK,GOLD,3,13)
	word(1163,99,"STOPS   %d"%stops,24,GOLD,165,true)
	var marks=[]
	for i in crew:
		var b=stations[i]
		var c=tint(i)
		if not b.fired and not b.resolved:
			var end=Vector2(b.aim,NET+40)
			var start=Vector2(b.home,LAUNCH-9)
			for j in 10:
				draw_circle(start.lerp(end,j/10.0),4,Color(c,.84))
			# Keep coincident targets readable and tether each to its real aim.
			var mark=end
			for prev in marks:
				if absf(prev.x-mark.x)<38 and absf(prev.y-mark.y)<38:
					mark.y=prev.y+39
			marks.append(mark)
			marks.sort_custom(func(a,b):return a.y<b.y)
			draw_line(end,mark,c,3)
			draw_circle(mark,19,INK)
			draw_circle(mark,17,c,false,3)
			word(mark.x,mark.y,str(i+1),22,c,28,true)
		elif b.fired and not b.resolved:
			draw_circle(b.pie.position,32,tint(i),false,4)
		var s=b.result if b.resolved else ("CURL" if b.fired and b.curve else ("AWAY" if b.fired else "READY"))
		tile(b.home-73,615,146,40,INK,c,3,12)
		word(b.home,635,"P%d   %s"%[i+1,s],22,c,128,true)
		if not b.fired and not b.resolved:
			draw_texture_rect(PIE,Rect2(b.home+20,554,48,41),false)
	tile(62,666,1156,42,INK)
	var fraction=clampf(1-clock/DEADLINE,0,1)
	if fraction>0:
		tile(72,677,1136*fraction,20,ROSE if fraction<.32 else GOLD,INK,0,9)
	tile(514,665,252,43,INK,FOAM,2,12)
	word(640,686,"FIRE   %.1fs"%maxf(0,DEADLINE-clock) if not lock else "NEXT SERVE" if serving<7 else "LAST SERVE",24,FOAM,225,true)
