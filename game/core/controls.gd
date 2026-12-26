extends RefCounted
# Signed device IDs. -1 and -2 are distinct keyboard layouts, gamepads are 0+.
const PAD = {JOY_BUTTON_A:"a",JOY_BUTTON_B:"b",JOY_BUTTON_X:"x",JOY_BUTTON_Y:"y",JOY_BUTTON_START:"start",JOY_BUTTON_BACK:"back",JOY_BUTTON_LEFT_SHOULDER:"lb",JOY_BUTTON_RIGHT_SHOULDER:"rb",JOY_BUTTON_DPAD_UP:"up",JOY_BUTTON_DPAD_DOWN:"down",JOY_BUTTON_DPAD_LEFT:"left",JOY_BUTTON_DPAD_RIGHT:"right"}
const KEYS = [
	{KEY_LEFT:"left",KEY_RIGHT:"right",KEY_UP:"up",KEY_DOWN:"down",KEY_SPACE:"a",KEY_ESCAPE:"b",KEY_X:"x",KEY_Y:"y",KEY_ENTER:"start",KEY_BACKSPACE:"back",KEY_BRACKETLEFT:"lb",KEY_BRACKETRIGHT:"rb"},
	{KEY_A:"left",KEY_D:"right",KEY_W:"up",KEY_S:"down",KEY_F:"a",KEY_G:"b",KEY_H:"x",KEY_T:"y",KEY_TAB:"start",KEY_Q:"lb",KEY_E:"rb"}
]
# Menu edges are always the physical buttons. In play either member of a
# pair can start an action, which stays held until both buttons are up.
const DEFAULT_DEADZONE:=16
const MAX_DEADZONE:=40
# Axis samples are 32-bit. Treat the rounded boundary itself as rest.
const STICK_EPSILON:=0.000001
const ALTERNATE={"a":"rb","x":"lb"}
const PRIMARY={"rb":"a","lb":"x"}
var _pads:Dictionary={}
var _actions:Dictionary={}
var state:Dictionary={}
var edges:Dictionary={}
var axes:Dictionary={}
var fresh:Array=[]
var latched:Dictionary={}
var repeats:Dictionary={}

func bind_pad(d:int,options:Dictionary):
	if d>=0:
		_pads[d]=options

func _linked(d:int)->bool:
	return _pads.has(d) and _pads[d].bumpers

func _deadzone(d:int)->float:
	return (_pads[d].deadzone if _pads.has(d) else DEFAULT_DEADZONE)*.01

# Focus loss clears pressed input, but the same devices stay assigned.
func reset():
	state.clear()
	axes.clear()
	latched.clear()
	cancel_repeats()
	clear()

func cancel_repeats():
	repeats.clear()

func direction(d:int,k:String):
	repeats[d]=[k,.39]

func repeat_menu(dt:float,enabled:bool):
	if not enabled:
		cancel_repeats()
		return
	for d in repeats:
		var item=repeats[d]
		item[1]-=dt
		if item[1]<=0:
			fresh.append([d,item[0]])
			item[1]=.145

func release(d:int):
	_pads.erase(d)
	_actions.erase(d)
	fresh=fresh.filter(func(item):return item[0]!=d)
	state.erase(d)
	edges.erase(d)
	axes.erase(d)
	latched.erase(d)
	repeats.erase(d)
func clear():
	_actions.clear()
	edges.clear()
	fresh.clear()
func button(d:int,k:String,p:bool):
	if not state.has(d):
		state[d]={}
	if p and not raw_down(d,k):
		# This must run before setting state below. A second source for an
		# already-held action mustn't retrigger jumps or other one-shot taps.
		if _linked(d):
			var action:String=PRIMARY.get(k,k)
			if action in ALTERNATE and not down(d,action):
				if not _actions.has(d):
					_actions[d]={}
				_actions[d][action]=true
		fresh.append([d,k])
		if not edges.has(d):
			edges[d]={}
		edges[d][k]=true
		if k in ["left","right","up","down"]:
			direction(d,k)
	if not p and repeats.has(d) and repeats[d][0]==k:
		repeats.erase(d)
	state[d][k]=p
func feed(e:InputEvent):
	if e is InputEventKey and not e.echo:
		for i in 2:
			var code=e.physical_keycode if e.physical_keycode else e.keycode
			if code in KEYS[i]:
				button(-1-i,KEYS[i][code],e.pressed)
				break
	elif e is InputEventJoypadButton and e.button_index in PAD:
		button(e.device,PAD[e.button_index],e.pressed)
	elif e is InputEventJoypadMotion and e.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]:
		var axis:Vector2=axes.get(e.device,Vector2.ZERO)
		axis[e.axis]=e.axis_value
		axes[e.device]=axis
		# Dominant axis only for menus. Gameplay reads both analog axes above.
		var prev=latched.get(e.device,"")
		var next=prev
		var dim=int(absf(axis.y)>absf(axis.x))
		if maxf(absf(axis.x),absf(axis.y))<.36 or axis.length()<=_deadzone(e.device)+STICK_EPSILON:
			next=""
		elif absf(axis[dim])>.59:
			var candidate=["left","right","up","down"][2*dim+int(axis[dim]>0)]
			var same_axis=(prev in ["left","right"])==(dim==0)
			if prev=="" or same_axis or absf(axis[dim])>absf(axis[1-dim])+.16:
				next=candidate
		if prev!=next:
			latched[e.device]=next
			repeats.erase(e.device)
			if next!="":
				fresh.append([e.device,next])
				direction(e.device,next)

func raw_stick(d:int)->Vector2:
	return axes.get(d,Vector2.ZERO)
func raw_down(d:int,k:String)->bool:
	return state.get(d,{}).get(k,false)
func down(d:int,k:String)->bool:
	return raw_down(d,k) or (k in ALTERNATE and _linked(d) and raw_down(d,ALTERNATE[k]))
func just(d:int,k:String)->bool:
	if k in ALTERNATE and _linked(d):
		return _actions.get(d,{}).has(k)
	return edges.get(d,{}).has(k)
func move(d:int)->Vector2:
	var raw:=Vector2(float(down(d,"right"))-float(down(d,"left")),float(down(d,"down"))-float(down(d,"up")))
	if raw!=Vector2.ZERO:
		return raw.limit_length()
	var v:=raw_stick(d)
	# Keep the same 95% outer saturation even after calibrating the center.
	var zone:=_deadzone(d)
	var radius:=v.length()
	if radius<=zone+STICK_EPSILON:
		return Vector2.ZERO
	var amplitude=minf(1.0,(radius-zone)/(.95-zone))
	return v.normalized()*amplitude
