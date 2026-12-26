extends SceneTree
## Real master bus capture. Normal wall clock is required to flush device buffers.
var sound
var meter=AudioEffectCapture.new()
var checks=0
var fails=0
var peak=0.0

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		printerr("MIX FAILED ",why)
		fails+=1

func _initialize():
	call_deferred("start")

func level(frames:PackedVector2Array)->float:
	var top=0.0
	for frame in frames:
		top=maxf(top,maxf(absf(frame.x),absf(frame.y)))
	peak=maxf(peak,top)
	return top

func capture(seconds:float):
	meter.clear_buffer()
	await create_timer(seconds).timeout
	var buffer=meter.get_buffer(meter.get_frames_available())
	check(buffer.size()>0,"Bus capture active")
	return level(buffer)

func start():
	sound=preload("res://core/noise.gd").new()
	sound.settings={"menu":10,"effects":10,"ambient":10,"voices":10,"pack":0}
	root.add_child(sound)
	meter.buffer_length=2
	AudioServer.add_bus_effect(0,meter)
	check(sound.bank.size()==51 and sound.arcade.size()==51,"Shared events")
	check(sound.room_clips.size()==7,"All seven rooms")
	check(sound.detail.size()==50,"Distinct material clips")
	var reg=preload("res://core/registry.gd")
	for game_id in reg.OVERTIME+reg.WEEKEND+["custard"]:
		check(sound.MATERIALS.get(game_id,{}).size()>=3,"Dedicated Foley "+game_id)
		check(sound.ROOMS.get(game_id,"") in sound.room_clips,"Soundscape "+game_id)
	for genre in sound.MATERIALS:
		sound.set_round(genre,false)
		for cue in sound.MATERIALS[genre]:
			var alternate=sound.MATERIALS[genre][cue]
			check(sound.bank.has(cue),"Missing event "+cue)
			check(sound.clip(cue)!=null and sound.clip(cue)!=sound.bank[cue],"Missing alternate "+alternate)
	for key in sound.room_clips:
		var stream=sound.room_clips[key]
		check(stream.get_length()>7.9 and stream.loop_mode==AudioStreamWAV.LOOP_FORWARD,"Loop "+key)
	sound.set_round("shadow",true)
	var room_peak=await capture(.52)
	check(room_peak>.01,"Audible room")
	sound.set_round("",false)
	await create_timer(.69).timeout
	check(not sound.ambience.playing,"Room stopped after fade")
	sound.settings.ambient=0
	sound.set_round("glitter",true)
	check(not sound.ambience.playing,"Room remains muted")
	sound.settings.menu=0
	sound.settings.effects=0
	sound.settings.voices=0
	for id in sound.bank:
		sound.play(id)
	check(await capture(.18)<.0001,"Muted output")
	sound.settings.merge({"effects":10,"voices":10,"menu":10},true)
	for key in sound.bank:
		sound.play(key,2.3)
	var loud_peak=await capture(.76)
	check(loud_peak>.32 and loud_peak<.90,"Limiter caught crowded effects")
	sound.silence()
	AudioServer.remove_bus_effect(0,AudioServer.get_bus_effect_count(0)-1)
	sound.queue_free()
	await create_timer(.24).timeout
	print("MIX ",("PASS" if fails==0 else "FAIL")," checks=",checks," room=",room_peak," stress=",loud_peak," max=",peak)
	quit(1 if fails else 0)
