extends "res://lessons/preview.gd"
func build():
	objective="Reel in the most loot. Up +2, down +4."
	captions=["Wait for BITE! Press to hook.", "Reel, let go near red, repeat.", "Cool once. Skip it for +1 loot."]
	keycaps=["A","HOLD A","X"]

func animate_step():
	var deep=progress(0,.24)
	var rise=progress(.9,1.64)
	var reel=progress(1.92,2.21)
	var catch=progress(2.23,2.58)
	var y=248+34*deep-41*rise-42*reel-74*catch
	var tension=.14+.67*rise-.62*progress(1.71,1.94)+.47*reel-.55*progress(2.23,2.31)+.29*catch
	var waiting=t<.43
	var release=t>=1.50 and t<1.93
	var landed=catch>=1
	prop("raft",127,224,202)
	cast(0,121,207,"win" if landed else "hold",.93)
	draw_line(Vector2(147,171),Vector2(239,92),INK,7,true)
	draw_line(Vector2(239,92),Vector2(284,y),PAPER,3,true)
	prop("angler",284+13*sin(t*8)*(1-rise),y,92,sin(t*10)*.13)
	tile(354,23,232,51,INK,GOLD,3,14)
	word(470,48,"LOOT   %d"% (4 if landed else 0),28,GOLD,214,true)
	if phase==0:
		cue_at(471,129,"WAIT" if waiting else "BITE!",GOLD,131)
		arrow(Vector2(410,180),Vector2(410,260),SKY)
		cue_at(498,258,"DEEP  +4",SKY,134)
		return
	if landed:
		pop(469,132,"+4 DEEP",GOLD)
	else:
		var action="LET GO!" if release else ("COOL!" if t>2.21 and t<2.4 else "REEL!")
		cue_at(469,140,action,RED if release else SKY,150)
	tile(355,202,230,37,INK)
	tile(362,209,215*tension,23,RED if tension>.74 else MINT)
	draw_line(Vector2(547,197),Vector2(547,247),RED,6)
	cue_at(470,280,"COOL USED" if t>=2.22 else "TENSION",SKY,170)
