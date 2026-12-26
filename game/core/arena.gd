extends "res://core/paint.gd"
const Rig=preload("res://actors/rig.gd")
const Tag=preload("res://core/tag.gd")
const Effects=preload("res://core/fx.gd")
signal completed(winners:Array, summary:String)
var n:int
var solo:int
var difficulty:int
var reduced:bool
var flashes:bool
var elapsed:=0.0
var left:=0.0
var scores:Array=[]
var changes:Array=[]
var score_times:Array=[]
var last_scores:Array=[]
var status:=""
var done:=false
var active:=false
var fx=Effects.new()
var session
var actors:Array=[]
var meta_info:Dictionary

func setup(context,data:Dictionary,count:int,villain:int):
	session=context
	meta_info=data
	n=count
	solo=villain
	left=meta_info.duration
	difficulty=session.settings.skill
	reduced=session.settings.reduced
	flashes=session.settings.flashes
	scores.resize(n)
	scores.fill(0)
	fx.reduced=reduced
	fx.z_index=450
	add_child(fx)
	begin()
	changes.resize(n)
	changes.fill(0)
	score_times.resize(n)
	score_times.fill(-2.0)
	last_scores=scores.duplicate()

func begin():
	pass
func step(_dt:float):
	pass

func tick(dt:float):
	if done or not active:
		return
	elapsed+=dt
	var was=ceili(left)
	left=maxf(0,meta_info.duration-elapsed)
	if ceili(left)<was and was<=6 and was>1:
		sfx("tick",.7)
	step(dt)
	for i in n:
		if scores[i]!=last_scores[i]:
			changes[i]=scores[i]-last_scores[i]
			last_scores[i]=scores[i]
			score_times[i]=elapsed
			for entry in actors:
				if entry[1]==i and is_instance_valid(entry[0]):
					entry[0].reaction=signi(changes[i])
					entry[0].until=elapsed+.47
	for a in actors:
		if is_instance_valid(a[0]) and held(a[1],"y"):
			a[0].pose("emote",elapsed,1.0)
	fx.tick(dt)
	queue_redraw()
	if left<=0 and not done:
		finish(leaders(),"Time's up!")

func cpu(i:int)->bool:
	return session.is_bot(i)
func stick(i:int)->Vector2:
	return session.inputs.move(session.devices[i]) if not cpu(i) else Vector2.ZERO
func held(i:int,button:String="a")->bool:
	return not cpu(i) and session.inputs.down(session.devices[i],button)
func tap(i:int,button:String="a")->bool:
	return not cpu(i) and session.inputs.just(session.devices[i],button)
func tint(i:int)->Color:
	return hue(i)
func actor(i:int,parent:Node,at:Vector2,size:float=1.0,tagged:bool=true)->Node2D:
	var rig=Rig.new()
	parent.add_child(rig)
	rig.position=at
	rig.scale=Vector2.ONE*size
	rig.reduced=reduced
	rig.configure(session.profiles[i])
	rig.pose("idle",0.0,1.0)
	actors.append([rig,i])
	if tagged:
		var badge=tag(i,rig,Vector2(0,-127))
		badge.scale=Vector2.ONE*clampf(0.9/size,.55,2.4)
	return rig

func tag(i:int,parent:Node,at:Vector2)->Node2D:
	var badge=Tag.new()
	badge.id=i
	parent.add_child(badge)
	badge.position=at
	badge.z_index=400
	return badge
func picture(path:String,parent:Node,at:Vector2,size:float=1.0)->Sprite2D:
	var spr=Sprite2D.new()
	spr.texture=load(path)
	spr.position=at
	spr.scale=Vector2.ONE*size
	parent.add_child(spr)
	return spr
func sfx(key:String,intensity:float=1.0)->void:
	session.sound.play(key,intensity)
func burst(at:Vector2,col:Color,amount:int=8)->void:
	fx.burst(at,col,amount)
func popup(at:Vector2,words:String,col:Color=Color.WHITE)->void:
	fx.popup(at,words,col)
func label_at(at:Vector2,words:String,size:int=24,col:Color=Color.WHITE,outline:int=4)->void:
	word(at.x,at.y,words,size,col,0,false,outline)
func finish(winners:Array,summary:String)->void:
	if done:
		return
	done=true
	active=false
	completed.emit(winners,summary)
func leaders()->Array:
	var best=scores.max()
	return range(n).filter(func(i): return scores[i]==best)
