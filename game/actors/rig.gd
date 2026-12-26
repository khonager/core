extends Node2D
## All art is registered to hand-drawn SVG pivots at 5 art units per world pixel.
## Only the inner puppet is flipped. Position, scale and rotation belong to callers.

const CHOICES := {
	"hair": ["Bedhead", "Firecracker", "Pageboy", "Night tide", "Side sweep", "Cloud puff", "Twin knots", "High voltage", "Bald"],
	"hair_tint": ["Ink", "Copper", "Lilac", "Midnight", "Buttercup", "Magenta", "Chestnut", "Mint", "Snow", "Ocean", "Slate"],
	"eyes": ["Side quest", "Coffee break", "Fine print", "Night vision", "Pinpoint", "Ringside", "Daydream", "Spark plug", "Horizon", "Jazz hands", "Soft focus", "Crossfire", "Moondrop", "Snap shot", "Twinkle", "Blackjack"],
	"mouth": ["Ha!", "Smirk", "Flatline", "Tiny smile", "Cheese", "Uh-oh", "Fangs", "Bubble"],
	"skin": ["Apricot", "Caramel", "Peach", "Sand", "Honey", "Umber", "Mocha", "Cocoa", "Rose", "Mint", "Lavender"],
	"outfit": ["Hoodie", "Field jacket", "Long coat", "Flight suit", "College", "Overalls"],
	"color": ["Grape", "Pine", "Sunshine", "Coral", "Bluebird", "Mint", "Taffy", "Mango", "Ice", "Cherry", "Charcoal", "Cream"],
	"ears": ["None", "Wolf", "Horns", "Bunny", "Bear", "Antennae"],
	"hat": ["None", "Witch", "Beanie", "Crown", "Baseball", "Halo", "Paper boat"],
	"glasses": ["None", "Frames", "Round", "Shades", "Heart", "Monocle"],
	"jewelry": ["None", "Silver ring", "Gold hoops", "Stars", "Bandage", "Freckles", "Lightning"],
	"emote": ["Wiggle", "Air guitar", "Shrug", "Wave", "Cackle", "Robot"],
}
const HAIR := ["282331", "EF672D", "BF85F2", "09424A", "FFE27A", "E6559C", "763D29", "4DD6AE", "F1EFFD", "3D74CD", "545269"]
const SKIN := ["F4AF78", "E69361", "FFDBBD", "F9C99F", "C37C48", "A65D3C", "7D4534", "57312D", "F699A8", "96D7C8", "C8AEF6"]
const FABRIC := ["8042A3", "23543F", "FFD31E", "FF5967", "509AEF", "48DBB9", "EE6FC7", "FF8C37", "A7E6FA", "CC2E55", "4E4A5E", "FFF8E3"]
const LOOKS := [
	[0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0],
	[1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 1, 1],
	[2, 2, 2, 2, 2, 0, 2, 0, 0, 1, 0, 2],
	[3, 3, 3, 3, 3, 2, 3, 0, 1, 0, 2, 3],
	[4, 4, 5, 6, 6, 3, 4, 2, 0, 0, 4, 4],
	[5, 6, 14, 4, 5, 4, 5, 0, 3, 2, 3, 5],
	[6, 5, 9, 7, 7, 5, 6, 0, 0, 0, 0, 0],
	[7, 7, 12, 5, 4, 0, 7, 0, 0, 0, 5, 1],
]
const ART_SCALE := 0.20
const FACE_ORIGIN := Vector2(-210, -344)
const BODY_ORIGIN := Vector2(-155, -205)
const ARM_ORIGIN := Vector2(-75, -55)
const LEG_ORIGIN := Vector2(-80, -45)

static func preset(index: int) -> Dictionary:
	var result := {}
	var keys := CHOICES.keys()
	var values: Array = LOOKS[posmod(index, LOOKS.size())]
	for i in keys.size():
		result[keys[i]] = values[i]
	return result

static func options() -> Dictionary:
	return CHOICES.duplicate(true)

static var _textures := {}
var _portrait := false
var _root: Node2D
var _pockets: Sprite2D
var _shoe: Sprite2D
var _torso: Node2D
var _head: Node2D
var _thighs: Array[Node2D] = []
var _shins: Array[Node2D] = []
var _arms: Array[Node2D] = []
var _elbows: Array[Node2D] = []
var _eyes: Sprite2D
var _blink: Sprite2D
var _mouth: Sprite2D
var _surprise: Sprite2D
var _laugh: Sprite2D
var _grimace: Sprite2D
var _ears: Sprite2D
var _hat: Sprite2D
var _emote: int
var _phase: float
var _dizzy: Sprite2D
var _blush: Sprite2D
var reaction:=0
var until:=-1.0
var reduced:=false
var _prev_state:=""
var _last_feet:=Vector2.ZERO
var _last_dir:=1.0
var _last_time:=-10.0
var _walk:=0.0
var _contact:=-10.0
var _squash:=0.0
var _changed:=-10.0

func _bone(parent: Node2D, label: String, pivot := Vector2.ZERO) -> Node2D:
	var joint := Node2D.new()
	joint.name = label
	joint.position = pivot
	parent.add_child(joint)
	return joint

# Pack only the visible bounds of the editable layers into shared texture
# pages at startup. Joints retain their original registration and independent
# tint/motion, while the renderer can batch them with fewer texture switches.
static var _ready_atlas:=false
static func _atlas():
	_ready_atlas=true
	if DisplayServer.get_name()=="headless":
		return
	var layers=[]
	for folder in ["body","eyes","face","gear","hair"]:
		var path="res://actors/"+folder+"/"
		for file in ResourceLoader.list_directory(path):
			if not file.ends_with(".svg"):
				continue
			var img:Image=load(path+file).get_image()
			var box=img.get_used_rect()
			if box.has_area():
				layers.append([folder+"/"+file.get_basename(),img,box])
	layers.sort_custom(func(a,b):return a[2].size.y>b[2].size.y)
	var page=Image.create_empty(2048,2048,false,Image.FORMAT_RGBA8)
	var next=Vector2i.ZERO
	var height=0
	var pending=[]
	for layer in layers:
		var box:Rect2i=layer[2]
		var width=box.size.x+32
		if next.x+width>2048:
			next.x=0
			next.y+=height
			height=0
		if next.y+box.size.y+32>2048:
			_flush_page(page,pending)
			page=Image.create_empty(2048,2048,false,Image.FORMAT_RGBA8)
			pending=[]
			next=Vector2i.ZERO
			height=0
		var img:Image=layer[1]
		if img.has_mipmaps():
			img.clear_mipmaps()
		if img.get_format()!=Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var corner=next+Vector2i(16,16)
		page.blit_rect(img,box,corner)
		pending.append([layer[0],Rect2i(corner,box.size).grow(5),box.position-Vector2i(5,5)])
		next.x+=width
		height=maxi(height,box.size.y+32)
	_flush_page(page,pending)

static func _flush_page(page:Image,pending:Array):
	if pending.is_empty():
		return
	page.fix_alpha_edges()
	page.generate_mipmaps()
	var texture=ImageTexture.create_from_image(page)
	for p in pending:
		_textures[p[0]]=[texture,p[1],Vector2(p[2])]

func _art(parent: Node2D, label: String, origin := FACE_ORIGIN, tint := Color.WHITE) -> Sprite2D:
	var part := Sprite2D.new()
	part.name = label.get_file()
	part.centered = false
	part.offset = origin
	if not _ready_atlas:
		_atlas()
	if not _textures.has(label):
		_textures[label]=[load("res://actors/"+label+".svg")]
	var packed: Array = _textures[label]
	part.texture=packed[0]
	if packed.size()==3:
		part.region_enabled=true
		part.region_rect=packed[1]
		part.offset+=packed[2]
	part.modulate = tint
	parent.add_child(part)
	return part

func configure(profile: Dictionary) -> void:
	_prev_state=""
	_last_time=-10.0
	_contact=-10.0
	_walk=0.0
	if is_instance_valid(_root):
		_root.free()
	_portrait = false
	_pockets = null
	_thighs.clear()
	_shins.clear()
	_arms.clear()
	_elbows.clear()
	_ears = null
	_hat = null
	var p := {}
	for key in CHOICES:
		p[key] = clampi(int(profile.get(key, 0)), 0, CHOICES[key].size() - 1)
	var fabric := Color(FABRIC[p.color])
	var skin := Color(SKIN[p.skin])
	var hair := Color(HAIR[p.hair_tint])
	_emote = p.emote
	_phase = float((p.hair * 7 + p.color * 11 + p.eyes) % 17) / 17.0
	_root = _bone(self, "Puppet")
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_torso = _bone(_root, "Hips")
	# Index 0 is the receding side. Index 1 is closest to the viewer.
	for side in 2:
		var s := 1 - 2 * side
		var thigh := _bone(_torso, "Thigh%d" % side, Vector2(42 * s, -15))
		var shin := _bone(thigh, "Knee", Vector2(0, 67))
		var boots := "flight" if p.outfit == 3 else ("coat" if p.outfit == 2 else "street")
		_shoe = _art(shin, "body/" + boots + "_boot", LEG_ORIGIN)
		_art(thigh, "body/" + boots + "_leg", LEG_ORIGIN, fabric if p.outfit == 2 else Color.WHITE)
		_thighs.append(thigh)
		_shins.append(shin)
		if side == 0:
			thigh.modulate = Color("DCD7E3")
		var arm := _bone(_torso, "Shoulder%d" % side, Vector2(64 * s, -117))
		_arm(s, arm, fabric, skin, p.outfit)
		if side == 0:
			arm.modulate = Color("E9E4EC")
			_art(_torso, "body/neck", BODY_ORIGIN, skin)
			_art(_torso, "body/coat%d" % p.outfit, BODY_ORIGIN, fabric)
			if p.outfit == 0:
				_pockets = _art(_torso, "body/pocket", BODY_ORIGIN, fabric)
			_art(_torso, "body/trim%d" % p.outfit, BODY_ORIGIN)
		else:
			# Place this thigh over the far leg but under the shirt.
			_torso.move_child(thigh, 1)
	_head = _bone(_torso, "Head")
	if p.hair != 8:
		_art(_head, "hair/back%d" % p.hair, FACE_ORIGIN, hair)
	_art(_head, "face/skin", FACE_ORIGIN, skin)
	_eyes = _art(_head, "eyes/eye%02d" % p.eyes)
	_blink = _art(_head, "face/blink")
	_dizzy = _art(_head, "face/dizzy")
	_blush = _art(_head, "face/blush")
	_mouth = _art(_head, "face/mouth%d" % p.mouth)
	_surprise = _art(_head, "face/shock")
	_laugh = _art(_head, "face/laugh")
	_grimace = _art(_head, "face/grit")
	if p.glasses:
		_art(_head, "gear/specs%d" % p.glasses)
	if p.ears:
		_ears = _art(_head, "gear/ears%d" % p.ears)
		_ears.offset += Vector2(0, 235)
		_ears.position = Vector2(0, -235)
	if p.hair != 8:
		_art(_head, "hair/front%d" % p.hair, FACE_ORIGIN, hair)
	if p.jewelry:
		_art(_head, "gear/jewel%d" % p.jewelry)
	if p.hat:
		_hat = _art(_head, "gear/hat%d" % p.hat)
		_hat.offset += Vector2(0, 214)
		_hat.position = Vector2(0, -214)
	pose("idle", 0)

func _arm(side: int, joint: Node2D, tint: Color, skin: Color, style: int) -> void:
	# Mirroring at the hand keeps the hands on the inside of both sleeves.
	var elbow := _bone(joint, "Elbow", Vector2(0, 60))
	_art(joint, "body/sleeve", ARM_ORIGIN, tint)
	_art(elbow, "body/forearm", ARM_ORIGIN, tint)
	_art(elbow, "body/joint", ARM_ORIGIN, tint)
	if style == 3 or style == 4:
		_art(joint, "body/bands", ARM_ORIGIN)
	if style == 2 or style == 1:
		_art(elbow, "body/cuff", ARM_ORIGIN)
	var hand := _art(elbow, "body/hand", ARM_ORIGIN, skin if style != 3 else Color.WHITE)
	hand.scale.x = float(side)
	_arms.append(joint)
	_elbows.append(elbow)

func pose(state: String, clock: float, facing: float = 1.0) -> void:
	if not is_instance_valid(_root):
		return
	if _portrait != (state == "portrait"):
		_portrait = (state == "portrait")
		for layer in _torso.get_children():
			layer.visible = layer == _head or not _portrait
	var relaxed := state == "idle"
	if _pockets:
		_pockets.visible = relaxed
		for shoulder in _arms:
			shoulder.visible = not (relaxed or _portrait)
	_shoe.scale.x = -1.0 if relaxed or state == "win" or state == "emote" else 1.0
	var direction := -1.0 if facing < 0.0 else 1.0
	# Easing affects the puppet only. Never delay hitboxes or input.
	var span:=clock-_last_time
	var feet:=global_position
	var moved:=feet.distance_to(_last_feet)
	var cut:=_prev_state=="" or moved>58 or span<0 or span>.11
	var turn:=_last_dir!=direction
	if cut:
		_contact=-10.0
		_changed=-10.0
	elif _prev_state!=state or turn:
		_changed=clock
		_squash=.105 if _prev_state=="jump" else (-.066 if state=="jump" else (.043 if turn else 0.0))
		_contact=clock
	var pressure:=0.0 if reduced else _squash*pow(maxf(0,1-(clock-_contact)*6.4),2.0)
	_root.scale=Vector2(ART_SCALE*direction*(1+.58*pressure),ART_SCALE*(1-pressure))
	if state in ["move","carry"] and not cut:
		_walk+=minf(.42,moved*.049/maxf(.58,absf(scale.y)))
	_last_feet=feet
	_last_time=clock
	_last_dir=direction
	_prev_state=state
	var breath := sin(clock * 3.2 + _phase * TAU)
	var beat := sin(clock * 10.2 + _phase * TAU)
	var stride := sin(clock * 14.2)
	var hop := 3.0
	var lean := 0.0
	var tilt := 0.028 * breath
	var arm := Vector2(-0.49 - 0.04 * breath, 0.49 + 0.04 * breath)
	var elbow := Vector2(1.16, -1.16)
	var thigh := Vector2(-0.12, 0.12)
	var knee := -thigh
	var head_bob := breath * 3.0
	var hand_reach := false
	var win := false
	var gasp := false
	var grit := false
	match state:
		"move", "carry":
			stride=sin(_walk)
			lean = -0.10
			hop = absf(stride) * 13.0
			tilt = 0.045 + 0.08 * stride
			head_bob = 4.0 * cos(_walk * 2)
			var cycle := cos(_walk)
			thigh = Vector2(-0.32 - stride, -0.32 + stride)
			knee = Vector2(0.15 + maxf(-cycle, 0) * 1.34, 0.15 + maxf(cycle, 0) * 1.34)
			arm = Vector2(0.32 + 1.26 * stride, 0.32 - 1.26 * stride)
			elbow = Vector2(-0.86 + stride * 0.18, -0.86 - stride * 0.18)
			if state == "carry":
				hand_reach = true
		"ride", "hold":
			hand_reach = true
			if state == "ride":
				thigh = Vector2(-1.39, -1.30)
				knee = Vector2(1.65, 1.52)
				head_bob = beat * 3.5
				lean = -0.085
		"jump":
			lean = 0.09
			tilt = -0.19
			thigh = Vector2(-1.41, 0.7)
			knee = Vector2(0.48, 0.92)
			arm = Vector2(-2.51 + 0.1 * beat, 1.08)
			elbow = Vector2(-0.19, 0.32)
			gasp = true
		"stumble":
			hop = -15.0 + 26 * absf(beat)
			lean = 0.53 + 0.42 * beat
			tilt = -0.24 * beat
			thigh = Vector2(-1.26 + 0.6 * stride, 0.54 - 0.5 * stride)
			knee = Vector2(0.77 - 0.36 * beat, 0.48 + 0.47 * beat)
			arm = Vector2(-2.1 + 0.56 * stride, 1.49 + 0.57 * beat)
			elbow = Vector2(-0.85 * beat, 1.05 * stride)
			grit = true
		"win":
			hop = absf(beat) * 33.0
			lean = -0.09 * breath
			tilt = 0.16 * sin(clock * 6.4)
			arm = Vector2(-1.88 - beat * 0.17, 1.88 + beat * 0.17)
			elbow = Vector2(-0.23, 0.23)
			thigh = Vector2(-0.39, 0.31)
			knee = Vector2(0.0, absf(beat) * 0.84)
			win = true
		"lose":
			hop = -18.0
			head_bob += 20.0
			lean = -0.14
			tilt = 0.32
			arm = Vector2(-0.24, 0.22)
			elbow = Vector2(-0.14, -0.22)
			thigh = Vector2(-0.51, -0.25)
			knee = Vector2(0.75, 0.97)
			grit = true
		"emote":
			match _emote:
				0:
					lean = 0.22 * beat
					tilt = -0.36 * beat
					arm = Vector2(-1.59, 1.59)
					elbow = Vector2(0.93 * beat, 0.93 * beat)
				1:
					lean = 0.12 + beat * 0.11
					tilt = stride * 0.21
					arm = Vector2(-0.89, -0.32)
					elbow = Vector2(-1.14, -0.73 + stride * 0.84)
					thigh = Vector2(-0.49, 0.42)
					win = true
				2:
					arm = Vector2(-1.47, 1.47)
					elbow = Vector2(-1.22 + 0.13 * breath, 1.22 - 0.13 * breath)
					tilt = -0.16
					head_bob = 12.0 + breath * 8.0
				3:
					arm.y = 1.72
					elbow.y = 1.23 + beat * 0.64
					tilt = 0.14
					win = true
				4:
					lean = 0.14
					tilt = 0.11 + 0.17 * stride
					head_bob = 12.0 * stride
					win = true
				5:
					var robot := roundf(beat)
					arm = Vector2(-1.54, 1.54)
					elbow = Vector2(1.54 * robot, 1.54 * robot)
					tilt = 0.15 * robot
					hop = 8.0 * robot
	if hand_reach:
		arm = Vector2(-1.08, -0.95)
		elbow = Vector2(-0.77, -0.83)
	if _portrait:
		lean = 0.0
	var mix:=1.0 if _portrait or span<=0 else clampf(.27+10.0*(clock-_changed),.27,1.0)
	_torso.position.y=lerpf(_torso.position.y,0 if _portrait else -130.0-hop,mix)
	_torso.rotation=lerp_angle(_torso.rotation,lean,mix)
	_head.position.y=lerpf(_head.position.y,0 if _portrait else -175.0+head_bob,mix)
	_head.rotation=lerp_angle(_head.rotation,tilt,mix)
	for i in 2:
		_arms[i].rotation=lerp_angle(_arms[i].rotation,arm[i],mix)
		_elbows[i].rotation=lerp_angle(_elbows[i].rotation,elbow[i],mix)
		_thighs[i].rotation=lerp_angle(_thighs[i].rotation,thigh[i],mix)
		_shins[i].rotation=lerp_angle(_shins[i].rotation,knee[i],mix)
	if turn or cut:
		_root.reset_physics_interpolation()
	if _ears:
		_ears.rotation = tilt * -0.28 + 0.022 * breath
	if _hat:
		_hat.rotation = tilt * -0.19
		_hat.position.y = -214.0 - minf(hop * 0.34, 15.0)
	var closed := fposmod(clock + _phase * 2.58 + 0.3, 3.12 + _phase) < 0.095 and not grit
	var stunned := state=="stumble" or reaction<0 and clock<until
	if clock<until and reaction>0 and not grit:
		win=true
		gasp=false
	_blush.visible=win or state=="lose"
	_dizzy.visible=stunned
	_blink.visible=closed and not stunned
	_eyes.visible=not closed and not stunned
	if stunned:
		grit=true
		win=false
		gasp=false
	_mouth.visible = not (grit or win or gasp)
	_grimace.visible = grit
	_surprise.visible = gasp
	_laugh.visible = win
