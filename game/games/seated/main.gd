extends "res://core/arena.gd"

# Each row is an independent aisle. The shared shutter, cover and dash clocks
# all advance on the same physics tick as the input router.
const START=112.0
const EXIT=1171.0
const CHAIRS=[302.0,638.0,974.0]
const SAFE=64.0
const GO=0
const WARN=1
const WATCH=2
const WARNING=1.04
const GRACE=.15
const COOLDOWN=1.62
const GOLD=Color("ffde63")
const RED=Color("ff5465")
const MINT=Color("6effcf")
const CUES=[MINT,GOLD,RED]
const SIGNS=["RUN!","BRAKE!","FREEZE!"]
var aisle=[]
var mode=GO
var remaining=2.2
var period=2.2
var watches=0
var projector:Sprite2D
var lid:Sprite2D
var pupil:Sprite2D
var asleep:Sprite2D
var camera_at=Vector2(640,188)
var caught=0
var height=0.0
var size=1.0
var tex={}

static func info() -> Dictionary:
	return {
		"id":"seated","title":"Please Remain Seated","mode":"Free","min":2,"max":8,
		"duration":35,"tagline":"The camera eats repeat offenders.",
		"rules":["Run right. Pass seats (+1) and exits (+3).",
			"Freeze on red! Leaving cover costs 1.",
			"Sit at popcorn during red for +3."],
		"controls":["Run","Dash","Sit / Brake"],
		"roles":["Moviegoer"],"metric":"PTS",
		"prop":"res://games/seated/popcorn.svg",
		"assets":["res://games/seated/bg.svg","res://games/seated/camera.svg",
			"res://games/seated/eye.svg","res://games/seated/iris.svg",
			"res://games/seated/chair.svg","res://games/seated/popcorn.svg",
			"res://games/seated/carpet.svg","res://games/seated/asleep.svg"],
		"color":"fc667f"
	}

func begin():
	var art=info().assets
	picture(art[0],self,Vector2(640,360)).z_index=-12
	projector=picture(art[1],self,camera_at,.89)
	lid=picture(art[2],self,camera_at,.89)
	pupil=picture(art[3],self,camera_at,.89)
	tex.seat=load(art[4])
	tex.snack=load(art[5])
	tex.carpet=load(art[6])
	asleep=picture(art[7],self,camera_at,.9)
	height=406.0/n
	size=minf(1.48,height/124.0)
	var first=randi_range(0,2)
	# Each watch offers the same snack stop and timing to every lane.
	for i in n:
		var y=299.0+height*(i+.5)
		var rig=actor(i,self,Vector2(START,y+size*55),size,false)
		aisle.append({"rig":rig,"x":START,"y":y,"v":0.0,"face":1.0,
			"dash":0.0,"cool":0.0,"buffer":0.0,"brake":0.0,"sit":0.0,
			"stun":0.0,"safe_at":START,"checkpoint":0,"laps":0,
			"snack":first,"caught":false,"reward":false,"ready":randf_range(.15,.55),
			"reaction":0.0,"brave":false,"mistake":false,"catch_x":0.0,
			"toast":"","toast_time":0.0})
	_face()
	_status()

func _change():
	mode=(mode+1)%3
	match mode:
		GO:
			sfx("pop")
			period=randf_range(1.33,2.85)
			var next=(aisle[0].snack+randi_range(1,2))%3
			for a in aisle:
				a.ready=randf_range(.08,.51)-difficulty*.065
				a.reward=false
				a.caught=false
				a.snack=next
		WARN:
			sfx("creak")
			period=WARNING
			for a in aisle:
				a.reaction=randf_range(.05,.46)-difficulty*.09
				a.brave=randf()<.44+difficulty*.21
				a.mistake=randf()<.23-.077*difficulty
		WATCH:
			watches+=1
			sfx("shutter")
			period=randf_range(1.35,2.08)
	remaining=period

func _face():
	var p=camera_at
	if not reduced:
		p.y+=sin(elapsed*3)*2.8
	projector.position=p
	lid.position=p-Vector2(0,6)
	var open=.075
	if mode==WARN:
		open=lerpf(.075,.9,smoothstep(.04,.93,1-remaining/period))
	elif mode==WATCH:
		open=1
	elif watches>0 and remaining>period-.14:
		open=lerpf(1,.075,smoothstep(0,.14,period-remaining))
	asleep.position=lid.position
	asleep.visible=open<.18
	lid.visible=not asleep.visible
	pupil.visible=lid.visible
	lid.scale.y=.89*open
	pupil.scale=Vector2(.89,.89*open)
	pupil.position=lid.position+Vector2(0 if reduced else 19*sin(elapsed*4),6*open)
	lid.modulate=PAPER if mode!=WATCH else Color("ff9aa1")

func _status():
	status=["RUN RIGHT   •   CHAIR +1    EXIT +3",
		"BRAKE!   •   SIT AT POPCORN",
		"FREEZE!   •   SIT AT POPCORN +3"][mode]

func _cover(x:float) -> int:
	for j in 3:
		if absf(x-CHAIRS[j])<=SAFE:
			return j
	return -1

func _bot(a):
	var run=1.0
	var dash=a.cool<=0 and randf()<.028+.03*difficulty
	var sit=false
	if a.ready>0 or a.stun>0:
		return [0.0,false,false]
	var snack=CHAIRS[a.snack]-a.x
	if mode==WARN and period-remaining>a.reaction:
		var reachable=snack<remaining*258+23 and snack>-remaining*258-23
		dash=false
		if a.brave and reachable and absf(snack)>38:
			run=signf(snack)
		elif (a.brave and absf(snack)<=38) or (remaining<.34-.066*difficulty and not a.mistake):
			sit=true
	elif mode==WATCH:
		dash=false
		sit=not a.mistake or period-remaining>.31
	return [run,dash,sit]

func _notice(a,msg):
	a.toast=msg
	a.toast_time=.55

func _gain(i,pts,snack=false):
	var a=aisle[i]
	scores[i]+=pts
	_notice(a,"+%d"%pts)
	if pts>=2:
		sfx("chomp" if snack else "combo",.65)
		burst(a.rig.position-Vector2(0,28),GOLD,6)
	elif not cpu(i):
		sfx("pickup",.43)

func _catch(i):
	var a=aisle[i]
	caught+=1
	a.stun=.60
	a.caught=true
	a.catch_x=a.x
	a.v=0.0
	a.buffer=0.0
	a.dash=0.0
	a.mistake=false
	scores[i]=maxi(0,scores[i]-1)
	_notice(a,"CAUGHT!")
	sfx("squawk",.52)
	burst(a.rig.position-Vector2(0,23),RED,6)

func _move(i,dt):
	var a=aisle[i]
	for k in ["cool","brake","dash","buffer","ready","toast_time"]:
		a[k]=maxf(0,a[k]-dt)
	var run=stick(i).x
	var dash=tap(i)
	var sit=held(i,"x") or tap(i,"x")
	if cpu(i):
		var decision=_bot(a)
		run=decision[0]
		dash=decision[1]
		sit=decision[2]
	if absf(run)<.1:
		run=0.0
	if sit:
		a.brake=.13 if tap(i,"x") else maxf(dt,a.brake)
		a.dash=0.0
		a.buffer=0.0
	elif dash:
		a.brake=0.0
		a.buffer=.17
	if a.stun>0:
		a.stun=maxf(0,a.stun-dt)
		a.x=lerpf(a.catch_x,a.safe_at,smoothstep(0,.41,.6-a.stun))
		return
	if a.brake>0 or a.caught:
		a.v=0.0
	else:
		if a.buffer>0 and a.cool<=0:
			a.dash=.265
			a.cool=COOLDOWN
			a.buffer=0.0
			a.face=-1.0 if run<0 else 1.0
			sfx("zip",.42)
		if a.dash>0:
			a.v=a.face*638.0
		else:
			if run!=0:
				a.face=signf(run)
			var speed=304 if not cpu(i) else 257+25*difficulty
			a.v=move_toward(a.v,run*speed,dt*(10400 if run==0 else 4970))
	var next=maxf(START,a.x+a.v*dt)
	if mode==WATCH and period-remaining>GRACE:
		# A chair only covers movement within its own stripe. Checking both
		# endpoints prevents a player crossing a red gap in a single dash.
		var at=_cover(a.x)
		if absf(next-a.x)>.25 and (at<0 or at!=_cover(next)):
			_catch(i)
			return
		if a.brake>0 and at==a.snack and not a.reward and not a.caught:
			a.reward=true
			_gain(i,3,true)
	a.x=next
	if a.checkpoint<3 and a.x>=CHAIRS[a.checkpoint]-SAFE:
		a.safe_at=CHAIRS[a.checkpoint]
		a.checkpoint+=1
		_gain(i,1)
	if a.x>=EXIT:
		_gain(i,3)
		a.x=START+(a.x-EXIT)
		a.laps+=1
		a.safe_at=START
		a.checkpoint=0
		a.rig.position.x=a.x
		a.rig.reset_physics_interpolation()

func _animate(a,dt):
	var seated=(a.brake>0 or a.caught) and a.stun<=0
	a.sit=move_toward(a.sit,1.0 if seated else 0.0,dt*11)
	var state="ride" if seated else ("move" if absf(a.v)>30 else "idle")
	var lift=size*(55.0+4.0*a.sit)
	if a.stun>0:
		state="stumble"
		if not reduced:
			lift-=sin(PI*a.stun/.6)*size*21
	elif a.dash>0:
		state="jump"
		if not reduced:
			lift-=sin(PI*a.dash/.265)*size*9
	a.rig.scale=Vector2(size,size*(1.0-a.sit*.04))
	a.rig.position=Vector2(a.x,a.y+lift)
	a.rig.pose(state,elapsed,a.face)

func step(dt):
	remaining-=dt
	if remaining<=0:
		_change()
		_status()
	_face()
	for i in n:
		_move(i,dt)
		_animate(aisle[i],dt)
	if left<=0:
		var top=scores.max()
		finish(leaders() if top>0 else [],"%d points! The camera caught %d."%[top,caught] if top>0 else "Everyone stayed for the credits.")

func _bill(x,color):
	tile(x-152,137,304,97,INK,color,4,19)
	for side in [-1,1]:
		for i in 4:
			draw_circle(Vector2(x+side*136,157+i*19),4,color)
	word(x,175,SIGNS[mode],46,color,237,true)
	var text=["EXIT +3","%.1f s"%remaining,"STAY STILL"][mode]
	word(x,210,text,21,PAPER,180,true)
	draw_rect(Rect2(x-105,224,210*remaining/period,4),color)

func _lane(i):
	var a=aisle[i]
	var y=a.y
	var h=height-4
	var tone=tint(i)
	var base=PAPER if i%2==0 else Color("ccbdee")
	draw_texture_rect(tex.carpet,Rect2(7,y-h*.5,1266,h),false,base)
	if mode==WATCH:
		draw_rect(Rect2(7,y-h*.5,1266,h),Color(RED,.13))
	var cue=CUES[mode]
	var width=minf(135,height*.96)
	for j in 3:
		var x=CHAIRS[j]
		var at=_cover(a.x)==j
		var reward=j==a.snack and not a.reward
		var frame=GOLD if reward else (MINT if at or mode==WATCH else Color("735075"))
		tile(x-SAFE,y-h*.46,2*SAFE,h*.92,Color("422644") if not at else Color("175953"),frame,2,7)
		var middle=y+maxf(0,(h-100)*.22)
		var chair=Rect2(x-width*.5,middle-width*.39,width,width*.8)
		if reward:
			chair.position.x-=16
		draw_texture_rect(tex.seat,chair,false)
		if reward:
			var r=width*.43
			draw_texture_rect(tex.snack,Rect2(x+22-r*.8,middle-r,r*1.69,2*r),false)
		if j<a.checkpoint:
			draw_line(Vector2(x-56,y+h*.37),Vector2(x+56,y+h*.37),MINT,3)
	for x in [186,462,801,1115]:
		poly([x-9,y-11,x+1,y-11,x+12,y,x+1,y+11,x-9,y+11,x+2,y],Color("f9d5a047"))
	tile(18,y-17,51,34,INK,tone,2,8)
	word(43,y,"P%d"%(i+1),22,tone,41)
	draw_rect(Rect2(1199,y-h*.39,5,h*.78),cue)
	tile(1210,y-18,54,36,INK,cue,2,6)
	word(1237,y,"+3",23,cue,48,true)
	var floor_y=y+size*55
	draw_set_transform(Vector2(a.x,floor_y-3),0,Vector2(1,.21))
	draw_circle(Vector2.ZERO,maxf(26,42*size),Color("140a2199"))
	draw_set_transform(Vector2.ZERO)
	if a.caught and a.toast_time<=0:
		word(a.x+(-72 if a.x>1052 else 72),y,"WAIT",23,RED,81,true,4)
	var at=Vector2(a.x,floor_y)
	draw_line(at-Vector2(21,0),at+Vector2(21,0),INK,7,true)
	draw_line(at-Vector2(21,0),at+Vector2(21-42*a.cool/COOLDOWN,0),tone,4,true)
	if a.dash>0 and not reduced:
		for j in 3:
			var p=at-Vector2(10*a.face,size*(24+23*j))
			draw_line(p,p-Vector2(a.face*(52+j*9),0),tone,4,true)
	if a.toast_time>0:
		var offset=-1 if a.x>1052 else 1
		var text_color=RED if a.stun>0 else GOLD
		word(clampf(a.x+offset*maxf(70,size*63),115,1156),y,a.toast,26,text_color,98,true,7)

func _draw():
	if not projector:
		return
	var color=CUES[mode]
	if mode!=GO:
		poly([601,190,679,190,1260,704,20,704],Color(color,.17))
	_bill(280,color)
	_bill(1000,color)
	for i in n:
		_lane(i)
