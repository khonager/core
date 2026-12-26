extends SceneTree
# Check the actual installed content, including dynamically resolved art.
const Registry=preload("res://core/registry.gd")
const Rig=preload("res://actors/rig.gd")
const Store=preload("res://core/store.gd")
var failures=[]
func expect(value:bool,detail:String):
	if not value:
		failures.append(detail)
func _initialize():
	call_deferred("inspect_content")
func inspect_content():
	var entries=Registry.catalogue()
	var counts={}
	for data in entries:
		expect(data.id not in counts,"Duplicate ID "+data.id)
		expect(data.script.resource_path=="res://games/%s/main.gd"%data.id,"ID differs from directory")
		expect(data.min>=2 and data.min<=data.max and data.max==8,data.id+" seats")
		expect(data.mode in ["Solo","Co-op","Free","Teams"],data.id+" mode")
		expect(data.controls.size()==3 and data.roles.size()>0 and data.rules.size()==3,data.id+" guide")
		expect(data.duration>=15 and data.duration<=90,data.id+" duration")
		expect(not data.assets.is_empty(),data.id+" background")
		for path in data.assets:
			expect(load(path) is Texture2D,"Missing art "+path)
		counts[data.id]=data.min
	var rig=Rig.new()
	root.add_child(rig)
	var options=Rig.options()
	var variants=0
	expect(options.eyes.size()==16,"Expected 16 eye designs")
	var profile=Rig.preset(0)
	for key in options:
		for i in options[key].size():
			profile[key]=i
			rig.configure(profile)
			for state in ["portrait","idle","move","jump","stumble","win","lose","emote","ride","hold","carry"]:
				rig.pose(state,2.4,-1)
				rig.pose(state,1.3,1)
			variants+=1
	var prefs=Store.new("user://schema-test.json")
	for i in 8:
		prefs.profiles[i]=Rig.preset(i)
	prefs.settings.skill=2
	expect(prefs.save(),"Initial save")
	prefs.settings.skill=0
	expect(prefs.save(),"Replace save")
	var reload=Store.new("user://schema-test.json")
	expect(reload.profiles==prefs.profiles and reload.settings.skill==0,"Reload profiles")
	var malformed=FileAccess.open("user://schema-test.json",FileAccess.WRITE)
	malformed.store_string("{")
	malformed.close()
	var previous=Store.new("user://schema-test.json")
	expect(previous.settings.skill==2,"Read backup after malformed primary")
	expect(previous.save(),"Restore a valid save")
	if not failures.is_empty():
		printerr("CHECK FAILED ",failures)
		quit(1)
		return
	print("CONTENT ",JSON.stringify(counts))
	print("VALIDATED choices=",variants," poses=",variants*22," profiles=8")
	quit()
