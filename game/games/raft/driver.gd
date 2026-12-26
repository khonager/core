extends RefCounted
## A human-like two-pad test strategy. Read only the target, combined
## duck position and wave clock, with separate reaction times.
func drive(g,i:int,_frame:int)->Array:
	var error:float = g.target-g.balance
	var active:bool = g.clock>.22+.13*i and g.clock<g.impact
	var brake:bool = active and absf(error)<.11
	var centre:bool = active and absf(g.target)<.12 and not brake
	var steer := clampf(error*4.8,-1,1) if active and not brake else 0.0
	return [Vector2(steer,0),brake,centre]
