extends "res://core/paint.gd"
var id:int
func _draw():
	var c=hue(id)
	poly([-14,-2,0,14,14,-2],INK)
	poly([-10,-3,0,9,10,-3],c)
	tile(-23,-34,46,34,INK,c,3,8)
	word(0,-17,"P%d"%(id+1),22,c)
