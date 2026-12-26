extends "res://lessons/preview.gd"
## The lap and the numeric total are both visible before and after the gate.
func build():
	objective="Collect the most stars in 38 seconds!"
	captions=["Jump for stars. Big +3, winged +2.","Gate +4! Warp back to the start.","Dash into the next lap until 0:00."]
	keycaps=["A","MOVE","X"]

func animate_step():
	var jump=progress(.07,.86)
	var rush=progress(1.02,1.53)
	var travel=progress(1.91,2.34)
	var again=progress(2.53,2.98)
	var total=0 if t<.63 else (3 if t<1.51 else 7)
	var returned=t>=2.34
	var x=98+jump*179+rush*225
	var y=245-76*sin(PI*jump)-39*jump-29*sin(PI*rush)
	if returned:
		x=98+again*113
		y=245-74*sin(PI*again)
	prop("cloud",103,296,182)
	prop("cloud",284,257,165)
	prop("gate",510,218,146)
	tile(14,10,580,50,INK,tint_color,3,14)
	word(81,34,"LAP 2" if returned else "LAP 1",26,SKY,111,true)
	prop("star",234,34,32)
	word(315,34,"%d STARS"%total,25,GOLD,120,true)
	word(518,34,"0:%02d"%(38-int(t*2)),27,PAPER,110,true)
	if total==0:
		prop("star",271,124,58)
		word(271,124,"3",20,PAPER,30,true,5)
	elif total==3:
		pop(310,96,"+3",GOLD)
	if phase==0:
		cue_at(98,315,"START",MINT)
	if phase==1:
		if total==7:
			pop(471,96,"+4 STARS",GOLD)
		else:
			arrow(Vector2(359,177),Vector2(441,177),GOLD)
	if phase==2:
		arrow(Vector2(479,302),Vector2(133,302),SKY)
		cue_at(302,303,"NEXT LAP",LIME)
		cue_at(491,95,"+4 STARS",GOLD)
		if travel<1.0:
			prop("star",510-414*travel,207+54*sin(PI*travel),76)
			return
		if not reduced:
			draw_circle(Vector2(98,206),76,PAPER,false,7,true)
			draw_circle(Vector2(98,206),84,SKY,false,6,true)
		if again>0:
			for k in 4:
				draw_line(Vector2(x-131,y-20+k*9),Vector2(x-55,y-20+k*9),PAPER,5,true)
	for j in 4:
		prop("leg",x-31+j*16,y+29,16,cos(j+t*13)*.52)
	prop("tail",x-62,y+6,58,sin(t*8)*.28)
	prop("unicorn",x+11,y,124)
	cast(0,x-7,y-4,"ride",.75)
