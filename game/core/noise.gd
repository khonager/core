extends Node
## Offline sample bank. All decoding and loop setup happens before the lobby.
const MENU=["ready","click","buzz","tick","win","go","crowd","intro","reveal"]
const VOICES=["squawk","whoop","groan","roar"]
const IMPORTANT=["score","lap","go","combo","reveal","tick","win","fail","crowd","alarm","signal","whistle"]
const GAIN={"step":.48,"alarm":.53,"click":.78,"tick":.88,"squawk":.62,"crowd":.96,"lap":1.15,"hit":1.08,"launch":1.07,"near":.74}
const ROOMS={"custard":"arena","raft":"water","mirror":"basement","putt":"wind","vacuum":"basement","grapple":"wind","kittens":"wind","curling":"arena","turf":"water","stamp":"clerk","shadow":"basement","seated":"basement","pinball":"basement","glitter":"wind","gravity":"wind","platform":"wind","train":"tracks","reactor":"plant","planet":"plant","magnet":"plant","taxi":"plant","fishing":"water","chefs":"water","slice":"arena","kaiju":"arena","disco":"arena","dating":"arena","button":"arena"}
const MATERIALS={
	"custard":{"launch":"fling","splash":"custard","hit":"pan"},
	"mirror":{"shield":"pane","hit":"shudder","click":"latch"},
	"raft":{"splash":"washout","squawk":"lifesaver","snap":"brace"},
	"putt":{"flipper":"putter","pickup":"sink","bounce":"mochi"},
	"vacuum":{"airlock":"suction","groan":"sock","chomp":"hoover"},
	"curling":{"launch":"wheels","dash":"brake","bumper":"caster_hit"},
	"kittens":{"whoop":"kitten","bounce":"hammock","pickup":"snuggle"},
	"grapple":{"zip":"tether","dash":"taffy","pickup":"sugar"},
	"stamp":{"hit":"emboss","buzz":"shred","zip":"inbox"},
	"turf":{"step":"roller","splash":"bucket","dash":"lacquer"},
	"office":{"dash":"staple","hit":"wallop","pickup":"forms","score":"filed"},
	"slice":{"hit":"kick","launch":"power","dash":"skid","step":"skid","chomp":"net"},
	"glitter":{"jump":"cloud","pickup":"star","hit":"puddle"},
	"shadow":{"hit":"fright","pickup":"key","score":"bolt","shield":"creak"},
	"taxi":{"dash":"rubber","hit":"crash"},
	"kaiju":{"hit":"crash","jump":"clop"},
	"reactor":{"jump":"clop","charge":"rivet"},
	"chefs":{"pickup":"bowl","launch":"puddle","splash":"chomp"},
	"gravity":{"step":"stamp","click":"forms"},
	"seated":{"chomp":"forms","pickup":"pop"},
	"dating":{"click":"ink","charge":"pop"},
	"exam":{"click":"ink","zip":"forms"},
	"button":{"launch":"power","dash":"rubber"},
	"magnet":{"chomp":"rivet","launch":"power"},
	"fishing":{"pop":"puddle"},
	"planet":{"hit":"crash"},
	"taxes":{"step":"forms","hit":"stamp"},
	"disco":{"pop":"clop","snap":"staple"}
}
var bank={}
var arcade={}
var detail={}
var room_clips={}
var ambience=AudioStreamPlayer.new()
var rng=RandomNumberGenerator.new()
var pool=[]
var settings:Dictionary
var cooldown={}
var genre=""
var target=0.0
var duck=0.0
var preview=0.0
var limiter:AudioEffectHardLimiter
func _ready():
	rng.randomize()
	for f in ResourceLoader.list_directory("res://foley/arcade/"):
		if f.ends_with(".wav"):
			arcade[f.get_basename()]=load("res://foley/arcade/"+f)
	for f in ResourceLoader.list_directory("res://foley/"):
		if not f.ends_with(".wav"):
			continue
		var key=f.get_basename()
		var wav:AudioStreamWAV=load("res://foley/"+f)
		if key.begins_with("room_"):
			wav.loop_mode=AudioStreamWAV.LOOP_FORWARD
			wav.loop_end=roundi(wav.get_length()*wav.mix_rate)
			room_clips[key.trim_prefix("room_")]=wav
		elif key in arcade:
			bank[key]=wav
		else:
			detail[key]=wav
	limiter=AudioEffectHardLimiter.new()
	limiter.ceiling_db=-1.8
	limiter.release=0.11
	AudioServer.add_bus_effect(0,limiter)
	for i in 16:
		var p=AudioStreamPlayer.new()
		add_child(p)
		pool.append(p)
	add_child(ambience)
	ambience.volume_db=-80.0
func _exit_tree():
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0,i)==limiter:
			AudioServer.remove_bus_effect(0,i)
			break

func set_round(id:String,playing:bool):
	preview=0
	if genre!=id:
		cooldown.clear()
		genre=id
	target=0.0
	if not playing or id=="" or settings.get("ambient",5)==0:
		return
	var key=ROOMS.get(id,"clerk")
	if not room_clips.has(key):
		return
	if ambience.stream!=room_clips[key] or not ambience.playing:
		ambience.stream=room_clips[key]
		ambience.volume_db=-80.0
		ambience.play(rng.randf_range(0,5))
	target=.036*settings.get("ambient",5)

func preview_room():
	set_round("office",true)
	preview=1.2
func _physics_process(dt):
	if preview>0:
		preview-=dt
		if preview<=0:
			set_round("",false)
	duck=maxf(0,duck-dt)
	if ambience.playing:
		var level=target*(.48 if duck>0 else 1)
		var value=move_toward(db_to_linear(ambience.volume_db),level,dt*(.89 if target==0 else .52))
		ambience.volume_db=linear_to_db(maxf(.0001,value))
		if value<=.00011 and target==0:
			ambience.stop()

func clip(key:String):
	if settings.get("pack",0) and key in arcade:
		return arcade[key]
	var part=MATERIALS.get(genre,{}).get(key,key)
	return detail.get(part,bank.get(part,bank.get(key)))

func play(key:String,intensity:float=1.0):
	if not bank.has(key):
		return
	var channel="menu" if key in MENU else ("voices" if key in VOICES else "effects")
	var volume=intensity*settings[channel]*.055*GAIN.get(key,1.0)
	if volume<=0:
		return
	var now=Engine.get_physics_frames()
	if now<cooldown.get(key,0):
		return
	# Exact simulation time keeps simultaneous hits under control during
	# frame drops and keeps the timing of offline movies faithful.
	var gap=9 if key in ["squawk","step","whoop"] else (5 if key in ["hit","dash","jump","alarm"] else 3)
	cooldown[key]=now+gap
	var priority=key in IMPORTANT or (genre=="slice" and key=="chomp")
	var active=0
	var free_player=null
	for player in pool:
		if player.playing:
			active+=1
		elif not free_player:
			free_player=player
	if not priority and active>=12:
		return
	if priority:
		duck=.29
	if free_player:
		free_player.stream=clip(key)
		var pitch=rng.randf_range(.90,1.09) if key not in ["tick","go","ready","intro","win"] else 1.0
		if key=="squawk" and not settings.get("pack",0):
			pitch=rng.randf_range(.73,1.29)
		free_player.pitch_scale=pitch*(1.17 if settings.get("pack",0) else 1.0)
		var gain=volume/sqrt(1+active*(.14 if priority else .28))
		free_player.volume_db=linear_to_db(gain)
		free_player.play()

func silence():
	ambience.stop()
	ambience.stream=null
	target=0
	for player in pool:
		player.stop()
		player.stream=null
