extends "res://core/paint.gd"
## A three-beat illustration. Each lesson can use original SVG props and the
## current player's rig. Uses a separate clock and never advances live physics.
const Rig=preload("res://actors/rig.gd")
const GOLD=Color("ffda52")
const SKY=Color("68e5ff")
const RED=Color("ff6679")
const MINT=Color("63efbe")
const PERIOD=2.0
var phase=0
var f=0.0
var t=0.0
var seconds=0.0
var manual=false
var reduced=false
var people=[]
var front=[]
var assets={}
var back
var tint_color:Color
var entry
var captions=[]
var objective=""
var keycaps=[]
var data
var last=-1

func setup(game):
	data=game.current
	entry=game
	tint_color=Color(data.color)
	back=load(data.assets[0])
	for path in data.assets:
		assets[path.get_file().get_basename()]=load(path)
	objective=data.tagline
	captions=data.rules
	keycaps=["MOVE","A","X"]
	for i in 2:
		var rig=Rig.new()
		add_child(rig)
		rig.configure(game.party.profiles[i])
		people.append(rig)
		rig.visible=false
	for i in 5:
		var s=Sprite2D.new()
		add_child(s)
		front.append(s)
		s.visible=false
	build()
	reduced=game.party.settings.reduced
	advance(0)

func build():
	pass

func skip():
	if manual and phase==2:
		manual=false
		seconds=0
	else:
		manual=true
		seconds=posmod(phase+1,3)*PERIOD+1.23
	advance(0)

func advance(dt:float):
	if not manual:
		seconds=fposmod(seconds+dt,PERIOD*3)
	phase=clampi(int(seconds/PERIOD),0,2)
	f=.69 if reduced else fposmod(seconds,PERIOD)/PERIOD
	t=phase+f
	if reduced and phase==last:
		return
	last=phase
	queue_redraw()

func progress(start:float,end:float)->float:
	return smoothstep(start,end,t)

func cue_at(x:float,y:float,s:String,c:Color=PAPER,w:float=132):
	tile(x-w*.5,y-17,w,34,INK,c,2,11)
	word(x,y,s,21,c,w-12,true)

func arrow(a:Vector2,b:Vector2,col:Color=LIME):
	if a.distance_to(b)<8:
		return
	var v=a.direction_to(b)
	var u=v.orthogonal()
	for c in [INK,col]:
		var size=14 if c==INK else 10
		draw_line(a,b-v*size,c,10 if c==INK else 5,true)
		var head=b+v*(4 if c==INK else 0)
		draw_colored_polygon(PackedVector2Array([head,head-v*size*1.6+u*size,head-v*size*1.6-u*size]),c)

func pop(x:float,y:float,txt:String,c:Color=GOLD):
	word(x,y,txt,36,c,230,true,7)
	for i in 5:
		twinkle(Vector2(x,y)+Vector2.from_angle(i*TAU/5)*Vector2(69,31),6+3*sin(i+t*9),c)

func cast(i:int,x:float,y:float,pose:String="idle",size:float=1.0,face:float=1.0,angle:float=0):
	var rig=people[i]
	rig.visible=true
	rig.position=Vector2(x,y)
	rig.scale=Vector2.ONE*size
	rig.rotation=angle
	rig.pose(pose,t*1.7,face)

func prop(id:String,x:float,y:float,w:float,rot:float=0,mod:Color=PAPER,over:int=-1):
	var tex=assets.get(id)
	if not tex:
		return
	var ratio=w/tex.get_width()
	if over>=0:
		var sprite=front[over]
		sprite.texture=tex
		sprite.visible=true
		sprite.position=Vector2(x,y)
		sprite.scale=Vector2.ONE*ratio
		sprite.rotation=rot
		sprite.modulate=mod
		return
	draw_set_transform(Vector2(x,y),rot,Vector2.ONE*ratio)
	draw_texture(tex,-tex.get_size()*.5,mod)
	draw_set_transform(Vector2.ZERO)

func _draw():
	for actor in people:
		actor.visible=false
	for sprite in front:
		sprite.visible=false
	draw_texture_rect(back,Rect2(0,0,608,342),false,Color("ddddeb"))
	draw_rect(Rect2(0,0,608,342),Color("100d2a2f"))
	animate_step()

func animate_step():
	cast(0,130+345*progress(0,3),284,"move",1.28)
	pop(313,82,"TRY IT!",LIME)
