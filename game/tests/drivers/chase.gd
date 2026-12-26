extends RefCounted

# Public cues only. One decision every 6–10 physics ticks. The runner sends
# each result as actual left-stick and face-button events on separate devices.
const ARROWS=[Vector2.LEFT,Vector2.UP,Vector2.DOWN,Vector2.RIGHT]
var sitting=[false,false]
var last=[Vector2.ZERO,Vector2.ZERO]

func drive(g,i:int,frame:int) -> Array:
	if frame%(7+i*2)!=0:
		return [last[i],false,sitting[i] if g.meta_info.id=="seated" else false]
	var action=[]
	match g.meta_info.id:
		"seated":
			action=_seated(g,i)
			sitting[i]=action[2]
		"kaiju":
			action=_kaiju(g,i)
		"shadow":
			action=_chase(g,i)
		"office":
			action=_file(g,i)
		"taxi":
			action=_drive(g,i)
		"button":
			action=_show(g,i)
		_:
			return [Vector2.ZERO,false,false]
	# Tap only when the on-screen cooldown, floor contact, or lock permits it.
	match g.meta_info.id:
		"shadow":
			action[1]=action[1] and g.counters[i].cool<=0
			action[2]=action[2] and g.counters[i].ability<=0
		"office":
			action[1]=action[1] and g.staff[i].is_on_floor()
			action[2]=action[2] and g.employees[i].cool<=0
		"taxi":
			action[1]=action[1] and g.drivers[i].cool<=0
		"button":
			action[1]=action[1] and (not g.planted if i==g.solo else not g.eyes[i].locked)
			action[2]=action[2] and (not g.scan_spent if i==g.solo else not g.eyes[i].fake)
	last[i]=action[0]
	return action

func _chase(g,i:int) -> Array:
	var here=g.bodies[i].position
	var finish=g.EXIT
	var target=finish
	var best=INF
	if g.solo==i:
		for j in g.n:
			if j==i:
				continue
			var other=g.bodies[j].position
			var cost=here.distance_to(other)
			if g.holders.has(j):
				cost-=480
			if cost<best:
				best=cost
				target=other
	else:
		if not g.holders.has(i):
			for j in g.total:
				if g.holders[j]!=-1:
					continue
				var dock=g.dock_keys[j].position
				var cost=dock.distance_to(here)
				if j==i:
					cost-=175
				if cost<best:
					best=cost
					target=dock
			if best==INF:
				target=g.bodies[g.solo].position
	# Reuse the board's static obstacle graph for navigation only.
	var move=g._route(here,target)
	if i==g.solo:
		return [move,here.distance_to(target)>95,here.distance_to(target)<104]
	var gap=here.distance_to(g.bodies[g.solo].position)
	return [move,gap<128 or g.holders.has(i),gap<146]

func _file(g,i:int) -> Array:
	var pos=g.staff[i].position
	var target=g.tray.position
	var best=INF
	if g._carrying(i)<0:
		for f in g.forms:
			var dest=f.pic.position
			if f.owner>=0:
				dest=g.staff[f.owner].position
			var distance=absf(dest.x-pos.x)
			if distance<best:
				target=dest
				best=distance
	var jump=target.y<388 and absf(pos.x-target.x)<94
	for chair in g.chairs:
		var dx=chair.position.x-pos.x
		if dx*chair.linear_velocity.x<0 and absf(dx)<157:
			jump=true
	var swat=false
	for j in g.n:
		var gap=g.staff[j].position-pos
		if i!=j and absf(gap.x)<109 and absf(gap.y)<90:
			swat=true
	var run=signf(target.x-pos.x) if absf(target.x-pos.x)>12 else 0
	return [Vector2(run,0),jump,swat]

func _drive(g,i:int) -> Array:
	var cab=g.cabs[i]
	var progress=g.route.get_closest_offset(cab.position)
	var lookahead=106+i*16
	var aim=g._point(progress+lookahead)
	var direction=cab.position.direction_to(aim)
	# P1 uses cardinal directions. P2 tracks the bend with analog steering.
	if i==0:
		direction=Vector2(signf(direction.x),0) if absf(direction.x)>absf(direction.y) else Vector2(0,signf(direction.y))
	var turn=absf(cab.velocity.angle_to(direction))
	return [direction,absf(direction.x)>.92 and turn<.28,turn>.88 and cab.velocity.length()>200]

func _show(g,i:int) -> Array:
	if g.triggered:
		return [Vector2.ZERO,false,false]
	if g.solo==i:
		# A human host sees only the currently occupied pads, including fakes.
		var count=[0,0,0,0]
		for j in g.n:
			if j!=i:
				count[g._present_lane(j)]+=1
		var focus=count.find(count.max())
		return [ARROWS[focus],g.time>3.64,g.time>3.09 and g.time<3.36]
	var first=(2*i+g.heat)%4
	var last_pick=(first+1+int(i==1))%4
	return [ARROWS[last_pick if g.time>4.18 else first],g.time>4.93,g.time>2.65 and g.time<2.96]

func _kaiju(g,i:int) -> Array:
	if i==g.solo:
		# Alternate outer blocks so the crew has to cross the city.
		var block=0 if g.turn_count%2==0 else 2
		var aim=g.CENTERS[block]+(98 if block==2 else -98)
		var d=aim-g.solo_x
		return [Vector2(clampf(d/36,-1,1),0),absf(d)<123 and g.reload_time<=.12,g.roar_time<=0 and g.reload_time<.10]
	var b=g.crew[i].body
	var goal=g.CENTERS[g.zone]+(-66 if i==0 else 66)
	if g.target>=0:
		goal=g.pads[g.target].position.x
	var dx=goal-b.position.x
	var wave_gap=absf(g.origin-b.position.x)-g.wave_radius()
	var hop=g.wave>.21 and wave_gap<126 and b.is_on_floor()
	return [Vector2(clampf(dx/32,-1,1),0),hop,g.target>=0 and absf(dx)<72]


func _seated(g,i:int) -> Array:
	var a=g.aisle[i]
	# P1 gambles on the snack chair, P2 tries to reach another exit.
	if g.mode==g.WATCH:
		return [Vector2.ZERO,false,true]
	var snack=g.CHAIRS[a.snack]-a.x
	if g.mode==g.WARN:
		if i==0 and absf(snack)<g.remaining*277+29:
			if absf(snack)<50:
				return [Vector2.ZERO,false,true]
			return [Vector2(signf(snack),0),false,false]
		if g.remaining<(.32 if i==0 else .09):
			return [Vector2.ZERO,false,true]
	return [Vector2.RIGHT,a.cool<.10 and (g.mode==g.GO or g.remaining>.44),false]
