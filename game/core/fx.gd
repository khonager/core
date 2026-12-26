extends "res://core/paint.gd"
var bits:Array=[]
var reduced:bool
var rng=RandomNumberGenerator.new()
func burst(p:Vector2,c:Color,amount:int):
	if reduced:
		return
	for j in amount:
		bits.append([p,Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(70,240),rng.randf_range(.21,.49),c,""])
func popup(p:Vector2,s:String,c:Color):
	bits.append([p,Vector2(0,-22 if reduced else -83),.84,c,s])
func tick(dt:float):
	if bits.is_empty():
		return
	for k in range(bits.size()-1,-1,-1):
		var b=bits[k]
		b[2]-=dt
		b[0]+=b[1]*dt
		if b[4]=="":
			b[1].y+=410*dt
		if b[2]<=0:
			bits.remove_at(k)
	queue_redraw()
func _draw():
	for b in bits:
		if b[4]=="":
			twinkle(b[0],20*b[2],b[3])
		else:
			word(clampf(b[0].x,72,1208),clampf(b[0].y,102,690),b[4],27,b[3],240,true,6)
