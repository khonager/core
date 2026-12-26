extends RefCounted
# Shared mapping for the tournament, motion recorder and headless seat harness.
static func for_game(id:String):
	if id in ["raft","putt","mirror","custard"]:
		return load("res://games/%s/driver.gd"%id).new()
	var which="arcade"
	match id:
		"glitter","reactor","gravity","chefs","planet","train": which="platforms"
		"office","button","shadow","taxi","kaiju","seated": which="chase"
		"magnet","pinball": which="physics"
		"vacuum","curling": which="rink"
		"kittens","grapple": which="swing"
		"stamp","turf": which="ink"
	return load("res://tests/drivers/%s.gd"%which).new()
