extends "res://core/arena.gd"

const ROUND=7.6
const EARLY=3.9
const PLANT=4.98
const REVEAL=5.45
const HEATS=5
const LIGHTS=["ff617f","7eeaff","ffe161","b6ff79"]
const NAMES=["LEFT","UP","DOWN","RIGHT"]
const ROTATE=[PI,-PI*.5,PI*.5,0.0]
const GOLD=Color("ffdd6b")
const RED=Color("ff588c")
const CYAN=Color("72faff")
const QUIPS=["SURPRISE!","OOPS.","FREE FLIGHT!","GOING UP!","BOING!"]

var heat=0
var time=0.0
var required=0
var secret=0
var planted=false
var triggered=false
var last_trap=-1
var caught=0
var scan=0.0
var scan_spent=false
var host_think=0.0
var has_secret=false
var early_lock=false
var bonus=false
var eyes:Array[Dictionary]=[]
var podiums:Array[Sprite2D]=[]
var booth:Node2D

static func info() -> Dictionary:
	return {
		"id":"button","title":"Don't Press That Button","mode":"Solo","min":4,"max":8,
		"duration":38,"tagline":"Our audience is legally required to clap.",
		"rules":["Host picks secretly. Lock early for +1.",
			"Crew! Pick an arrow. Dodge the trap.",
			"X fakes your spot. Host X sees through."],
		"controls":["Choose arrow","Lock in","Feint / Scan"],
		"roles":["Contestant","Host"],"metric":"POINTS",
		"assets":["res://games/button/bg.svg","res://games/button/base.svg","res://games/button/cap.svg"],
		"color":"fd75bc"
	}

func begin() -> void:
	var art=info().assets
	picture(art[0],self,Vector2(640,360)).z_index=-8
	for k in 4:
		var at=Vector2(160+320*k,573)
		picture(art[1],self,at).z_index=-3
		var cap=picture(art[2],self,at-Vector2(0,30))
		cap.z_index=1
		cap.modulate=Color(LIGHTS[k])
		podiums.append(cap)
	required=2+ceili((n-1)*1.5)
	for i in n:
		if i==solo:
			booth=actor(i,self,Vector2(640,295),1.25,false)
			tag(i,self,Vector2(546,231))
			eyes.append({})
			continue
		var holder=Node2D.new()
		add_child(holder)
		holder.z_index=2
		var performer=actor(i,holder,Vector2.ZERO,1.0,false)
		var marker=tag(i,holder,Vector2(0,-130))
		eyes.append({"body":holder,"rig":performer,"tag":marker,"shown":0,"pick":0,
			"locked":false,"fake":false,"think":0.0})
	_reset_show()
	_stage(0.0)

func _reset_show():
	planted=false
	triggered=false
	caught=0
	time=0.0
	has_secret=false
	early_lock=false
	bonus=false
	scan=0.0
	scan_spent=false
	secret=randi()%4
	host_think=randf_range(3.0,3.8) if randf()<.54 else randf_range(4.28,4.84)
	for i in n:
		if i==solo:
			continue
		var p=eyes[i]
		p.pick=(i+heat)%4
		p.shown=p.pick
		p.fake=false
		p.locked=false
		p.think=randf_range(.4,2.1)
	status="P%d SETS A SECRET TRAP"%(solo+1)

func _direction(move:Vector2):
	if move.length()<.54:
		return -1
	if absf(move.x)>absf(move.y):
		return 0 if move.x<0 else 3
	return 1 if move.y<0 else 2

func _present_lane(i:int) -> int:
	var p=eyes[i]
	return p.pick if triggered or scan>0 or not p.fake else p.shown

func _scan():
	scan_spent=true
	scan=.78
	sfx("charge",.64)

func _lock():
	planted=true
	early_lock=time<=EARLY
	sfx("click")
	burst(Vector2(640,240),GOLD,5)

# The host bot deliberately sees the public picture (including feints).
# Contestant bots see no private choice and react to each other, not secret.
func _host():
	if planted:
		return
	if cpu(solo):
		if time>host_think-.53 and not scan_spent and randf()<.026*difficulty:
			_scan()
		if time>=host_think:
			var crowds=[0,0,0,0]
			for i in n:
				if i!=solo:
					crowds[_present_lane(i)]+=1
			var best=crowds.max()
			var leaders_here=range(4).filter(func(k): return crowds[k]==best)
			if randf()<.45+.22*difficulty:
				secret=leaders_here.pick_random()
			_lock()
	else:
		var direction=_direction(stick(solo))
		if direction!=-1:
			secret=direction
			has_secret=true
		if tap(solo,"x") and not scan_spent:
			_scan()
		if tap(solo) and has_secret:
			_lock()
	if time>=PLANT and not planted:
		_lock()

func _bot(i:int):
	var p=eyes[i]
	if p.locked or time<p.think:
		return
	if time>EARLY:
		if randf()<.33+difficulty*.21:
			p.pick=posmod(p.pick+randi_range(1,3),4)
		p.locked=true
		return
	if time>2 and not p.fake and randf()<.22+difficulty*.20:
		p.fake=true
	var next=randi()%4
	if next==last_trap and randf()<.60:
		next=(next+1)%4
	p.pick=next
	if not p.fake:
		p.shown=p.pick
	p.think=time+randf_range(.85,1.58)

func _contestant(i:int):
	var p=eyes[i]
	if p.locked:
		return
	if cpu(i):
		_bot(i)
		return
	if tap(i,"x") and not p.fake:
		p.fake=true
		sfx("dash",.6)
	var direction=_direction(stick(i))
	if direction!=-1:
		if direction!=p.pick and not p.fake:
			sfx("click",.5)
		p.pick=direction
		if not p.fake:
			p.shown=p.pick
	if tap(i):
		p.locked=true
		sfx("click")

func _spring():
	triggered=true
	last_trap=secret
	for i in n:
		if i==solo:
			continue
		var p=eyes[i]
		p.locked=true
		if p.pick==secret:
			caught+=1
			scores[solo]+=1
		else:
			scores[i]+=1
	bonus=early_lock and caught>0
	if bonus:
		scores[solo]+=1
	var center=Vector2(160+320*secret,496)
	sfx("launch" if caught>0 else "near")
	burst(center,GOLD,23)
	popup(center,QUIPS.pick_random() if caught else "EMPTY!",GOLD)

func _stage(dt:float):
	var lanes=[[],[],[],[]]
	for i in n:
		if i!=solo:
			lanes[_present_lane(i)].append(i)
	var age=maxf(0,time-REVEAL)
	var hop=sin(clampf(age/1.26,0,1)*PI)
	for lane in 4:
		var bad=triggered and lane==secret
		var cap=podiums[lane]
		cap.modulate=RED if bad else Color(LIGHTS[lane])
		cap.position.y=543.0-(hop*48 if bad and not reduced else 0.0)
		var people=lanes[lane]
		var count=people.size()
		var size=clampf(3.45/maxf(1,count),.49,1.05)
		for j in count:
			var i=people[j]
			var p=eyes[i]
			var x=160+lane*320+(j-(count-1)*.5)*minf(84,250.0/count)
			var y=532.0
			if bad:
				y-=hop*(39 if reduced else 190)
			var target=Vector2(x,y)
			var holder=p.body
			if dt==0 or reduced:
				holder.position=target
			else:
				holder.position=holder.position.move_toward(target,dt*2350)
			p.rig.scale=Vector2.ONE*size
			p.rig.rotation=0 if not bad or reduced else TAU*minf(1,age/1.26)
			var pivot=Vector2(0,49*size)
			p.rig.position=pivot.rotated(p.rig.rotation)-pivot
			p.tag.position=Vector2(0,-126*size-(32 if count>5 and j%2==1 else 0))
			p.tag.scale=Vector2.ONE*(.75 if count>=5 else .91)
			var moving=holder.position.distance_to(target)>14
			var pose="jump" if moving else ("emote" if p.locked else "idle")
			if triggered:
				pose="stumble" if bad else "win"
			p.rig.pose(pose,elapsed,1 if x<640 else -1)
	booth.pose(("win" if caught>0 else "lose") if triggered else ("emote" if planted else "idle"),elapsed,1)

func step(dt:float) -> void:
	time+=dt
	scan=maxf(0,scan-dt)
	if not triggered:
		for i in n:
			if i!=solo:
				_contestant(i)
		_host()
		if time>=REVEAL:
			_spring()
	if triggered:
		status="%s!    •    %d LAUNCHED"%[NAMES[secret],caught]
		if bonus:
			status+="    •    +1 EARLY LOCK"
	elif scan>0:
		status="SCAN   •   REAL POSITIONS   •   %.1f"%scan
	elif planted:
		status=("EARLY LOCK   +1 IF HIT" if early_lock else "TRAP LOCKED")+"   •   LAST CHANCE   %.1f"%(REVEAL-time)
	else:
		if time<EARLY:
			status="P%d   •   LOCK IN  %.1f   FOR +1 ON A HIT"%[solo+1,EARLY-time]
		else:
			status="P%d   •   SECRET TRAP LOCKS IN  %.1f"%[solo+1,PLANT-time]
	_stage(dt)
	if time>=ROUND-.0001 or left<=0:
		if heat+1==HEATS or left<=0 or scores[solo]>=required:
			var winners=[solo] if scores[solo]>=required else range(n).filter(func(i): return i!=solo)
			finish(winners,"Host P%d scored %d of %d needed."%[solo+1,scores[solo],required])
		else:
			heat+=1
			_reset_show()

func _draw():
	label_at(Vector2(248,205),"TAKE",22,RED)
	label_at(Vector2(248,242),"%d / %d"%[heat+1,HEATS],36)
	label_at(Vector2(1032,205),"HOST POINTS",22,CYAN)
	label_at(Vector2(1032,242),"%d / %d"%[scores[solo],required],36)
	var words="HOST  P%d"%(solo+1)
	if has_secret:
		words="ARMED"
	if planted:
		words="LOCKED"
	if scan>0 and not triggered:
		words="SCAN"
	if triggered:
		words=NAMES[secret]+"!"
	label_at(Vector2(640,328),words,26,GOLD)
	if not triggered:
		var ratio=1.0-time/REVEAL
		tile(474,361,332,9,INK,Color.TRANSPARENT,0,4)
		tile(476,363,maxf(2,328*ratio),5,RED if planted else GOLD,Color.TRANSPARENT,0,2)
	for k in 4:
		var at=Vector2(160+320*k,638)
		var color=Color(LIGHTS[k])
		if triggered and k==secret:
			color=RED
			# The revealed spring fills the gap left by the rising plunger.
			var x=at.x
			var y=podiums[k].position.y+32
			var points=PackedVector2Array([Vector2(x,y)])
			for l in 7:
				points.append(Vector2(x+35*(1-2*(l%2)),lerpf(y,578,l/6.0)))
			draw_polyline(points,INK,12,true)
			draw_polyline(points,Color("d4ccec"),6,true)
		if scan>0 and not triggered:
			draw_line(Vector2(at.x-110,517),Vector2(at.x+110,517),CYAN,4,true)
		tile(at.x-112,at.y-27,224,53,INK,color,3,12)
		draw_set_transform(at-Vector2(64,0),ROTATE[k])
		poly([-19,-5,2,-5,2,-14,20,0,2,14,2,5,-19,5],color)
		draw_set_transform(Vector2.ZERO)
		label_at(at+Vector2(26,0),NAMES[k],25,color)
