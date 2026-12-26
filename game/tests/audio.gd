extends SceneTree
# Run with godot --headless --path game --script res://tests/audio.gd
var sound
var meter=AudioEffectCapture.new()
var reel:String=""
var buffer=PackedVector2Array()
const SAMPLE=["ready","jump","squawk","launch","splash","whoop","bounce","combo","crowd"]
var peak=0.0
var active=0
var index=0
var names=[]
var began=0
func _initialize():
	call_deferred("start")
func start():
	sound=preload("res://core/noise.gd").new()
	sound.settings={"voices":8,"menu":8,"effects":8}
	root.add_child(sound)
	AudioServer.add_bus_effect(0,meter)
	var args=OS.get_cmdline_user_args()
	if "--reel" in args:
		reel=args[args.find("--reel")+1]
	names=sound.bank.keys()
	next()
func next():
	began=Time.get_ticks_msec()
	if index>=names.size() and sound.settings.get("pack",0)==0:
		sound.settings.pack=1
		index=0
		print("Arcade")
	if index>=names.size():
		if reel!="":
			var pcm=PackedByteArray()
			pcm.resize(buffer.size()*2)
			for i in buffer.size():
				pcm.encode_s16(i*2,roundi(clampf(buffer[i].x,-1,1)*32767))
			var out=AudioStreamWAV.new()
			out.format=AudioStreamWAV.FORMAT_16_BITS
			out.mix_rate=AudioServer.get_mix_rate()
			out.data=pcm
			if out.save_to_wav(reel)!=OK:
				quit(1)
				return
		print("AUDIO PASS ",index," patches x 2 styles")
		sound.silence()
		OS.delay_msec(100)
		quit()
		return
	peak=0.0
	active=0
	meter.clear_buffer()
	sound.play(names[index])
func _process(_dt):
	if not sound or index>=names.size():
		return false
	var count=meter.get_frames_available()
	if count>0:
		var chunk=meter.get_buffer(count)
		if reel!="" and names[index] in SAMPLE:
			buffer.append_array(chunk)
		for frame in chunk:
			peak=maxf(peak,absf(frame.x))
			if absf(frame.x)>.01:
				active+=1
	if Time.get_ticks_msec()-began>round(sound.bank[names[index]].get_length()*1400+120):
		print(names[index]," peak=",peak," active=",active)
		if peak<.02 or peak>=1 or active<10:
			quit(1)
			return false
		index+=1
		next()
	return false
