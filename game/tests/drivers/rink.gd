extends RefCounted

# Stick and button events at two cadences. Read only visible positions, the
# power gauge, timers and track marks. No state or physics intervention.
var intent=[[Vector2.ZERO,false,false],[Vector2.ZERO,false,false]]

func drive(g,i:int,frame:int)->Array:
	if frame%(5+2*i)!=0:
		return intent[i]
	if g.meta_info.id=="vacuum":
		intent[i]=_laundry(g,i)
	elif g.meta_info.id=="curling":
		intent[i]=_ice(g,i)
	return intent[i]

func _laundry(g,i):
	if i==g.solo:
		var target=Vector2.RIGHT
		var best=INF
		for j in g.n:
			if j==i or g.ghosts[j].wait>0 or g.ghosts[j].immune>0:
				continue
			var d=g.ghosts[j].b.position-g.HUB
			var cost=d.length()+absf(d.angle_to(g.aim))*110
			if cost<best:
				best=cost
				target=d.normalized()
		return [target,true,target.dot(g.aim)>.91 and g.turbo_wait<=0]
	var ghost=g.ghosts[i]
	if ghost.wait>0:
		return [Vector2.ZERO,false,false]
	var pos=ghost.b.position
	var out=g.HUB.direction_to(pos)
	var exposed=g.suction and g._inside(pos)
	var rotation=signf(g.aim.cross(out)) if exposed else (1 if i==0 else -1)
	var run=out*.42-out.orthogonal()*rotation
	if pos.y<270 and run.y<0 or pos.y>589 and run.y>0:
		run.y*=.14
		run.x=signf(pos.x-g.HUB.x)
	var toss=exposed and ghost.sock<=0 and g.screen<=0
	return [run.normalized(),exposed and ghost.cool<=0 and not toss,toss]

func _ice(g,i):
	var c=g.chairs[i]
	if g.settled or g.clock<(.18 if i==0 else [.39,.64,.12,.54,.27][g.heat]):
		return [Vector2.ZERO,false,false]
	var gap=g.center-c.b.position
	if not c.launched:
		var dir=Vector2.ZERO if i==0 else gap.rotated([.0,.06,-.036,.14,.0][g.heat]).normalized()
		return [dir,c.power<(.56 if i==0 else [.74,.58,.85,.46,.63][g.heat]),false]
	var speed=c.v.length()
	var brake=speed>180 and not c.braked and gap.length()<speed*speed/(2*g.FRICTION)*(.40 if i==0 else .185)+(.0 if i==0 else speed*.064)
	return [Vector2.ZERO,false,brake]
