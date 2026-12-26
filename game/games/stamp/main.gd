extends "res://core/arena.gd"
# Each desk has a separate in-tray and uses the same eight-second memo.
const ROOT := "res://games/stamp/"
const ART := [ROOT+"office.svg", ROOT+"chief.svg", ROOT+"duck.svg", ROOT+"ghost.svg",
	ROOT+"bean.svg", ROOT+"shroom.svg", ROOT+"planet.svg", ROOT+"fang.svg"]
const CREAM := Color("fff1d4")
const OK := Color("79f1bd")
const RED := Color("ff836f")
const GOLD := Color("ffd54f")
const MEMO := 8.0
const FAST := 0.8
const REASONS := ["Loose ankles", "Board mutiny", "Tax hiccups", "Inbox rash",
	"Blank stare", "Lost my lunch", "Desk migration", "Printer grief", "Annual panic",
	"Emergency nap", "Lunch appeal", "Chair funeral", "Boss allergy", "Pet jury duty",
	"Mandatory joy", "Hat crisis", "Sleep audit", "Paid screaming", "Sock rescue"]
var desks := []
var icons: Array[Texture2D] = []
var deck := [0,1,2,3,4,5]
var policy := -1
var first := 0
var second := 1
var width := 0.0
var chief: Sprite2D

static func info() -> Dictionary:
	return {
		"id":"stamp", "title":"Stamp of Disapproval", "mode":"Free", "min":2, "max":8,
		"duration":40, "tagline":"Paid leave is for people with the right duck.",
		"objective":"A approves a match. X denies the rest. Most points wins.",
		"rules":["Read the memo above your desk.", "A if your file matches. X if not.",
			"Right +2, fast +3. Wrong costs 2 and jams."],
		"controls":["No / Yes", "Approve", "Deny"], "roles":["Clerk"],
		"metric":"POINTS", "color":"ffbd65", "assets":ART, "prop":ART[1]
	}

func begin():
	picture(ART[0], self, Vector2(640,360)).z_index = -20
	chief = picture(ART[1], self, Vector2(92,192), .80)
	for j in range(2,ART.size()):
		icons.append(load(ART[j]))
	deck.shuffle()
	var cols := maxi(2, ceili(n / 2.0))
	var lane := 1240.0 / cols
	width = lane - 14
	for i in n:
		var col := i % cols
		var row := int(i / cols)
		var total := mini(cols,n-row*cols)
		var x := 640 + (col-(total-1)*.5)*lane
		var y := 485 if n==2 else 378+row*217
		var rig = actor(i,self,Vector2(x-width*.36,y+68),1.12 if n==2 else minf(width/410.0,.80),false)
		var rng = RandomNumberGenerator.new()
		rng.seed = randi()
		desks.append({"x":x,"y":y,"rig":rig,"rng":rng,"row":[],"age":0.0,"cool":0.0,
			"think":0.0,"latched":false,"verdict":0,"reason":"","bag":[],"chain":0,"needed":""})
	_change()

func _change():
	policy += 1
	first = deck[policy]
	second = deck[policy+1]
	status = "MEMO  %d / 5     •     Correct +2     •     Fast +3     •     Wrong −2 and a jam" % (policy+1)
	for desk in desks:
		if desk.cool <= 0:
			# Reprint unfinished files without skipping a verdict in the bag.
			if policy>0: desk.bag.append(desk.desired)
			_deal(desk)
	if policy>0: sfx("zip",.75)

func accepts(row: Array) -> bool:
	var a := first in row
	var b := second in row
	match policy:
		0: return a
		1: return not a
		2: return a or b
		3: return a and b
		_: return a and not b

func _deal(s):
	# Draw from each half of the rule equally, even on a rare two-icon match.
	var rng: RandomNumberGenerator = s.rng
	if s.bag.is_empty():
		s.bag = [true,true,true,true,false,false,false,false]
	var desired:bool = s.bag.pop_at(rng.randi_range(0,s.bag.size()-1))
	s.desired = desired
	var pool := []
	for a in 4:
		for b in range(a+1,5):
			for c in range(b+1,6):
				if accepts([a,b,c])==desired:
					pool.append([a,b,c])
	s.row = pool[rng.randi_range(0,pool.size()-1)]
	for k in [2,1]:
		var j := rng.randi_range(0,k)
		var tmp = s.row[k]
		s.row[k] = s.row[j]
		s.row[j] = tmp
	var idx := rng.randi_range(0,REASONS.size()-1)
	for _try in REASONS.size():
		if not desks.any(func(other): return other.reason==REASONS[idx]): break
		idx = (idx + 1)%REASONS.size()
	s.reason = REASONS[idx]
	s.age = 0.0
	s.cool = 0.0
	s.verdict = 0
	s.think = rng.randf_range(.54,1.2) + [.50,.09,-.12][difficulty] + policy*.055

func _decide(i:int,s,choice:bool):
	if accepts(s.row)==choice:
		s.chain += 1
		s.verdict = 3 if s.age <= FAST else 2
		s.cool = .36
		scores[i] += s.verdict
		if not cpu(i):
			sfx("combo" if s.chain%5==0 else "hit",.84)
			if s.chain%5==0: burst(s.rig.position-Vector2(0,41),GOLD)
	else:
		s.chain = 0
		s.needed = "Needed X" if choice else "Needed A"
		s.verdict = -1
		s.cool = 1.32
		scores[i] = maxi(0,scores[i]-2)
		if not cpu(i): sfx("buzz",.62)

func step(dt:float):
	if not reduced:
		chief.rotation = -.06 + .06*sin(elapsed*3)
	for i in n:
		var s = desks[i]
		var dx := stick(i).x
		var moved: bool = not s.latched and absf(dx)>.58
		if absf(dx)<.34: s.latched = false
		elif moved: s.latched = true
		if s.cool>0:
			s.cool -= dt
			if s.cool<=0: _deal(s)
		elif s.age>=s.think and cpu(i):
			var guess := accepts(s.row)
			if s.rng.randf() < [.26,.115,.055][difficulty]+policy*.019:
				guess = not guess
			_decide(i,s,guess)
		elif moved or tap(i,"a") or tap(i,"x"):
			_decide(i,s,tap(i,"a") or (moved and dx>0 and not tap(i,"x")))
		else:
			s.age += dt
		s.rig.pose("stumble" if s.verdict<0 else ("win" if s.verdict>0 else "idle"),elapsed,1)
	# A press at the exact boundary is still judged against the last visible memo.
	if policy<4 and elapsed>=(policy+1)*MEMO: _change()
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"Your own leave request was eaten.")

func _icon(which:int,x:float,y:float,size:float):
	draw_texture_rect(icons[which],Rect2(x-size*.5,y-size*.5,size,size),false)

func _draw():
	if desks.is_empty(): return
	tile(143,118,1087,138,Color("183443"),INK,5,19,6)
	tile(175,141,239,83,RED,INK,3,13)
	word(295,182,"X    DENY",34,INK,217,true)
	tile(970,141,235,83,OK,INK,3,13)
	word(1088,182,"A    APPROVE",31,INK,210,true)
	tile(425,137,534,91,CREAM,INK,3,12)
	if policy<2:
		word(643,182,"HAS" if policy==0 else "NO",41,INK,143,true)
		_icon(first,771,182,87)
	else:
		word(497,182,"HAS",36,INK,104,true)
		_icon(first,604,182,87)
		word(741,182,["OR","AND","BUT NO"][policy-2],35,INK,144,true)
		_icon(second,870,182,87)
	var remain := (policy+1)*MEMO-elapsed
	draw_rect(Rect2(176,236,1025*clampf(remain/MEMO,0,1),7),GOLD if remain>1 else RED)
	for i in n:
		_draw_desk(i,desks[i])

func _draw_desk(i:int,s):
	var x:float = s.x
	var y:float = s.y
	var w := width
	var px := x+w*.124
	var badge := x-w*.36
	var paper := w*.682
	var large := n==2
	var h := 272.0 if large else 194.0
	var top := y-h*.5
	var scale_icon := minf(paper/3.08,h*.52 if large else 75.0)
	var jam:bool = s.verdict<0
	tile(x-w*.5,top,w,h,Color("183443"),INK,4,16,7)
	tile(x-w*.5+6,top+6,w-12,h-12,Color("183443"),tint(i),3,12)
	tile(badge-w*.107,top+14,w*.214,36,tint(i),INK,2,10)
	word(badge,top+31,"P%d"%(i+1),24,INK,62,true)
	var delta := 0.0 if reduced or s.cool>0 else 10*(1-smoothstep(0,.13,s.age))
	var sheet := top+15+delta
	tile(px-paper*.5+4,top+21,paper,h-31,Color("edb367"),INK,2,7)
	tile(px-paper*.5,sheet,paper,h-34,CREAM,INK,2,7)
	word(px,sheet+21,s.needed if jam else s.reason,24,Color("b4223b") if jam else Color("563648"),paper-12)
	draw_line(Vector2(px-paper*.45,sheet+40),Vector2(px+paper*.45,sheet+40),Color("cfa983"),2)
	for j in 3:
		_icon(s.row[j],px+(j-1)*paper*.31,y+delta,scale_icon)
	var mark := y+h*.5-44+delta
	if s.verdict!=0:
		var txt := "JAM  −2" if jam else ("FAST  +3" if s.verdict==3 else "FILED  +2")
		var col := Color("b4223b") if jam else Color("126552")
		tile(px-paper*.46,mark-19,paper*.92,38,col,INK,2,6)
		word(px,mark,txt,26,PAPER,paper*.83,true)
		if jam: draw_rect(Rect2(px-paper*.44,mark+16,paper*.88*s.cool/1.32,4),RED)
	else:
		var fast := clampf(1.0-s.age/FAST,0,1)
		draw_rect(Rect2(px-paper*.44,mark-19,paper*.88*fast,6),Color("ff9536"))
		word(px,mark+4,"X  NO     A  YES",23,INK,paper-12,true)
