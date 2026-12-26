extends RefCounted
# Scan resource paths, so discovery also works in a packaged .pck.
const FIRST=["shadow","glitter","office","reactor","button","chefs","dating","fishing","gravity","slice","taxes","taxi"]
const EXPANSION=["seated","train","kaiju","exam","magnet","pinball","disco","planet"]
const OVERTIME=["grapple","stamp","kittens","vacuum","turf","curling"]
const WEEKEND=["putt","mirror","raft"]
static func catalogue()->Array:
	var ids=FIRST+EXPANSION+OVERTIME+WEEKEND+["custard"]
	for folder in ResourceLoader.list_directory("res://games"):
		if folder.ends_with("/") and not folder.trim_suffix("/") in ids:
			ids.append(folder.trim_suffix("/"))
	var result=[]
	for id in ids:
		var path="res://games/%s/main.gd"%id
		if not ResourceLoader.exists(path):
			continue
		var mod=load(path)
		if mod and mod.can_instantiate():
			var entry=mod.info()
			entry["script"]=mod
			result.append(entry)
	return result
