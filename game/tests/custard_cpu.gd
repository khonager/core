extends SceneTree
# Batched fixed steps, without rendering or changing CPU inputs.
const Custard=preload("res://games/custard/main.gd")
const Store=preload("res://core/store.gd")
var winners=[]
var failures=0
func _initialize():
	call_deferred("run")

func run():
	var party=Store.new("user://pie-bots.json")
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	party.settings.effects=0
	party.settings.menu=0
	root.add_child(party.sound)
	var rounds=0
	var won=[0,0,0]
	for count in range(4,9):
		for skill in 3:
			party.settings.skill=skill
			for key in [77,19,144]:
				var a=play(party,count,key)
				var b=play(party,count,key)
				if a!=b:
					failures+=1
				rounds+=2
				won[skill]+=int(winners.size()>1)
				print("SCORE ",count," ",skill," ",key," ",a[-1])
			await process_frame
	party.sound.silence()
	await process_frame
	OS.delay_msec(100)
	print("CPU rounds=",rounds," bakers per 15 distinct fixtures=",won," failures=",failures)
	quit(int(failures>0))

func play(party,count,key):
	seed(key)
	var g=Custard.new()
	root.add_child(g)
	g.setup(party,Custard.info(),count,count-1)
	winners=[]
	g.completed.connect(func(ids,_msg):winners=ids)
	g.active=true
	var trace=[]
	for frame in 1680:
		g.tick(1.0/60)
		if frame%60==59:
			trace.append([g.hits,g.stops])
	var expected=g.crew if g.hits>=g.target else [g.solo]
	if not g.done or g.hits+g.stops!=(count-1)*7 or g.deliveries!=(count-1)*7 or winners!=expected:
		failures+=1
	g.free()
	return trace
