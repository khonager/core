extends SceneTree
## Godot 4.8. Run headless on an imported checkout.
const Custard=preload("res://games/custard/main.gd")
const Store=preload("res://core/store.gd")
var checks=0
var errors=[]
var winners=[]
func check(ok:bool,name:String):
	checks+=1
	if not ok:
		errors.append(name)

func _initialize():
	call_deferred("run")

func run():
	var party=Store.new("user://custard-edge-test.json")
	party.sound=preload("res://core/noise.gd").new()
	party.sound.settings=party.settings
	root.add_child(party.sound)
	party.settings.effects=0
	party.settings.menu=0
	for i in 8:
		party.join(14+i*3)
	for n in range(4,9):
		var g=Custard.new()
		root.add_child(g)
		g.setup(party,Custard.info(),n,n-1)
		g.active=true
		g.completed.connect(func(ids,_msg):winners=ids)
		for i in g.crew:
			var b=g.stations[i]
			for target in [g.LOW,g.HIGH]:
				b.aim=target
				for curl in [false,true]:
					b.curve=curl
					check(g.point(b,0)==Vector2(b.home,g.LAUNCH) and g.point(b,1).is_equal_approx(Vector2(target,g.NET)),"Flight ends on aim")
		for tick in 1681:
			g.tick(1.0/60)
		check(g.done and winners.is_empty() and g.scores.max()==0,"No idle winner")
		check(g.stops==(n-1)*7 and g.deliveries==0,"Expired pies resolve once")
		g.free()
	var duel=Custard.new()
	root.add_child(duel)
	duel.setup(party,Custard.info(),4,3)
	var first=duel.stations[0]
	first.aim=duel.x+duel.reach()
	duel.settle(0,first)
	check(duel.stops==1 and duel.scores==[0,0,0,1],"Inclusive tray edge")
	var second=duel.stations[1]
	second.aim=duel.x-duel.reach()-.1
	duel.settle(1,second)
	check(duel.hits==1 and duel.scores==[1,1,1,1],"Outside edge scores for all bakers")
	duel.free()
	party.sound.silence()
	await process_frame
	OS.delay_msec(100)
	print("PIE EDGES ",checks," errors=",errors)
	quit(int(not errors.is_empty()))
