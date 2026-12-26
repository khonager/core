extends SceneTree
## godot --headless --path game --fixed-fps 60 --script res://tests/jumper.gd
## Run the production controller on actual collision bodies. All taps last
## one physics tick. No velocity, contact, coyote or input state is injected.

const Jumper = preload("res://games/jumper.gd")
const RUN := 341.0
const FLOOR_Y := 300.0
const SHELF_Y := 540.0
var world := Node2D.new()
var shelf: AnimatableBody2D
var runner: Jumper
var airborne: Jumper
var bot: Jumper
var edge: Array[Jumper] = []
var falls: Array[Jumper] = []
var tick := 0
var checks := 0
var failures := 0
var ground_turn := 0
var air_turn := 0
var bot_turn := 0
var reversed := 0
var left_floor := [0,0]
var tap_tick := [0,0]
var landed := [0,0]
var edge_launches := [0,0]
var buffer_launches := [0,0]

func _initialize():
	call_deferred("_start")

func _body(x: float, y: float) -> Jumper:
	var b := Jumper.new()
	b.position = Vector2(x,y)
	world.add_child(b)
	return b

func _start():
	root.add_child(world)
	var floor_body := StaticBody2D.new()
	floor_body.position = Vector2(400,FLOOR_Y+10)
	floor_body.set_meta("shelf",11)
	var cap := CollisionShape2D.new()
	cap.shape = RectangleShape2D.new()
	cap.shape.size = Vector2(700,20)
	floor_body.add_child(cap)
	world.add_child(floor_body)
	shelf = Jumper.platform(world,Vector2(374,SHELF_Y),260,23)
	runner = _body(210,FLOOR_Y-4)
	airborne = _body(260,FLOOR_Y-4)
	bot = _body(310,FLOOR_Y-4)
	for i in 2:
		edge.append(_body(674,FLOOR_Y-4))
		# The drops begin below the solid upper slab.
		falls.append(_body(374,SHELF_Y-120))

func check(condition: bool, why: String):
	checks += 1
	if not condition:
		failures += 1
		push_error("Jumper tick %d: %s"%[tick,why])

func _turns(dt: float):
	if tick==10:
		check(runner.floor_id()==11 and airborne.floor_id()==11 and bot.floor_id()==11,"contact with static floor")
	var target := 0.0
	if tick>=10:
		target = RUN if tick<20 or tick>=34 else -RUN
	if tick>=44:
		target = 0.0
	runner.drive(dt,target,false,true)
	bot.drive(dt,target,false)
	var jump := airborne.drive(dt,target,tick==17 or tick==22,true)
	if tick==10:
		check(runner.velocity.x>bot.velocity.x and bot.velocity.x>0,"direct input accelerates on its first step")
	if tick==17:
		check(jump and airborne.velocity.y<0 and not airborne.is_on_floor(),"normal floor jump")
	if tick==19:
		check(is_equal_approx(runner.velocity.x,RUN) and is_equal_approx(bot.velocity.x,RUN) and is_equal_approx(airborne.velocity.x,RUN),"all probes attain the same approach speed")
	if tick==20:
		check(runner.facing==-1 and airborne.facing==-1,"facing changes on first reversal tick")
		check(runner.velocity.x<airborne.velocity.x and airborne.velocity.x<bot.velocity.x,"braking differs on the floor, in air and on the default controller")
	if tick==22:
		check(not jump,"second press cannot launch in midair")
	if tick>=20 and tick<34:
		if runner.velocity.x<0 and not ground_turn:
			ground_turn = tick-19
		if airborne.velocity.x<0 and not air_turn:
			air_turn = tick-19
		if bot.velocity.x<0 and not bot_turn:
			bot_turn = tick-19
	if tick==34:
		check(runner.velocity.x<0 and runner.facing==1,"left-to-right turn starts immediately")
	if tick>=34 and runner.velocity.x>0 and not reversed:
		reversed = tick-33
	if tick==47:
		check(is_zero_approx(runner.velocity.x) and is_zero_approx(airborne.velocity.x),"release stops direct motion within four ticks")
		check(runner.floor_id()==11 and not airborne.is_on_floor(),"ground and air probes still use distinct contact states")

func _edges(dt: float):
	for i in 2:
		var b := edge[i]
		var on_floor := b.is_on_floor()
		var delay := 5 if i==0 else 8
		var press: bool = left_floor[i]>0 and tick-left_floor[i]==delay
		var launch := b.drive(dt,RUN if tick>=10 else 0.0,press,true)
		if on_floor and not b.is_on_floor() and left_floor[i]==0:
			left_floor[i] = tick
			check(b.position.x>750 and not launch,"walked beyond the actual right edge")
		if launch:
			edge_launches[i] += 1
		if press:
			check(not on_floor and launch==(i==0),"coyote jump at %d ticks off the ledge"%delay)
			check(b.velocity.y<0 if i==0 else b.velocity.y>0,"coyote outcome changes real flight")

func _buffers(dt: float):
	shelf.position.x = 374+32*sin(tick*0.058)
	for i in 2:
		var b := falls[i]
		var height := 42 if i==0 else 86
		var press: bool = not tap_tick[i] and SHELF_Y-b.position.y<=height
		if press:
			tap_tick[i] = tick
			check(not b.is_on_floor() and b.velocity.y>0,"buffer press while falling")
		var launch := b.drive(dt,0,press,true)
		if b.is_on_floor() and not landed[i]:
			landed[i] = tick
			check(b.floor_id()==23 and absf(b.position.y-SHELF_Y)<1,"landed on the moving one-way shelf")
		if launch:
			buffer_launches[i] += 1
			check(tick==landed[i]+1 and b.velocity.y<0,"buffer fires on first drive after contact")
		if landed[i]>0 and tick==landed[i]+1:
			check(launch==(i==0),"only a recent tap survives landing")

func _physics_process(dt: float) -> bool:
	if not is_instance_valid(runner):
		return false
	tick += 1
	_turns(dt)
	_edges(dt)
	_buffers(dt)
	if tick==52:
		check(ground_turn in [1,2,3] and reversed==ground_turn,"both ground reversals within three ticks")
		check(air_turn in [1,2,3,4],"in-air reversal within four ticks")
		check(bot_turn==7,"default acceleration preserved")
		check(left_floor.min()>0 and edge_launches==[1,0],"one coyote launch and one rejected late tap")
		check(tap_tick.min()>0 and landed.min()>0 and buffer_launches==[1,0],"one buffered launch and one expired tap")
		check(falls[1].floor_id()==23 and falls[1].position.x<370,"expired probe remains on and is carried by the moving shelf")
		print("JUMPER ", "FAIL" if failures else "PASS", " checks=",checks," turns_ground_air_default=", [ground_turn,air_turn,bot_turn], " coyote_launches=",edge_launches," buffer_lead_ticks=",[landed[0]-tap_tick[0],landed[1]-tap_tick[1]]," buffer_launches=",buffer_launches)
		quit(1 if failures else 0)
	return false
