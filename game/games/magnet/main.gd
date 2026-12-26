extends "res://core/arena.gd"
## Pull loose steel, fight over the tether, and shoot at the right monster.
const DIR="res://games/magnet/"
const GOLD=Color("ffd356")
const MINT=Color("66ffe1")
const BINS=[Vector2(90,449),Vector2(1190,449)]
const COLORS=[GOLD,MINT]
const PULL=225
const REACH=465
const STEAL=138
const Jumper=preload("res://games/jumper.gd")
class Picker:
	extends Node2D
	var vel:=Vector2.ZERO
	var rig
	var badge
	var tool
	var hook
	var dir=1
	var cooldown=0.0
	var flash=0.0
	var theft=0.0
	var buffered=0.0
	var due=0.0
	var aim=Vector2.ZERO
	var surge=0.0
class Scrap:
	var kind=0
	var sprite
	var owner=-1
	var protect=0.0
	var motion:=Vector2.ZERO
	var flight=0.0
	var credit=-1
	var value=0
	var sleep=0.0
	var rare=false
	var index=0
var crew:Array[Picker]=[]
var scrap:Array[Scrap]=[]
var jaws=[]
var bite=[0.0,0.0]
var wave=0.0

static func info()->Dictionary:
	return {"id":"magnet","title":"Junkyard Magnet","mode":"Free","min":2,"max":8,
		"duration":40,"metric":"CASH","roles":["Scrapper"],"color":"ffba4b",
		"tagline":"Two very picky dumpsters. No refunds.",
		"controls":["Move","Pull","Fire / steal"],
		"rules":["Hold A to pull a nut or a can.","Move to its bin. X fires on lock.","Empty? X steals a nearby load."],
		"assets":[DIR+"yard.svg",DIR+"mouth.svg",DIR+"nut.svg",DIR+"can.svg",DIR+"tool.svg"],
		"prop":DIR+"tool.svg"}

func begin():
	wave=randf()*TAU
	picture(DIR+"yard.svg",self,Vector2(640,360)).z_index=-3
	for j in 2:
		var mouth=picture(DIR+"mouth.svg",self,BINS[j]-Vector2(0,26),.96)
		mouth.modulate=COLORS[j]
		mouth.z_index=-1
		jaws.append(mouth)
		picture(DIR+("nut" if j==0 else "can")+".svg",self,BINS[j],55*.01)
	for i in n:
		var b=Picker.new()
		add_child(b)
		crew.append(b)
		b.dir=1 if i%2==0 else -1
		b.position=Vector2(640-303*b.dir,467+(i/2-(ceili(n/2.0)-1)*.5)*116)
		b.rig=actor(i,b,Vector2.ZERO,.74 if n>5 else .88,false)
		b.badge=tag(i,b,Vector2(0,-109))
		b.tool=picture(DIR+"tool.svg",b,Vector2(38*b.dir,-38),.38)
		b.tool.flip_h=b.dir<0
		b.tool.z_index=40
		b.due=.35+randf()*.36
	for j in maxi(5,n+2):
		var item=Scrap.new()
		item.index=j
		item.kind=j%2
		item.sprite=picture(DIR+("nut" if item.kind==0 else "can")+".svg",self,Vector2.ZERO,.47)
		scrap.append(item)
		_spawn(item,true)
	status="HOLD A   PULL     •     X   SHOOT ON LOCK  /  STEAL IF EMPTY"

func _spawn(item:Scrap,first=false):
	# Sample wide-open spots, avoiding an instant chain of free pickups.
	var point=Vector2.ZERO
	var best=-1
	for pick in 14:
		var pos=Vector2(randf_range(338,942),randf_range(258,634))
		var space=200.0
		for b in crew:
			space=minf(space,pos.distance_to(b.position-Vector2(0,36)))
		for other in scrap:
			if other!=item and other.sleep<=0:
				space=minf(space,pos.distance_to(other.sprite.position))
		if space>best:
			best=space
			point=pos
	if first and item.index<2:
		point=Vector2(453+374*item.index,393)
	item.rare=item.index==2 if first else randf()<.16
	item.sprite.position=point
	item.sprite.visible=true
	item.sprite.rotation=0
	item.sprite.reset_physics_interpolation()
	item.sprite.z_index=1
	item.motion=Vector2(randf_range(-53,53),randf_range(-70,70))
	item.credit=-1

func _nearest(i:int,steal:bool,distance:float):
	var pos=crew[i].position-Vector2(0,38)
	var best=null
	for item in scrap:
		if item.owner==i or (item.owner>=0)!=steal or item.protect>0 or item.sleep>0 or item.flight>0:
			continue
		var d=pos.distance_to(item.sprite.position)
		if d<=distance:
			distance=d
			best=item
	return best

func _bot(b:Picker,i:int):
	var flip=false
	if elapsed>=b.due:
		b.due=elapsed+[.36,.235,.133][difficulty]*randf_range(.76,1.25)
		if b.hook:
			var dest=BINS[b.hook.kind]
			b.aim=b.position.direction_to(dest+Vector2(0,32))
			flip=b.position.distance_to(dest)<[260,362,415][difficulty] and b.hook.protect<.32
		else:
			var stolen=_nearest(i,true,STEAL)
			flip=stolen!=null and randf()<[.17,.44,.68][difficulty]
			var near=_nearest(i,false,1600)
			b.aim=b.position.direction_to(near.sprite.position+Vector2(0,36)) if near else b.position.direction_to(Vector2(640,454))
	return [b.aim*[.71,.86,1.0][difficulty],not b.hook and b.aim!=Vector2.ZERO,flip]

func _hook(b:Picker,item:Scrap,i:int):
	if item.owner>=0:
		var loser=crew[item.owner]
		loser.hook=null
		loser.flash=.24
		loser.cooldown=.58
		item.motion+=loser.vel*.35
		popup(loser.position-Vector2(0,70),"YOINK!",hue(i))
		sfx("reverse",.74)
		b.theft=1.35
	else:
		sfx("magnet",.34 if cpu(i) else .73)
	b.hook=item
	item.owner=i
	item.protect=.55
	item.sprite.z_index=105

func _target(b:Picker)->Vector2:
	return b.position+Vector2(67*b.dir,-38)
func _range(b:Picker):
	return (b.position-Vector2(0,38)).distance_to(BINS[b.hook.kind])

func _fire(b:Picker,i:int):
	var item=b.hook
	var d=_range(b)
	var goal=BINS[item.kind]
	var locked=d<=REACH
	item.credit=i
	item.value=(2 if d>=285 else 1)+int(item.rare)
	item.flight=.68 if locked else .25
	item.owner=-1
	item.protect=0
	item.motion=item.sprite.position.direction_to(goal)*(1240 if locked else 820)
	item.sprite.z_index=135
	b.hook=null
	b.cooldown=.42
	b.surge=.17
	sfx("launch",.33 if cpu(i) else .8)
	if not locked:
		item.credit=-1
		item.value=0
		popup(b.position-Vector2(0,76),"SHORT!",PAPER)

func _move(i:int,dt:float):
	var b=crew[i]
	for k in ["cooldown","flash","theft","surge"]:
		b[k]=maxf(0,b[k]-dt)
	var intent=_bot(b,i) if cpu(i) else [stick(i),held(i) or tap(i),tap(i,"x")]
	b.vel=b.vel.move_toward(intent[0]*(345 if b.hook else 408),dt*4840)
	b.position+=b.vel*dt
	if b.hook:
		b.dir=1 if b.hook.kind else -1
	elif absf(intent[0].x)>.12:
		b.dir=signf(intent[0].x)
	b.buffered=.14 if intent[2] else maxf(0,b.buffered-dt)
	if b.cooldown>0:
		return
	if b.hook:
		if b.buffered>0 or _range(b)<127:
			b.buffered=0
			_fire(b,i)
	elif b.buffered>0 and b.theft<=0:
		b.buffered=0
		var other=_nearest(i,true,STEAL)
		b.theft=.72
		b.surge=.18
		if other:
			_hook(b,other,i)
		else:
			sfx("zip",.43)
	elif intent[1]:
		var loose=_nearest(i,false,PULL)
		if loose:
			_hook(b,loose,i)

func _fly(item:Scrap,dt:float):
	item.protect=maxf(0,item.protect-dt)
	if item.sleep>0:
		item.sleep-=dt
		if item.sleep<=0:
			_spawn(item)
		return
	var pos=item.sprite.position
	if item.owner>=0:
		var b=crew[item.owner]
		var anchor=_target(b)
		item.motion+=((anchor-pos)*184.0+(b.vel-item.motion)*22.0)*dt
		item.sprite.position=pos+item.motion*dt
		item.sprite.rotation=clampf(item.motion.x*.00068,-.5,.5) if not reduced else 0
		return
	if item.flight>0:
		var end=BINS[item.kind]
		if item.credit>=0 and pos.distance_to(end)<55:
			var i=item.credit
			scores[i]+=item.value
			bite[item.kind]=.29
			popup(end-Vector2(0,61),"+$%d"%item.value,hue(i))
			burst(end,hue(i),10)
			sfx("chomp",.29 if cpu(i) else .89)
			item.sprite.visible=false
			item.sleep=.54
			item.flight=0
			return
		item.flight-=dt
		if item.flight<=0:
			item.motion*=.09
			item.sprite.z_index=1
	if item.flight<=0:
		item.motion.x+=sin(wave+elapsed*1.7+item.index)*dt*34
		item.motion=item.motion.limit_length(89)
		for k in 2:
			var lo=287 if k==0 else 245
			var hi=993 if k==0 else 645
			if pos[k]<lo or pos[k]>hi:
				item.motion[k]=(1 if pos[k]<lo else -1)*maxf(absf(item.motion[k]),40)
				pos[k]=clampf(pos[k],lo,hi)
	item.sprite.position=pos+item.motion*dt
	if not reduced:
		item.sprite.rotation+=dt*(9 if item.flight>0 else item.motion.x*.009)

func step(dt:float):
	for j in n:
		_move((j+int(elapsed*60))%n,dt)
	for i in n:
		var b=crew[i]
		for j in range(i+1,n):
			var gap=b.position-crew[j].position
			if gap.length()<79:
				var push=gap.normalized()*(79-gap.length())*.24
				b.position+=push
				crew[j].position-=push
		b.position=b.position.clamp(Vector2(179,272),Vector2(1101,650))
		var running=b.vel.length()>32
		var state=("carry" if running else "hold") if b.hook else ("move" if running else "idle")
		b.rig.pose("stumble" if b.flash>0 else state,elapsed,b.dir)
		b.badge.position=Vector2(0,-101 if n>5 else -114)
		b.z_index=2+int(b.position.y/11)
		b.tool.position.x=b.dir*(38+32*b.surge)
		b.tool.flip_h=b.dir<0
		b.tool.modulate=PAPER if b.hook or b.theft<=0 else Color("938495")
	Jumper.place_tags(crew)
	for item in scrap:
		_fly(item,dt)
	for j in 2:
		bite[j]=maxf(0,bite[j]-dt)
		if not reduced:
			jaws[j].scale.y=.96-.21*sin(bite[j]*PI/.29)
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"The dumpsters split the tips." if scores.max()>0 else "Both dumpsters went hungry.")

func _draw():
	for j in 2:
		var spot=BINS[j]
		word(spot.x,262,"NUTS" if j==0 else "CANS",33,COLORS[j],146,true,5)
		word(spot.x,590,"+$2",25,PAPER,133,true,4)
		word(spot.x,622,"LONG SHOT",20,COLORS[j],147,true,3)
	for item in scrap:
		if item.sleep>0:
			continue
		var p=item.sprite.position
		if item.rare:
			draw_circle(p,32,Color("fff693"),false,4,true)
			twinkle(p+Vector2(21,-25),12,GOLD)
		if item.flight>0:
			if item.credit>=0:
				draw_line(p,p-item.motion*.055,hue(item.credit),8,true)
			continue
		if item.owner<0:
			draw_circle(p,27,Color("1b182c9c"))
			continue
		var b=crew[item.owner]
		var start=b.position+b.tool.position
		draw_line(start,p,hue(item.owner),5,true)
		draw_circle(p,27,hue(item.owner),false,4,true)
		if not cpu(item.owner):
			var d=_range(b)
			var goal=BINS[item.kind]
			var end=p.direction_to(goal)
			var a=p+end*39
			var dest=p+end*minf(101,p.distance_to(goal)-12)
			var c=LIME if d<=REACH else COLORS[item.kind]
			draw_line(a,dest,c,5,true)
			for side in [-1,1]:
				draw_line(dest,dest-end.rotated(.59*side)*18,c,5,true)
			var caption="X   +$%d"%((2 if d>=285 else 1)+int(item.rare)) if d<=REACH else ("< NUT" if item.kind==0 else "CAN >")
			word(b.position.x,b.position.y+17,caption,23,c,112,true,5)
	for i in n:
		var b=crew[i]
		var mid=b.position-Vector2(0,38)
		draw_circle(b.position,37,Color(hue(i),.29))
		if b.surge>0:
			draw_arc(mid,STEAL*(1-b.surge*4),0,TAU,36,Color(hue(i),b.surge*4),5,true)
		if not cpu(i) and not b.hook and b.cooldown<=0:
			var rival=_nearest(i,true,STEAL) if b.theft<=0 else null
			var loose=_nearest(i,false,PULL)
			if rival:
				word(b.position.x,b.position.y+18,"X STEAL",21,LIME,105,true,4)
			if loose:
				draw_dashed_line(mid,loose.sprite.position,hue(i),3,9)
				draw_arc(loose.sprite.position,33,0,TAU,30,hue(i),3,true)
