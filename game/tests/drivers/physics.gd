extends RefCounted
var previous=[Vector2.ZERO,Vector2.ZERO]
func drive(g,i:int,frame:int)->Array:
	if g.meta_info.id=="magnet":
		var b=g.crew[i]
		var fire=false
		if frame%(6+3*i)==0:
			if b.hook:
				var goal=g.BINS[b.hook.kind]
				previous[i]=b.position.direction_to(goal+Vector2(0,38))
				fire=g._range(b)<(407 if i==0 else 338) and b.hook.protect<.39
			else:
				var item=g._nearest(i,false,1700)
				previous[i]=b.position.direction_to(item.sprite.position+Vector2(0,38)) if item else Vector2.ZERO
				fire=i==1 and g._nearest(i,true,g.STEAL)!=null and b.theft<=0
		return [previous[i],not fire,fire]
	if g.meta_info.id=="pinball":
		return table(g,i,frame)
	return [Vector2.ZERO,false,false]

func table(g,i:int,frame:int)->Array:
	var m=g.machines[i]
	var tilt=Vector2.ZERO
	var left=false
	var right=false
	if not m.in_play:
		if m.timer<=0 and frame%(9+i*3)==0:
			left=i==0
			right=i==1
	elif frame%(4+i)==0:
		if m.pos.y>296 and m.vel.y>30:
			if absf(m.pos.x-128)<39:
				tilt=Vector2.LEFT if m.pos.x<128 else Vector2.RIGHT
			if m.pos.y>315+i*8:
				left=m.pos.x<=143
				right=m.pos.x>=113
		elif m.pos.y<217 and m.charge<=0 and i==1 and frame%35==0:
			tilt=Vector2(signf(g.bonus.x-m.pos.x),0)
	return [tilt,right,left]
