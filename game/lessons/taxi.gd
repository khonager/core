extends "res://lessons/preview.gd"
# One clockwise circuit contains two separate passenger fares.
func build():
	objective="First to 6 fares, or most when time runs out."
	captions=["Drive clockwise. Load at IN.", "Boost on straights. OUT scores +1.", "Brake on turns. Two fares per lap."]
	keycaps=["MOVE","A","HOLD X"]

func animate_step():
	var boost=progress(.91,1.51)
	var turn=progress(1.51,2.1)*PI
	var run=progress(2.1,2.77)
	var x=118+140*progress(.02,.91)+192*boost+74*sin(turn)-337*run
	var y=170-74*cos(turn)
	var fares=int(t>=1.51 or x>=406)+int(t>=2.1 and x<=180)
	var loaded=(x>=221 and fares==0) or (fares==1 and x<=367 and t>2)
	tile(25,41,558,260,INK,SKY,4,99)
	tile(131,137,345,66,Color("422655"),PAPER,3,32)
	for k in 4:
		var gx=[221,406,367,180][k]
		var row=96 if k<2 else 244
		var col=MINT if k%2==0 else GOLD
		draw_line(Vector2(gx,row-41),Vector2(gx,row+41),col,7,true)
		cue_at(gx,26 if k<2 else 316,"IN" if k%2==0 else "OUT",col,81)
	prop("boost",317,96,44)
	arrow(Vector2(312,245),Vector2(244,245),SKY)
	arrow(Vector2(522,145),Vector2(522,193),SKY)
	word(209,170,"1 FARE" if fares==1 else "%d FARES"%fares,26,GOLD,128,true)
	var msg="PICK UP" if fares==0 else "OUT  +1"
	if loaded: msg="ON BOARD"
	elif fares==1 and t>1.8: msg="NEXT IN"
	word(369,170,msg,26,MINT if loaded else PAPER,150,true)
	if fares==0 and not loaded:
		cast(1,244,133,"idle",.54)
	elif not loaded and fares==1:
		cast(1,331,281,"idle",.54)
	if loaded:
		cast(1,x-16*cos(turn),y+10,"portrait",.39)
	cast(0,x+10*cos(turn),y+10,"portrait",.39)
	if boost>.04 and boost<1:
		for j in 3:
			draw_line(Vector2(x-91,y-13+13*j),Vector2(x-39,y-13+13*j),MINT,4,true)
	prop("car",x,y,87,turn,hue(0))
	prop("lights",x,y,87,turn)
