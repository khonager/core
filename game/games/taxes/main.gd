extends "res://core/arena.gd"
const PATH="res://games/taxes/"
const FEE=Color("ff3e53")
const GOLD=Color("ffdf57")
const GREEN=Color("68f6b3")
const DIRS=[Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
var pads=[]
var accountants=[]
var coins=[]
var danger=[]
var refunds=[]
const REFUND=3
var lockout=false
var timer=3.0
var wave=0
var coin_tex=preload("res://games/taxes/coin.svg")
var forms=preload("res://games/taxes/form.svg")
static func info()->Dictionary:
	return {"id":"taxes","title":"The Floor Is Taxes","mode":"Free","min":2,"max":8,"duration":37,
		"tagline":"Nobody reads the fine print on a trapdoor.",
		"rules":["Collect coins. Red X coins pay 2.","Stand on +3 when red forms drop.","Leap gaps. A fall costs 2 coins."],
		"controls":["Aim","Hop 1","Leap 2"],"roles":["Taxpayer"],
		"assets":[PATH+"bg.svg",PATH+"form.svg",PATH+"coin.svg"],"color":"ffb171","metric":"COINS"}

func center(cell:Vector2i)->Vector2:
	return Vector2(157+193*cell.x,230+136*cell.y)
func inside(cell:Vector2i)->bool:
	return cell.x>=0 and cell.x<6 and cell.y>=0 and cell.y<4

func begin():
	picture(PATH+"bg.svg",self,Vector2(640,360),2.0/3).z_index=-10
	for col in 6:
		for row in 4:
			pads.append(Vector2i(col,row))
	var starts=[Vector2i(1,1),Vector2i(4,1),Vector2i(1,2),Vector2i(4,2),Vector2i(0,0),Vector2i(5,0),Vector2i(0,3),Vector2i(5,3)]
	for i in n:
		var at=starts[i]
		var rig=actor(i,self,center(at),.68,false)
		accountants.append({"rig":rig,"badge":tag(i,self,center(at)-Vector2(0,86)),
			"grace":0.0,"plan":false,"request":0,"buffer":0.0,"direction":Vector2i.ZERO,"from":at,"to":at,"aim":Vector2i.RIGHT if at.x<3 else Vector2i.LEFT,"duration":.3,"jump":0.0,"delay":0.0,"stun":0.0,"cd":randf_range(.15,.55)})
	spawn_coins()
	next_wave()

func vacant(pad:Vector2i)->bool:
	for a in accountants:
		if a.to==pad:
			return false
	return true

func spawn_coins():
	var choices=pads.filter(func(c): return vacant(c) and not c in coins and not c in danger and not c in refunds)
	choices.shuffle()
	while coins.size()<clampi(n+2,5,8) and not choices.is_empty():
		coins.append(choices.pop_back())

func next_wave():
	wave+=1
	lockout=false
	timer=maxf(1.05,2.52-wave*.095)
	danger=[]
	var col=randi_range(0,5)
	var row=randi_range(0,3)
	var extra=randi_range(1,3)
	for cell in pads:
		if cell.x==col or cell.y==row or (wave>6 and cell.x==(col+extra)%6):
			danger.append(cell)
	# Everyone can earn a refund, including players who arrive together.
	# Reaching it takes a route choice. Staying until the drop costs time.
	var options=pads.filter(func(c): return not c in danger and not c in refunds)
	options.shuffle()
	options.sort_custom(func(a,b): return vacant(a) and not vacant(b))
	refunds=options.slice(0,1 + n/4) if timer<left else []
	for cell in refunds:
		coins.erase(cell)
	for a in accountants:
		a.plan=randf()<[.23,.46,.74][difficulty]
	sfx("alarm",.37)
	spawn_coins()

func bot_pick(a:Dictionary)->int:
	var plan=a.plan and not lockout
	if plan and a.to in refunds:
		a.cd=timer+.04
		return 0
	var best=10000.0
	var length=0
	for d in DIRS:
		for distance in [1,2]:
			var test=a.to+d*distance
			if not inside(test) or test in danger and (timer<1.05 or lockout):
				continue
			var cost=10.0
			for c in coins:
				cost=minf(cost,c.distance_squared_to(test))
			if not vacant(test):
				cost+=2.4
			if plan:
				for cell in refunds:
					var delta=(cell-test).abs()
					var jumps=ceili(delta.x*.5)+ceili(delta.y*.5)
					if timer>.24+jumps*[1.55,1.04,.59][difficulty]:
						cost=minf(cost,-7.0+2.7*jumps)
			cost+=randf()*[5.4,1.8,.4][difficulty]
			if test in danger:
				cost+=-.25 if test in coins and timer>1.3 else .4
			if cost<best:
				best=cost
				length=distance
				a.aim=d
	a.cd=randf_range(.05,.25)+[1.53,.92,.44][difficulty]
	return length

func fall(i:int,a:Dictionary):
	var loss=mini(2,scores[i])
	scores[i]-=loss
	a.buffer=0.0
	var safe=pads.filter(func(c): return not c in danger and vacant(c))
	if safe.is_empty():
		safe=pads.filter(func(c): return not c in danger)
	a.stun=.82
	a.from=a.to
	a.to=safe.pick_random()
	a.jump=0
	sfx("squawk")
	burst(center(a.from),GOLD)
	popup(center(a.from),"AUDIT  -%d"%loss if loss else "AUDITED!",Color("ff9891"))

func pay_refunds(dt:float):
	var awarded=false
	for i in n:
		var a=accountants[i]
		# Count a jump landing on the drop tick. Give players who were
		# standing on a trapdoor five frames to jump clear.
		if a.jump<=0 and a.to in danger and a.stun<=0:
			a.grace=.085
		if a.to not in refunds or a.stun>0 or a.jump>dt:
			continue
		awarded=true
		scores[i]+=REFUND
		burst(a.rig.position,GREEN,10)
		popup(a.rig.position-Vector2(0,38),"+%d"%REFUND,GREEN)
	if awarded:
		sfx("stamp",.78)
	refunds.clear()

func step(dt:float):
	timer-=dt
	if timer<=0:
		if lockout:
			next_wave()
		else:
			pay_refunds(dt)
			lockout=true
			timer=.79
			sfx("hit")
	if lockout:
		status="FORMS DOWN     •     X leaps over gaps"
	elif refunds.is_empty():
		status="LAST DASH!     •     Grab the last coins"
	else:
		status="Stay on +3 until red drops in %.1f s     •     A hops 1     •     X leaps 2"%timer
	for i in n:
		var a=accountants[i]
		a.stun=maxf(0,a.stun-dt)
		a.grace=maxf(0,a.grace-dt)
		a.cd=maxf(0,a.cd-dt)
		a.delay=maxf(0,a.delay-dt)
		var walk=stick(i)
		if walk.length()>.28:
			# A diagonal tilt close to 45 degrees retains the previous axis.
			var horizontal=absf(walk.x)>absf(walk.y)
			if absf(absf(walk.x)-absf(walk.y))<.10:
				horizontal=a.aim.x!=0
			a.aim=Vector2i(int(signf(walk.x)),0) if horizontal else Vector2i(0,int(signf(walk.y)))
		# Keep a direction-stamped request through the final part of landing.
		# An early button press never repeats on its own or after a fall.
		a.buffer=maxf(0,a.buffer-dt)
		var requested=2 if tap(i,"x") else (1 if tap(i) else 0)
		if requested and a.stun<=0:
			a.request=requested
			a.direction=a.aim
			a.buffer=.22
		if a.jump>0:
			a.jump=maxf(0,a.jump-dt)
			if a.jump<=0:
				a.from=a.to
				a.delay=.055
				sfx("step",.55)
		if a.stun<=0 and a.jump<=0:
			if lockout and a.to in danger and a.grace<=0:
				fall(i,a)
			elif a.to in coins:
				coins.erase(a.to)
				spawn_coins()
				var value=2 if a.to in danger else 1
				scores[i]+=value
				burst(center(a.to),GOLD,9 if value==2 else 6)
				popup(center(a.to)+Vector2(40,-33),"+%d"%value,GOLD)
				sfx("combo" if value==2 else "pickup",.5 if cpu(i) else .83)
			if a.delay<=0 and a.stun<=0:
				var count=0
				if cpu(i) and a.cd<=0:
					count=bot_pick(a)
				elif not cpu(i) and a.buffer>0:
					count=a.request
					a.aim=a.direction
					a.buffer=0.0
				if count and inside(a.to+a.aim*count):
					a.from=a.to
					a.to+=a.aim*count
					a.duration=.235 if count==1 else .375
					a.jump=a.duration
					sfx("bounce" if count==2 else "jump",.34 if cpu(i) else .57)
				elif count and not cpu(i):
					sfx("buzz",.65)
					popup(center(a.to),"EDGE",GOLD)
	# Resolve shared landings after all seats have chosen a destination.
	for i in n:
		var a=accountants[i]
		var fraction=1-a.jump/a.duration
		var point=center(a.from).lerp(center(a.to),fraction)
		if a.stun>0:
			point=center(a.from) if a.stun>.45 else center(a.to)
			a.rig.modulate.a=.4
			a.rig.rotation=0 if reduced else -.75*a.stun
		else:
			a.rig.rotation=0
			a.rig.modulate.a=1
			point.y-=sin(fraction*PI)*minf(32 if reduced else 65,maxf(0,point.y-204))
		var other=accountants.filter(func(b): return b.to==a.to)
		var members=other.size()
		var place=other.find(a)
		var row=place/4
		var columns=mini(members-4*row,4)
		var zoom=.68 if members<=2 else (.57 if members==3 else (.48 if members==4 else .40))
		if members>1:
			point.x+=minf(56.0,164.0/columns)*(place%4-(columns-1)*.5)
			if members>4: point.y+=-20 if row==0 else 21
		a.rig.position=point
		a.rig.scale=Vector2.ONE*zoom
		a.rig.z_index=1+a.to.y*2+row
		a.badge.position=Vector2(point.x,maxf(137,point.y-125*zoom))
		a.badge.scale=Vector2.ONE*(.79 if members>=4 else .9)
		a.rig.pose("stumble" if a.stun>0 else ("jump" if a.jump>0 else "idle"),elapsed,-1 if a.aim.x<0 else 1)
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"The receipts are in. Nobody kept a copy.")

func _draw():
	for i in 23:
		var x=fposmod(i*149.3+(0 if reduced else 37*elapsed),1280)
		var y=153+fposmod(i*97.6+(0 if reduced else 68*elapsed),516)
		draw_set_transform(Vector2(x,y),sin(i+(0 if reduced else elapsed))*.6)
		draw_rect(Rect2(-13,-16,26,34),Color("ffe7b94d"))
		draw_line(Vector2(-9,-7),Vector2(9,-7),Color("802d4b68"),2)
		draw_line(Vector2(-9,0),Vector2(4,0),Color("802d4b68"),2)
	draw_set_transform(Vector2.ZERO)
	for c in pads:
		var at=center(c)
		var marked=c in danger
		if marked and lockout:
			tile(at.x-69,at.y-27,138,52,Color("3d1839"),Color("e7674c"),3,23)
			for k in 3:
				var p=at+Vector2(-30+30*k,-13)
				draw_line(p,p+Vector2(14,22),FEE,7,true)
			continue
		draw_texture_rect(forms,Rect2(at-Vector2(85,41),Vector2(170,85)),false,Color("ff7370") if marked else Color.WHITE)
		if marked:
			if timer<.6:
				draw_line(at+Vector2(-74,26),at+Vector2(-74+148*timer/.6,26),GOLD,6)
			for flip in [-1,1]:
				draw_line(at+Vector2(37,-16*flip),at+Vector2(68,12*flip),Color("9d193c"),8,true)
		if c in refunds:
			var pulse=0.0 if reduced else 2.0*sin(elapsed*8)
			tile(at.x-87,at.y-43,174,88,Color("214b46dc"),GREEN,5,14,4)
			for side in [-1,1]:
				twinkle(at+Vector2(side*69,1),10+pulse,GOLD)
			word(at.x,at.y-4,"+%d"%REFUND,42,GOLD,95,true,6)
			draw_line(at+Vector2(-67,29),at+Vector2(67,29),INK,9)
			draw_line(at+Vector2(-67,29),at+Vector2(-67+134*timer/maxf(1.05,2.52-wave*.095),29),GREEN,7)
			if not vacant(c):
				word(at.x+57,at.y-21,"+%d"%REFUND,23,GOLD,52,true,5)
		if c in coins:
			var coin=at-Vector2(0,18+(0 if reduced else sin(elapsed*5.2+c.x)*4))
			draw_texture_rect(coin_tex,Rect2(coin-Vector2(28,28),Vector2(56,56)),false)
			if marked:
				word(at.x-47,at.y-6,"+2",25,GOLD,52,true,5)
	for i in n:
		var a=accountants[i]
		if cpu(i) or a.jump>0 or a.stun>0:
			continue
		var dir=Vector2(a.aim)
		var at=a.rig.position+Vector2(0,9)
		var size=39 if dir.y else 57
		var pt=at+size*dir
		var valid=inside(a.to+a.aim)
		if not valid:
			draw_circle(pt,16,INK)
			draw_line(pt-Vector2(10,0),pt+Vector2(10,0),FEE,5,true)
			continue
		var arrow=PackedVector2Array([pt+dir*15,pt-dir*10+dir.orthogonal()*13,pt-dir*10-dir.orthogonal()*13])
		draw_colored_polygon(arrow,tint(i))
		arrow.append(arrow[0])
		draw_polyline(arrow,INK,3,true)
		draw_arc(at,23,0,TAU,32,tint(i),4,true)
	tile(243,690,794,22,INK,INK,3,7)
	tile(248,695,maxf(2,784*timer/(.79 if lockout else maxf(1.05,2.52-wave*.095))),12,GREEN if lockout else GOLD,Color.TRANSPARENT,0,4)
