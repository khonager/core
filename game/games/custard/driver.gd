extends RefCounted
# Two scripted pads using visible positions only. Alternate quick and curl.
func drive(g,i:int,frame:int)->Array:
	if i==g.solo:
		var next=640.0
		var top=600.0
		for b in g.stations.values():
			if b.pie.visible and b.pie.position.y<top:
				top=b.pie.position.y
				next=b.pie.position.x
		var delta=next-g.x
		return [Vector2(clampf(delta/42,-1,1),0),absf(delta)>281 and frame%5==1,top<307 and absf(delta)<161]
	var b=g.stations[i]
	if b.fired or b.resolved:
		return [Vector2.ZERO,false,false]
	var d=(g.HIGH if g.x<640 else g.LOW)-b.aim
	var fire=g.clock>.55+i*.18
	return [Vector2(signf(d),0),fire and (g.serving+i)%2==0,fire and (g.serving+i)%2==1]
