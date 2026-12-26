extends "res://core/arena.gd"
const Portrait:=preload("res://games/mirror/portrait.gd")
const ROOT:="res://games/mirror/"
const ART:=[ROOT+"hall.svg",ROOT+"spook.svg",ROOT+"glass.svg",ROOT+"bellhop.svg"]
const DIRS:=[Vector2.LEFT,Vector2.UP,Vector2.RIGHT,Vector2.DOWN]
const NAMES:=["LEFT","UP","RIGHT","DOWN"]
const PLACES:=[Vector2(318,396),Vector2(640,228),Vector2(962,396),Vector2(640,568)]
const CLUES:=["THE HAT","EYE COUNT","THE MOUTH","THE HAND","THE GAZE","THE PROP","THE PUPILS","THE STARS"]
const CREAM:=Color("fff0d3")
const GOLD:=Color("ffd269")
const RED:=Color("ff7791")
const ICE:=Color("7bfed2")
const CASE_TIME:=5.0
const LOCK_TIME:=3.8
var glass:Texture2D
var body:Texture2D
var viewers:=[]
var case_no:=-1
var deck:=[]
var faces:=[]
var age:=0.0
var revealed:=false
var correct:=-1
var clue:=0

static func info()->Dictionary:
	return {
		"id":"mirror","title":"The Wrong Reflection","mode":"Free","min":2,"max":8,
		"duration":40,"tagline":"Four haunted mirrors. Just one terrible impersonator.",
		"objective":"Find the odd ghost. Hold its direction and press A or X.",
		"rules":["Find the one ghost that looks different.","Hold its direction and press A for +2.","Or bet with X for +4 or −3. Fastest hit +1."],
		"controls":["Aim at mirror","Safe +2","Risk +4 / −3"],"roles":["Sleuth"],
		"metric":"POINTS","color":"83ffda","assets":ART,"prop":ART[1]
	}

func begin():
	picture(ART[0],self,Vector2(640,360)).z_index=-20
	glass=load(ART[2])
	body=load(ART[3])
	# Each visible trait is tested once. Start with bigger differences.
	for band in [[0,1,3],[2,4,5],[6,7]]:
		band.shuffle()
		deck.append_array(band)
	for i in n:
		var total:=ceili((n-i%2)*.5)
		var x:=91 if i%2==0 else 1189
		var y:=425.0+(floori(i*.5)-(total-1)*.5)*146
		var rig=actor(i,self,Vector2(x,y),.79 if total>2 else 1.04,false)
		viewers.append({"rig":rig,"x":x,"y":y,"pick":-1,"aim":-1,"grace":0.0,"last":-1.0,
			"when":0.0,"bet":false,"swing":0,"hint":0.0,"queued":0.0,"risk":false})
	_deal()

func _deal():
	case_no+=1
	age=0
	revealed=false
	correct=-1
	clue=deck[case_no]
	var shared:=randi_range(0,255)
	faces=[shared,shared,shared,shared]
	faces[randi_range(0,3)]=shared^(1<<clue)
	status="CASE  %d / 8    •    Find the odd ghost    •    Hold its direction + A or X    •    Fastest correct +1"%(case_no+1)
	for v in viewers:
		v.pick=-1
		v.aim=-1
		v.swing=0
		v.grace=0.0
		v.queued=0.0
		v.hint=0.0
		v.when=randf_range(.86,1.84)+[.83,.35,.08][difficulty]+case_no*.074
	if case_no>0: sfx("shield",.78)

# A direction is private. Buffer either half of the chord so near-simultaneous
# inputs count even when a thumb lands on the button just before the stick.
func _human(v,i:int,dt:float):
	v.grace=maxf(0,v.grace-dt)
	v.hint=maxf(0,v.hint-dt)
	v.queued=maxf(0,v.queued-dt)
	var d:=stick(i)
	if d.length()>.45:
		v.aim=(0 if d.x<0 else 2) if absf(d.x)>absf(d.y) else (1 if d.y<0 else 3)
		v.grace=.32
	elif v.grace<=0:
		v.aim=-1
	if tap(i) or tap(i,"x"):
		v.queued=.16
		v.hint=.65
		v.risk=tap(i,"x") and not tap(i)
	if v.aim>=0 and v.queued>0:
		_lock(v,v.aim,v.risk)
		sfx("click",.63)

func _lock(v,pick:int,bet:bool):
	v.pick=pick
	v.bet=bet
	v.last=age

func _bot(v):
	if age<v.when: return
	# Inspect each visible ghost. Commit to the stake before judging the clue.
	var stake:bool=randf()<[.18,.42,.74][difficulty]
	var seen:=_odd()
	if randf()<[.39,.21,.075][difficulty]+case_no*.025:
		_lock(v,randi_range(0,3),stake)
	else:
		_lock(v,seen,stake)

func _odd()->int:
	for j in 4:
		if faces.count(faces[j])==1: return j
	return -1

func _reveal():
	revealed=true
	correct=_odd()
	var earliest:=INF
	var hits:=0
	for v in viewers:
		if v.pick==correct:
			earliest=minf(earliest,v.last)
			hits+=1
	for i in n:
		var v=viewers[i]
		if v.pick==correct:
			v.swing=(4 if v.bet else 2)+int(v.last==earliest)
			burst(v.rig.position-Vector2(0,48),tint(i),4)
		elif v.pick>=0 and v.bet:
			v.swing=-mini(3,scores[i])
		scores[i]+=v.swing
	status="CASE  %d / 8    •    %s    •    Check %s    •    %d of %d spotted it!"%[case_no+1,NAMES[correct],CLUES[clue],hits,n]
	sfx("reveal" if hits else "hit",.74)

func step(dt:float):
	if case_no<7 and elapsed>=(case_no+1)*CASE_TIME: _deal()
	age=elapsed-case_no*CASE_TIME
	if age>=LOCK_TIME and not revealed: _reveal()
	for i in n:
		var v=viewers[i]
		if not revealed and v.pick<0:
			if cpu(i): _bot(v)
			else: _human(v,i,dt)
		var pose:="hold" if v.pick>=0 else "idle"
		if revealed: pose="win" if v.swing>0 else "lose"
		v.rig.pose(pose,elapsed,1 if i%2==0 else -1)
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"The hotel has billed you for four mirrors.")

func _draw():
	if viewers.is_empty(): return
	var big:=3 if session.settings.large else 0
	for j in 4:
		var at:Vector2=PLACES[j]
		var found:=revealed and j==correct
		draw_texture_rect(glass,Rect2(at-Vector2(144,122),Vector2(288,244)),false)
		var centre:=at+Vector2(0,3)
		Portrait.paint(self,body,centre,faces[j],.96,0.0 if reduced or revealed else age)
		if found:
			var marker:=centre+Portrait.detail(1<<clue,faces[j])*.96
			var rim:=PackedVector2Array()
			var radii:=Vector2(70,37) if clue in [1,4,6] else (Vector2(49,30) if clue==0 else Vector2(32,32))
			for k in 43:
				rim.append(marker+radii*Vector2.from_angle(k*TAU/42))
			draw_polyline(rim,INK,9,true)
			draw_polyline(rim,GOLD,5,true)
		var badge:Vector2=at-DIRS[j]*[159,107,159,119][j]
		var color:=GOLD if found else (Color("635679") if revealed else ICE)
		tile(badge.x-45,badge.y-18,90,36,color,INK,4,12,3)
		word(badge.x,badge.y,NAMES[j],26+big,INK,78,true)
	var accent:=GOLD if revealed else ICE
	tile(529,362,222,62,INK,accent,3,13,4)
	if revealed:
		word(640,392,CLUES[clue]+"!",32+big,GOLD,209,true)
	else:
		word(640,384,"ODD ONE OUT?",27+big,CREAM,207,true)
		draw_rect(Rect2(544,405,192,8),Color("4f3e63"))
		draw_rect(Rect2(544,405,192*maxf(0,1-age/LOCK_TIME),8),ICE if age<2.95 else RED)
	for j in 2:
		var x:=318 if j==0 else 962
		var col:=ICE if j==0 else GOLD
		tile(x-118,157,236,82,INK,col,4,17,6)
		word(x,185,"A    SAFE" if j==0 else "X    RISK",33+big,col,207,true)
		word(x,217,"+2    or    0" if j==0 else "+4    or    −3",26+big,CREAM,208,true)
		word(x,592,"HOLD DIRECTION" if j==0 else "THEN A OR X",32+big,CREAM,253,true,6)
	for i in n:
		var v=viewers[i]
		var x:float=v.x
		var y:float=v.y+16
		var col:=tint(i)
		var caption:="LOCKED" if v.pick>=0 else ("A / X" if v.aim>=0 else ("AIM!" if v.hint>0 else "LOOK"))
		var fg:=PAPER
		if revealed:
			caption=("%+d"%v.swing if v.swing!=0 else ("PASS" if v.pick<0 else "MISS"))
			if v.swing in [3,5]: caption="1st  "+caption
			fg=ICE if v.swing>0 else RED
		tile(x-76,y-20,152,42,INK,col,3,12,4)
		tile(x-72,y-16,49,34,col,Color.TRANSPARENT,0,8)
		word(x-48,y,"P%d"%(i+1),23+big,INK,43,true)
		word(x+25,y,caption,24+big,fg,85,true)
