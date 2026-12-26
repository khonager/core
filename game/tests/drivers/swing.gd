extends RefCounted
var direction := [1,-1]

## Steer with the same visible landmarks and release windows as local players.
func drive(g,i:int,frame:int)->Array:
	if g.meta_info.id=="grapple":
		return _swing(g,i,frame)
	if g.meta_info.id=="kittens":
		return _rescue(g,i,frame)
	return [Vector2.ZERO,false,false]

func _rescue(g,i:int,frame:int)->Array:
	var net = g.nets[mini(i/2,g.nets.size()-1)]
	var remain:float=net.duration-net.time
	var steer:=0.0
	if net.driver==i and net.time>.32 and remain>0:
		steer=clampf((net.aim-net.x-.078*net.vx)/48,-1,1)
	var lift:bool=net.spring==i and not net.ready and remain<.52 and remain>0 and frame%8==i%8
	var reach:bool=net.pulled<0 and remain<.42 and remain>0 and (net.helper==i or (net.helper==-1 and net.driver==i))
	return [Vector2(steer,0),lift,reach]

func _swing(g,i:int,frame:int)->Array:
	var r=g.riders[i]
	if frame==0:
		direction[i]=1 if r.position.x<640 else -1
	if absf(r.position.x-640)>506:
		direction[i]=1 if r.position.x<640 else -1
	var travel:int=direction[i]
	var hold:bool=r.free_time>.22+i*.07 and (r.position.y>474 or r.v.y>172)
	if r.hook>=0:
		var lead:float=(r.position.x-g.HOOKS[r.hook].x)*travel
		hold=lead<67+i*19 and r.held_time<1.13
	var dash:bool=r.hook<0 and not hold and r.position.y>493 and r.cooldown<=0 and frame%13==i
	return [Vector2(travel*.96,0),hold,dash]
