extends "res://core/arena.gd"
# Move and paint on one simultaneous grid. All strokes on a tick are
# collected before ownership or varnish can change.
const ROOT := "res://games/turf/"
const ART := [ROOT+"derby.svg",ROOT+"roller.svg",ROOT+"blob.svg",ROOT+"shield.svg"]
const DIRS := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
const ROWS := 7
const CELL := Vector2(84,72)
const MOVE := .255
const DASH := 2.2
const SPLASH := 3.8
const SEAL := 4.0
const GOLD := Color("ffdc5e")
const BLUE := Color("76e2ff")
const BERRY := Color("f4629c")
const FLOOR := Color("31305d")
const ALT := Color("3f3b6b")
var crew := []
var cols := 0
var base := Vector2.ZERO
var owners := PackedInt32Array()
var locked := PackedFloat32Array()
var painted := PackedFloat32Array()
var grid := Rect2i()
var blobs:Texture2D
var shield:Texture2D
var roller:Texture2D
var strokes := {}
var occupied := {}
var landings := {}
var marks := []

static func info() -> Dictionary:
	return {
		"id":"turf","title":"Turf Trouble","mode":"Free","min":2,"max":8,
		"duration":42,"tagline":"Fresh paint. No respect for the tape.",
		"objective":"Paint over rival tiles. Own the most when time runs out.",
		"rules":["Steer to paint or steal tiles.", "A dashes 3 tiles. X paints a plus.",
			"Make a 2 × 2 square to shield it for 4s."],
		"controls":["Paint","Dash 3","Splash"], "roles":["Skater"],
		"metric":"TILES","color":"52e3ce","assets":ART,"prop":ART[1]
	}

func begin():
	picture(ART[0],self,Vector2(640,360)).z_index = -20
	roller = load(ART[1])
	blobs = load(ART[2])
	shield = load(ART[3])
	cols = 9 if n<=2 else (11 if n<=4 else 13)
	grid = Rect2i(0,0,cols,ROWS)
	base = Vector2(640-(cols-1)*CELL.x*.5,165)
	owners.resize(ROWS*cols)
	owners.fill(-1)
	locked.resize(owners.size())
	painted.resize(owners.size())
	var mid := cols / 2
	var start := [Vector2i(1,1),Vector2i(cols-2,5),Vector2i(cols-2,1),Vector2i(1,5),
		Vector2i(mid,1),Vector2i(mid,5),Vector2i(2,3),Vector2i(cols-3,3)]
	for i in n:
		var p:Vector2i = start[i]
		var d:Vector2i = Vector2i.RIGHT if p.x < mid else Vector2i.LEFT
		if p.x==mid: d = Vector2i.DOWN if p.y<3 else Vector2i.UP
		var rig = actor(i,self,center(p)+Vector2(5,26),.515,false)
		var rng = RandomNumberGenerator.new()
		rng.seed = randi()
		crew.append({"cell":p,"dir":d,"rig":rig,"rng":rng,"wait":randf_range(.3,.65) if cpu(i) else 0.0,
			"a":0.0,"x":0.0,"from":p,"start":-1.0,"ride":.125,"target":p,
			"pending":Vector2i.ZERO,"old":Vector2i.ZERO,"act":"","buffer":-1.0,"turn":-1.0,
			"hit":-1.0,"face":-1 if d.x<0 else 1})
	status = "A   Dash 3      •      X   Splash      •      Paint a 2 × 2 square for a 4s shield"

func center(p:Vector2i) -> Vector2:
	return base + Vector2(p)*CELL

func index(p:Vector2i) -> int:
	return p.y*cols+p.x

func _steer(st:Vector2,prior:Vector2i) -> Vector2i:
	if st.length()<.34: return Vector2i.ZERO
	# Near a diagonal keep the last direction until the other axis wins.
	if absf(absf(st.x)-absf(st.y))<.13 and st.dot(Vector2(prior))>0: return prior
	if absf(st.x)>=absf(st.y): return Vector2i(signi(roundi(st.x*10)),0)
	return Vector2i(0,signi(roundi(st.y*10)))

func _pad(i:int,s):
	var d := _steer(stick(i),s.dir)
	if d!=Vector2i.ZERO and s.old!=d:
		s.pending = d
		s.turn = elapsed+.29
		s.dir = d
	s.old = d
	if tap(i) or tap(i,"x"):
		s.act = "x" if tap(i,"x") else "a"
		s.buffer = elapsed+.31
	if s.wait>0: return
	if s.buffer>=elapsed and s[s.act]<=0:
		_stroke(i,s,s.dir,s.act)
		s.buffer = -1.0
		s.turn = -1.0
	elif d!=Vector2i.ZERO or s.turn>=elapsed:
		_stroke(i,s,d if d!=Vector2i.ZERO else s.pending,"")
		s.turn = -1.0

func _worth(p:Vector2i,i:int) -> float:
	if not grid.has_point(p): return -1.0
	var k := index(p)
	if locked[k]>elapsed or owners[k]==i: return 0
	return 1.0 if owners[k]<0 else 1.8

func _bot(i:int,s):
	if s.wait>0: return
	var p:Vector2i = s.cell
	var rng:RandomNumberGenerator = s.rng
	var best := -INF
	var next:Vector2i = s.dir
	var splash := 0.0
	var dash := false
	for d in DIRS:
		var q:Vector2i = p+d
		if not grid.has_point(q): continue
		var score := _worth(q,i)
		splash += score
		var path := score + _worth(q+d,i) + _worth(q+2*d,i)
		var boost:bool = s.a<=0 and path>2.5 and rng.randf()<[.38,.66,.9][difficulty]
		if boost: score += path*.45
		if q in occupied and not boost: score -= 2.5
		if d==s.dir: score += .36
		if d==-s.dir: score -= .38
		# Look for the missing corner of an adjacent square.
		for turn in [Vector2i(-d.y,d.x),Vector2i(d.y,-d.x)]:
			if grid.has_point(q+turn) and owners[index(q+turn)]==i:
				score += .26 if owners[index(p+turn)]!=i else .94
		score += rng.randf()*[3.2,1.65,.84][difficulty]
		if score>best:
			best = score
			next = d
			dash = boost
	var action := "a" if dash else ""
	if s.x<=0 and splash>2.7 and rng.randf()<[.45,.76,.96][difficulty]:
		action = "x"
	_stroke(i,s,next,action)
	s.wait += rng.randf_range(.0,.065) + [.19,.072,.0][difficulty]

func _claim(i:int,p:Vector2i):
	if not grid.has_point(p): return
	var k := index(p)
	if locked[k]>elapsed: return
	if strokes.has(k) and strokes[k]!=i:
		strokes[k] = -1 # Wet paint from two rollers cancels. Old owner stays.
	else:
		strokes[k] = i

func _stroke(i:int,s,d:Vector2i,act:String):
	var p:Vector2i = s.cell
	s.dir = d
	if d.x!=0: s.face = d.x
	if act=="x":
		s.x = SPLASH
		_claim(i,p)
		for side in DIRS: _claim(i,p+side)
		marks.append([p,i,elapsed,true])
		if not cpu(i): sfx("splash",.8)
	else:
		if not grid.has_point(p+d):
			# An outward push at a wall shouldn't eat a dash or delay turning.
			s.wait = 0
			return
		_claim(i,p)
		for distance in range(1,4 if act=="a" else 2):
			var q := p+d*distance
			if not grid.has_point(q): break
			_claim(i,q)
			if q not in occupied: s.target = q
		if s.target!=p:
			if s.target in landings: landings[s.target] = -1
			else: landings[s.target] = i
		else:
			s.hit = elapsed+.18
		if act=="a": s.a = DASH
		if not cpu(i): sfx("dash" if act=="a" else "step",.6 if act=="a" else .38)
	s.wait = MOVE

func _protect(k:int,i:int) -> bool:
	var x := k % cols
	var y := k / cols
	var made := false
	for dx in [-1,0]:
		if x+dx<0 or x+dx>=cols-1: continue
		for dy in [-1,0]:
			if y+dy<0 or y+dy>=ROWS-1: continue
			var corner:int = k+dx+dy*cols
			if owners[corner]!=i or owners[corner+1]!=i: continue
			if owners[corner+cols]!=i or owners[corner+cols+1]!=i: continue
			for j in [corner,corner+1,corner+cols,corner+cols+1]:
				locked[j] = elapsed+SEAL
			made = true
	return made

func _resolve():
	var changes_now := []
	for k in strokes:
		var i:int = strokes[k]
		if i<0 or owners[k]==i: continue
		if owners[k]>=0: scores[owners[k]]-=1
		owners[k] = i
		painted[k] = elapsed
		scores[i]+=1
		changes_now.append(k)
	var sealed := {}
	for k in changes_now:
		var i := owners[k]
		if _protect(k,i) and not sealed.has(i):
			sealed[i] = true
			var p := Vector2i(k%cols,k/cols)
			marks.append([p,i,elapsed,false])
			if not cpu(i): sfx("combo" if scores[i]>=20 else "shield",.66)

func step(dt:float):
	occupied.clear()
	strokes.clear()
	landings.clear()
	for s in crew:
		occupied[s.cell] = true
		s.target = s.cell
		s.wait -= dt
		s.a = maxf(0,s.a-dt)
		s.x = maxf(0,s.x-dt)
	for i in n:
		if cpu(i): _bot(i,crew[i])
		else: _pad(i,crew[i])
	if not strokes.is_empty(): _resolve()
	for i in n:
		var s = crew[i]
		if s.target!=s.cell:
			if landings[s.target]==i:
				s.from = s.cell
				s.cell = s.target
				s.start = elapsed
				s.ride = .185 if s.a==DASH else .126
			else:
				s.hit = elapsed+.18
		var f := smoothstep(0,s.ride,elapsed-s.start)
		var pos := center(s.from).lerp(center(s.cell),f)
		var pose := "idle"
		if s.hit>elapsed: pose = "stumble"
		elif s.x>SPLASH-.20: pose = "jump"
		elif f<1: pose = "ride" if s.ride>.15 else "move"
		s.rig.position = pos+Vector2(5,26)
		s.rig.pose(pose,elapsed,s.face)
	while not marks.is_empty() and elapsed-marks[0][2]>.36:
		marks.pop_front()
	if left<=0:
		finish(leaders() if scores.max()>0 else [],"The floor is now a group project.")

func _tex(tex:Texture2D,at:Vector2,size:float,c:=Color.WHITE):
	draw_texture_rect(tex,Rect2(at-Vector2.ONE*(size*.5),Vector2.ONE*size),false,c)

func _draw():
	if crew.is_empty(): return
	var edge := base.x-CELL.x*.5
	var board := CELL.x*cols
	tile(edge-14,115,board+28,532,INK,BLUE,4,18,6)
	var art_size := minf(edge-16,188)
	for side in [-1,1]:
		var x := edge*.5 if side<0 else 1280-edge*.5
		_tex(roller,Vector2(x,346 if side<0 else 405),art_size)
	for y in ROWS:
		for x in cols:
			var p := Vector2i(x,y)
			_draw_cell(p,index(p))
	for m in marks:
		var f:float = .65 if reduced else (elapsed-m[2])/.36
		var pos := center(m[0])
		if m[3]:
			draw_arc(pos,18+72*f,0,TAU,28,Color(PAPER,1-f),4,true)
		else:
			_tex(shield,pos+Vector2(19,-16-18*f),37,Color(1,1,1,1-f*f))
	for i in n:
		_draw_skater(i,crew[i])
		_draw_charge(i,crew[i])

func _draw_cell(p:Vector2i,k:int):
	var pos := center(p)
	var owner := owners[k]
	var seal := locked[k]-elapsed
	var c := tint(owner) if owner>=0 else (FLOOR if (p.x+p.y)%2 else ALT)
	var r := Rect2(pos-CELL*.5+Vector2(2,2),CELL-Vector2(4,4))
	panel(r,c,7)
	if owner<0:
		draw_circle(pos,3,Color("7771a9"))
		return
	if not reduced and elapsed-painted[k]<.22:
		var f := (elapsed-painted[k])/.22
		_tex(blobs,pos,39+44*f,Color(PAPER,.5*(1-f)))
	word(pos.x+28,pos.y+18,str(owner+1),20,INK,22,true)
	if seal>0:
		_tex(shield,pos-Vector2(23,18),21)
		draw_rect(Rect2(pos+Vector2(-31,24),Vector2(44*seal/SEAL,4)),INK)

func _draw_skater(i:int,s):
	var p:Vector2 = s.rig.position-Vector2(5,26)
	var c := tint(i)
	var d := Vector2(s.dir)
	var side := d.orthogonal()
	var tip := p+d*33
	draw_circle(p,32,INK)
	draw_circle(p,29,PAPER)
	draw_circle(p,25,c)
	draw_colored_polygon(PackedVector2Array([tip+d*9,tip-d*7+side*11,tip-d*7-side*11]),INK)
	draw_colored_polygon(PackedVector2Array([tip+d*5,tip-d*4+side*6,tip-d*4-side*6]),PAPER)
	tile(p.x-17,p.y+18,45,12,c,INK,3,6)
	for v in [-9,19]: draw_circle(p+Vector2(v,29),4,INK)
	tile(p.x-44,p.y-34,37,28,INK,c,2,6)
	word(p.x-26,p.y-21,"P%d"%(i+1),21,PAPER,30,true)

func _draw_charge(i:int,s):
	var lane := minf(1240.0/n,209.0)
	var x := 640+(i-(n-1)*.5)*lane
	var c := tint(i)
	tile(x-71,657,142,52,INK,c,3,12)
	word(x-45,683,"P%d"%(i+1),25,c,40,true)
	for j in 2:
		var remain:float = s.a if j==0 else s.x
		var fraction := 1-remain/(DASH if j==0 else SPLASH)
		var px := x-3+44*j
		var color := LIME if j==0 else BLUE
		tile(px-18,665,37,36,color if remain<=0 else FLOOR,INK,1,8)
		word(px,682,"A" if j==0 else "X",22,INK if remain<=0 else PAPER,32,true)
		if remain>0: draw_rect(Rect2(px-16,697,32*fraction,4),color)
