extends RefCounted
const RIG=preload("res://actors/rig.gd")
const Controls=preload("res://core/controls.gd")
const BOT=-99
const LOST=-98
const SAVE="user://crew-v1.json"
var settings:Dictionary={"skill":1,"slots":4,"effects":8,"voices":8,"menu":7,"ambient":5,"reduced":false,"flashes":true,"large":false,"fullscreen":false,"pack":0}
var profiles:Array=[]
var pads:Array=[]
var devices:Array=[]
var ready:Array=[]
var inputs=Controls.new()
var sound
var test_path:=""
var save_ok:=true
func _init(path:String=SAVE):
	test_path=path
	for i in 8:
		devices.append(BOT)
		ready.append(false)
		profiles.append(RIG.preset(i))
		pads.append({"deadzone":Controls.DEFAULT_DEADZONE,"bumpers":false})
	restore()

# Settings belong to a seat. Runtime joypad IDs may change at any reconnect.
func set_pad(i:int,percent:int,enabled:bool):
	if i<0 or i>=pads.size():
		return
	pads[i]={"deadzone":clampi(percent,0,Controls.MAX_DEADZONE),"bumpers":enabled}
	inputs.bind_pad(devices[i],pads[i])

func restore():
	var data
	for p in [test_path,test_path+".bak"]:
		if not FileAccess.file_exists(p):
			continue
		var parser=JSON.new()
		if parser.parse(FileAccess.get_file_as_string(p))==OK and parser.data is Dictionary:
			data=parser.data
			break
	if not data is Dictionary:
		return
	if data.get("settings") is Dictionary:
		for k in settings:
			var v=data.settings.get(k)
			if typeof(settings[k])==TYPE_BOOL:
				if v is bool:
					settings[k]=v
			elif v is float or v is int:
				settings[k]=clampi(int(v),2 if k=="slots" else 0,{"skill":2,"slots":8,"pack":1}.get(k,10))
	if data.get("pads") is Array:
		for i in mini(8,data.pads.size()):
			var pad=data.pads[i]
			if pad is Dictionary:
				var percent=pad.get("deadzone")
				var enabled=pad.get("bumpers")
				set_pad(i,int(percent) if percent is float or percent is int else Controls.DEFAULT_DEADZONE,enabled if enabled is bool else false)
	if data.get("profiles") is Array:
		var options=RIG.options()
		for i in mini(8,data.profiles.size()):
			if data.profiles[i] is Dictionary:
				for k in options:
					var v=data.profiles[i].get(k)
					if v is float or v is int:
						profiles[i][k]=clampi(int(v),0,options[k].size()-1)

func save()->bool:
	save_ok=false
	var f=FileAccess.open(test_path+".tmp",FileAccess.WRITE)
	if not f:
		return false
	f.store_string(JSON.stringify({"version":1,"profiles":profiles,"settings":settings,"pads":pads}))
	f.flush()
	if f.get_error()!=OK:
		return false
	f.close()
	if FileAccess.file_exists(test_path):
		if DirAccess.rename_absolute(test_path,test_path+".bak")!=OK:
			return false
	save_ok=DirAccess.rename_absolute(test_path+".tmp",test_path)==OK
	return save_ok
func is_bot(i:int)->bool:
	return devices[i] in [BOT,LOST]
func occupied()->Array:
	return range(8).filter(func(i): return devices[i]!=BOT)
# Move only runtime assignments. Looks and calibration stay on their seats.
func exchange(a:int,b:int)->bool:
	if a<0 or b<0 or maxi(a,b)>=settings.slots or is_bot(a) or devices[b]==LOST:
		return false
	var pad=devices[a]
	var was_ready=ready[a]
	devices[a]=devices[b]
	ready[a]=ready[b]
	devices[b]=pad
	ready[b]=was_ready
	for i in [a,b]:
		if devices[i]!=BOT:
			inputs.bind_pad(devices[i],pads[i])
	return true
func join(d:int,wanted:int=-1)->int:
	if d in devices:
		return devices.find(d)
	var i=wanted if wanted>=0 and wanted<devices.size() and devices[wanted]==LOST else devices.find(LOST)
	if i<0:
		i=devices.find(BOT)
	if i>=0:
		devices[i]=d
		inputs.bind_pad(d,pads[i])
		ready[i]=true
		settings.slots=maxi(settings.slots,i+1)
	return i
func drop(d:int,lost:bool=false):
	var i=devices.find(d)
	if i>=0:
		devices[i]=LOST if lost else BOT
		ready[i]=false
	inputs.release(d)
func minimum()->int:
	return maxi(2,occupied().max()+1) if not occupied().is_empty() else 2
func all_ready()->bool:
	return not occupied().is_empty() and occupied().all(func(i): return ready[i])
