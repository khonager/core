extends "res://core/arena.gd"
## Everyone shifts their weight on one wet deck. The duck marks the crew's
## centre of mass on a common scale. The band is the incoming wave's load.
const DIR_PATH := "res://games/raft/"
const SEA := preload("res://games/raft/sea.svg")
const WAVE := preload("res://games/raft/wave.svg")
const DUCK := preload("res://games/raft/duck.svg")
const FOAM := Color("80f7dd")
const SUN := Color("ffdc67")
const LOST := Color("ff8889")
const WAVES := 9
const NEEDED := 6
const REST := 0.80
const RAIL := 341.0

static func info() -> Dictionary:
	return {
		"id":"raft","title":"Risky Raft","mode":"Co-op","min":2,"max":8,
		"duration":36,"tagline":"The lifeboat is full of bath toys.",
		"objective":"Save 6 ducks. Keep the duck in the band when each wave hits.",
		"rules":["Lean together to steer the duck.","Hold to brake in the band before impact.","Pull back to centre. Save 6 of 9 ducks."],
		"controls":["Lean","Hold brake","Centre"],"roles":["Crew"],
		"metric":"DUCKS","color":"ffde77",
		"assets":[DIR_PATH+"sea.svg",DIR_PATH+"duck.svg",DIR_PATH+"deck.svg",DIR_PATH+"wave.svg"]
	}

class Rider:
	var puppet:Node2D
	var anchor := 0.0
	var reach := 0.0
	var offset := 0.0
	var speed := 0.0
	var brake := false
	var centring := false
	var think := 0.0
	var aim := 0.0
	var facing := 1.0

var crew:Array[Rider]=[]
var raft := Node2D.new()
var clock := 0.0
var impact := 0.0
var target := 0.0
var width := 0.32
var balance := 0.0
var pitch := 0.0
var spin := 0.0
var lift := 0.0
var heave := 0.0
var wave := 0
var side := 1
var saved := 0
var history := []
var dice := RandomNumberGenerator.new()

func begin():
	dice.seed = randi()
	add_child(raft)
	picture(DIR_PATH+"deck.svg",raft,Vector2(0,29)).scale.y = .7
	var lane := minf(424,1050.0/n)
	for i in n:
		var r := Rider.new()
		r.anchor = lane*(i-(n-1)*.5)
		r.reach = lane*.5-43
		r.facing = 1 if i<n*.5 else -1
		r.puppet = actor(i,raft,Vector2(r.anchor,0),.86 if n<=4 else .78 if n<=6 else .65,true)
		crew.append(r)
	side = 1 if dice.randi()%2 else -1
	_forecast()
	_pose()
	_status()

func _forecast():
	# A full lean, a half lean and a rescue near centre teach different stops.
	# Waves get a tenth of a second quicker each time. The nine total 36 s.
	clock = 0
	impact = 4.4-.1*wave-REST
	width = .32-.009*wave
	if wave!=0 and wave not in [3,7]:
		side *= -1
	var reach := .83 if wave in [0,1,4,6,8] else .48 if wave in [2,5] else .025
	target = side*(reach+dice.randf_range(-.038,.038))
	for r in crew:
		r.think = [.71,.46,.27][difficulty]+dice.randf_range(-.16,.16)
		var spread:float = [.39,.23,.09][difficulty]
		r.aim = clampf(target+dice.randf_range(-spread,spread),-1,1)

func _steer(i:int,dt:float):
	var r := crew[i]
	var drive := stick(i).x
	var brake := held(i)
	var pull := held(i,"x") or tap(i,"x")
	var bot := cpu(i)
	if bot:
		var delta := r.aim-r.offset
		if clock<r.think:
			brake = true
		else:
			pull = absf(target)<.13 and absf(delta)>.13
			brake = absf(delta)<.065
			drive = clampf(delta*6,-1,1)
	else:
		# A short X tap completes the recall. A fresh lean can cancel it.
		r.centring = pull or (r.centring and absf(drive)<.1 and not brake)
		pull = r.centring
	if pull:
		r.speed = 0.0
		r.offset = move_toward(r.offset,0,dt*5.2)
		if r.offset==0:
			r.centring = false
		if not bot and tap(i,"x"):
			sfx("zip",.48)
	elif brake:
		if not r.brake and not bot:
			sfx("snap",.48)
		r.speed = 0
	else:
		# Gravity slides unbraced riders down the current slope. Letting go
		# slows a wet slide, while a brake stops it on the very next step.
		var downhill := sin(pitch)*3.95
		r.speed = move_toward(r.speed,drive*1.97+downhill,dt*(14 if absf(drive)>.1 else 6))
		r.offset = clampf(r.offset+r.speed*dt,-1,1)
		if absf(r.offset)>=1:
			r.speed = 0
	r.brake = brake or pull
	if absf(r.speed)>.08:
		r.facing = signf(r.speed)

func _buoyancy(dt:float):
	# Damp the roll about the deck's centre and spring back after splashdown.
	var strength := smoothstep(0,.82,clock)*(1-smoothstep(impact,impact+.55,clock))
	var torque := balance-target*strength
	spin += (torque*6.4-pitch*37.0-spin*8.8)*dt
	pitch += spin*dt
	if absf(pitch)>.165:
		pitch = signf(pitch)*.165
		spin *= -.08
	var tide := sin(elapsed*2.6)*6.0-18*smoothstep(impact-1,impact,clock)*strength
	heave += ((tide-lift)*48.0-heave*8.0)*dt
	lift += heave*dt

func _land():
	var hit := absf(target-balance)<=width
	history.append(hit)
	heave += 243.0
	spin += .26*side
	var at := Vector2(640+RAIL*balance,190)
	if hit:
		saved += 1
		scores.fill(saved)
		sfx("squawk",.60)
		sfx("score",.63)
		if saved==NEEDED:
			popup(Vector2(640,329),"SIX SAFE!",FOAM)
			sfx("crowd",.50)
		burst(at,SUN,13)
	else:
		sfx("splash",.80)
		sfx("groan",.42)
		burst(at,FOAM,8)
	burst(raft.position+Vector2(503*side,35).rotated(pitch),FOAM,14)

func _pose():
	raft.position = Vector2(640,490+lift*(.30 if reduced else 1.0))
	raft.rotation = pitch*(.58 if reduced else 1.0)
	for r in crew:
		r.puppet.position.x = r.anchor+r.offset*r.reach
		r.puppet.rotation = r.offset*(.065 if reduced else .145)
		var action := "hold" if r.brake else "move" if absf(r.speed)>.25 else "idle"
		if wave<history.size():
			action = "win" if history[wave] else "stumble"
		r.puppet.pose(action,elapsed,r.facing)

func _status():
	status = "SAVE 6 OF 9     •     LEAN TOGETHER     •     DUCK IN THE BAND AT IMPACT"

func step(dt:float):
	var last := clock
	clock += dt
	if last<impact:
		# Assistance can't outweigh the controllers. A pair on an eight-seat
		# raft still has steering authority, even with six bots aboard.
		var assisted := 0
		var bot_total := 0.0
		var local_total := 0.0
		for i in n:
			_steer(i,dt)
			if cpu(i):
				assisted += 1
				bot_total += crew[i].offset
			else:
				local_total += crew[i].offset
		var local := n-assisted
		if local>0 and assisted>local:
			balance = .5*(bot_total/assisted+local_total/local)
		else:
			balance = (local_total+bot_total)/n
		if last<impact-.74 and clock>=impact-.74:
			sfx("creak",.58)
		if clock>=impact:
			_land()
	_buoyancy(dt)
	if clock>=impact+REST-.0001 and wave+1<WAVES:
		wave += 1
		_forecast()
		sfx("pop",.44)
	_pose()
	_status()
	if left<=0:
		finish(range(n) if saved>=NEEDED else [],"%d of 9 ducks safe. %s"%[saved,"Bath time!" if saved>=NEEDED else "Six needed a lift."])

func _gauge():
	var mark := 640+RAIL*balance
	var offset := target-balance
	var aligned := absf(offset)<=width
	var landed := wave<history.size()
	var tint_now := FOAM if aligned else LOST if landed else SUN
	var prompt := "IN THE BAND  /  BRAKE" if aligned else "LEAN RIGHT  >>" if offset>0 else "<<  LEAN LEFT"
	if landed:
		prompt = "DUCK SAVED!" if aligned else "OVERBOARD!"
	tile(146,118,988,124,Color("25203b"),INK,4,25,5)
	var start := 640+RAIL*maxf(-1,target-width)
	var end := 640+RAIL*minf(1,target+width)
	tile(291,145,698,48,INK,Color("524e75"),2,15)
	tile(start,134,end-start,70,Color("257378"),FOAM,4,10)
	for x in [start,end]:
		draw_line(Vector2(x,136),Vector2(x,202),PAPER,3,true)
	for j in 9:
		var x := 640+RAIL*(j*.25-1)
		draw_circle(Vector2(x,188),3,PAPER)
	var sink := smoothstep(impact,impact+.42,clock) if landed and not aligned and not reduced else 0.0
	var loc := Vector2(mark,162+28*sink)
	var span := 66*(1-.6*sink)
	draw_texture_rect(DUCK,Rect2(loc-Vector2(span*.5,span*.45),Vector2(span,span*.9)),false)
	poly([mark-8,198,mark+8,198,mark,208],SUN)
	word(640,221,prompt,26,tint_now,440,true)
	word(216,152,"WAVE",23,LILAC,104,true)
	word(216,190,"%d / 9"%(wave+1),34,PAPER,103,true)
	word(1064,152,"IMPACT",23,LILAC,105,true)
	word(1064,191,"NOW!" if landed else "%.1f s"%(impact-clock),33,tint_now,108,true)
	var fill := 320*clampf(1-clock/impact,0.0,1.0)
	for x in [304,656]:
		tile(x,248,320,10,INK,INK,2,6)
		if fill>2:
			tile(x if x==656 else x+320-fill,248,fill,10,tint_now,INK,1,5)

func _draw():
	draw_texture(SEA,Vector2.ZERO)
	var rise := smoothstep(impact-2.4,impact,clock)
	var drop := smoothstep(impact,impact+.74,clock)
	var center := 640+side*(771-228*rise)
	var y := 501-(143 if not reduced else 92)*rise+126*drop
	draw_set_transform(Vector2(center,y),0,Vector2(-side,1))
	draw_texture(WAVE,Vector2(-185,-115),Color(1,1,1,1-drop))
	draw_set_transform(Vector2.ZERO)
	draw_set_transform(raft.position,raft.rotation)
	for i in n:
		var r := crew[i]
		draw_line(Vector2(r.anchor-r.reach-6,-1),Vector2(r.anchor+r.reach+6,-1),INK,13)
		draw_line(Vector2(r.anchor-r.reach-4,-1),Vector2(r.anchor+r.reach+4,-1),tint(i),7)
		if r.brake:
			var foot := r.anchor+r.offset*r.reach
			draw_circle(Vector2(foot,-6),14,INK)
			draw_circle(Vector2(foot,-6),10,FOAM)
	draw_set_transform(Vector2.ZERO)
	_gauge()
	tile(264,644,752,68,INK,FOAM,3,23,4)
	word(347,664,"DUCKS SAFE",21,FOAM,140,true)
	word(347,691,"%d / %d"%[saved,NEEDED],30,PAPER,130,true)
	for k in WAVES:
		var p := Vector2(451+k*65,678)
		draw_circle(p,27,SUN if k==wave else Color("484164"))
		draw_circle(p,23,INK)
		if k>=history.size():
			word(p.x,p.y,str(k+1),22,SUN if k==wave else LILAC)
		elif history[k]:
			draw_texture_rect(DUCK,Rect2(p-Vector2(21,19),Vector2(42,38)),false)
		else:
			word(p.x,p.y,"X",25,LOST)
