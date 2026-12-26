extends "res://core/paint.gd"
const Rig=preload("res://actors/rig.gd")
const WATT=preload("res://assets/watt.svg")
const EYES=preload("res://assets/watt-eyes.svg")
const YELL=preload("res://assets/watt-yell.svg")
const CUP=preload("res://assets/cup.svg")
const PANEL=Color("2b274b")
const LINE=Color("7862af")
const DIM=Color("afa0d7")
const AURA=Color("1c1934")
const PINK=Color("ff88bb")
var game
var lesson
var p
var models=[]
var previews={}
var props={}
var tick:=0.0
var big:=0
var tile_data:=[]
var _hud_stamp:=-1
func model(profile:Dictionary,x:float,y:float,s:float,pose:String="idle",face:float=1.0):
	var rig=Rig.new()
	rig.position=Vector2(x,y)
	rig.scale=Vector2.ONE*s
	add_child(rig)
	rig.configure(profile)
	rig.pose(pose,0,face)
	models.append([rig,pose,face])
	return rig
func cells(num:int,top:float,bottom:float):
	var across=num if num<=4 else ceili(num/2.0)
	var h=(bottom-top-14)/(2 if num>4 else 1)
	var w=minf(349,(1236.0-14*across)/across)
	tile_data=[]
	for i in num:
		var row=i/across
		var cols=mini(across,num-row*across)
		var x=640+(i%across-(cols-1)*.5)*(w+14)
		tile_data.append([x,top+row*(h+14),w,h])
func refresh():
	_hud_stamp=-1
	queue_redraw()
	p=game.party
	if is_instance_valid(lesson):
		lesson.free()
		lesson=null
	for entry in models:
		entry[0].free()
	models.clear()
	match game.page:
		"final":
			for a in podium_positions():
				model(p.profiles[a[3]],a[0],a[1],a[2],"win",-1.0 if a[0]>355 else 1.0)
		"lobby","seats","report":
			var lobby=game.page!="report"
			var num=p.settings.slots if lobby else game.count
			cells(num,158 if lobby else 175,571 if lobby else 603)
			for i in num:
				var a=tile_data[i]
				var pose="idle" if lobby else ("win" if i in game.champion else "lose")
				var s=minf((a[3]-(84 if num>4 else 128))/136.0,a[2]/136)
				model(p.profiles[i],a[0],a[1]+a[3]-(49 if num>4 else 80),s,pose,-1.0 if a[0]>640 else 1.0)
		"creator":
			model(game.draft,244,563,3.05,"emote" if game.category==4 else "idle")
			var k=game.GROUPS[game.category][game.cursor]
			var total=game.choices[k].size()
			var count=mini(5,total)
			for i in count:
				var t=game.draft.duplicate()
				t[k]=posmod(game.draft[k]+i-2,total)
				var full=k in ["color","outfit","emote"]
				model(t,587+i*143,553 if full else 526,1.04 if full else 1.38,("emote" if k=="emote" else "idle") if full else "portrait")
		"play","countdown":
			if game.count<=4:
				for i in game.count:
					var a=hud_bounds(i)
					model(p.profiles[i],a.position.x+41,61,.81,"portrait")
		"guide":
			var path="res://lessons/%s.gd"%game.current.id
			if ResourceLoader.exists("res://games/%s/lesson.gd"%game.current.id):
				path="res://games/%s/lesson.gd"%game.current.id
			lesson=load(path if ResourceLoader.exists(path) else "res://lessons/preview.gd").new()
			add_child(lesson)
			lesson.position=Vector2(42,118)
			lesson.setup(game)
		"select","quick":
			for entry in (game.games if game.page=="select" else game.resolve_ids(["glitter","kittens","office"])):
				if not previews.has(entry.id):
					previews[entry.id]=load(entry.assets[0])
					var path=entry.get("prop","")
					if path=="":
						var item={"chefs":"critic","glitter":"star","reactor":"robot","fishing":"puffer","office":"chair","gravity":"stamp","button":"cap","dating":"ghost","taxes":"coin"}.get(entry.id,"")
						if item!="":
							path="res://games/%s/%s.svg"%[entry.id,item]
						elif entry.assets.size()>1:
							path=entry.assets[1]
					if path!="" and ResourceLoader.exists(path):
						props[entry.id]=load(path)
	animate(game.clock)
func animate(t:float):
	tick=t if not p.settings.reduced else 0
	big=3 if p.settings.large else 0
	for entry in models:
		entry[0].pose(entry[1],tick,entry[2])
	# A score panel is retained by CanvasItem. Portrait poses update independently.
	if game.page=="play" and game.age>.46 and game.notify_time<=0:
		var w=game.world
		var stamp=hash([w.status,ceili(w.left),w.scores,w.score_times])
		if stamp==_hud_stamp:
			return
		_hud_stamp=stamp if w.elapsed-w.score_times.max()>.75 else -1
	else:
		_hud_stamp=-1
	queue_redraw()

func backdrop():
	draw_rect(Rect2(-1280,-720,3840,2160),AURA)
	poly([0,0,816,0,258,720,0,720],Color("29234b"))
	poly([1170,0,1280,0,1280,720,616,720],Color("272142"))
	for i in 64:
		var x=fposmod(i*127.3+2*tick,1370)-30
		var y=fposmod(i*254.69,880)-80
		if i%4==0:
			twinkle(Vector2(x,y),6+i%9,Color("524080"))
		else:
			draw_circle(Vector2(x,y),1+i%3,Color("493772"))
	for i in 19:
		draw_line(Vector2(-35+i*12,629),Vector2(-19+i*12,607),Color("52417e"),4,true)
func watt(x:float,y:float,size:float,calling:bool=false):
	var moving=not p.settings.reduced
	var talk=calling and (not moving or fposmod(tick*6.5,1.0)<.7)
	draw_set_transform(Vector2(x,y+size*.03*sin(tick*3.1)),.10*sin(tick*2.9),Vector2.ONE*(size/420.0))
	draw_texture(WATT,Vector2(-210,-210))
	if moving and fposmod(tick+2.6,3.1)<.10:
		draw_line(Vector2(-68,-38),Vector2(-8,-38),INK,14,true)
		draw_line(Vector2(27,-38),Vector2(84,-38),INK,14,true)
	else:
		draw_texture(EYES,Vector2(-210,-210))
	if talk:
		draw_texture(YELL,Vector2(-210,-210))
	else:
		draw_line(Vector2(-10,39),Vector2(27,33),INK,12,true)
	draw_set_transform(Vector2.ZERO)

func spotlight(x:float,y:float,w:float,h:float,col:Color):
	var offset=sin(tick*2.8+x)*w*.05
	poly([x-w*.12+offset,y+4,x+w*.12+offset,y+4,x+w*.46,y+h,x-w*.46,y+h],Color(col,.135))
	draw_set_transform(Vector2(x,y+h),0,Vector2(1,.126))
	draw_circle(Vector2.ZERO,w*.43,INK)
	draw_circle(Vector2.ZERO,w*.39,col)
	draw_circle(Vector2.ZERO,w*.33,Color("46376c"))
	draw_set_transform(Vector2.ZERO)

func confetti():
	if game.champion.is_empty():
		return
	for k in 79:
		var v=Vector2(fposmod(117.63*k+sin(k+tick*3)*36,1280),fposmod(343.6*k+tick*(77+k%11*7),768)-24)
		var ray=Vector2.from_angle(2.8*tick+k*4.3)
		if k%7==0:
			twinkle(v,8,hue(k%8))
		else:
			draw_line(v-ray*5,v+ray*5,hue(k%8),5,true)

func brand():
	watt(64,53,91,game.page in ["report","final","guide"])
	word(110,52,"ODD",60,PAPER,0,true,5,1)
	word(202,52,"SHIFT",60,LIME,0,true,5,1)

func entrance():
	if p.settings.reduced or game.age>.39 or game.page not in ["guide","report","lobby","select","final"]:
		return
	# A marquee chase around the frame, leaving every hint and action live.
	var sweep=smoothstep(0,.39,game.age)
	var center=1530*sweep-88
	for y in [1,715]:
		for j in 10:
			var x=center-19*j
			poly([x,y+5,x+5,y,x+20,y,x+15,y+5],hue(j))

func header(title:String,subtitle:String=""):
	brand()
	tile(378,20,524,65,LIME,INK,4,20,5)
	word(640,50,title.to_upper(),45,INK,487,true)
	if subtitle:
		word(1245,53,subtitle,22+big,LILAC,306,false,0,-1)
func prompts(items:Array):
	items=items.duplicate(true)
	var shortcuts={}
	var owner=p.devices[game.profile_index] if game.page=="creator" else game.host
	if game.page=="seats":
		owner=game.moving
	if owner==-1:
		shortcuts={"LB":"[","RB":"]","A":"SPACE","X":"X","B":"ESC","Y":"Y","START":"ENTER","D":"ARROWS"}
	elif owner==-2:
		shortcuts={"LB":"Q","RB":"E","A":"F","X":"H","B":"G","Y":"T","START":"TAB","D":"WASD"}
	for item in items:
		item[0]=shortcuts.get(item[0],"D-PAD" if item[0]=="D" else item[0])
	tile(23,651,1234,60,Color("16142d"),LINE,3,18)
	var widths=[]
	var total=0.0
	var sizes=18+big
	for a in items:
		var w=FONT.get_string_size(a[1],HORIZONTAL_ALIGNMENT_LEFT,-1,sizes).x+maxf(39,14*a[0].length())+10
		total+=w
		widths.append(w)
	var gap=(1190-total)/(items.size()+1)
	var x=45+maxf(gap,0)
	for i in items.size():
		var a=items[i]
		var code:String=a[0]
		var w=maxf(39,14*code.length())
		var c={"A":LIME,"B":Color("ff8c79"),"X":Color("6dddfa"),"Y":Color("ffda58"),"START":LIME}.get(code,LILAC)
		tile(x,663,w,36,c,INK,2,18)
		word(x+w*.5,681,code,19,INK,w-10)
		word(x+w+10,681,a[1],sizes,PAPER,maxf(26,widths[i]-w-10+minf(0,gap*1.35)),false,0,1)
		x+=widths[i]+gap

func lobby_view():
	var moving=game.page=="seats"
	header("Move controller" if moving else "Crew check","LOCAL  /  2–8 PLAYERS")
	var slots:int=p.settings.slots
	var active=p.occupied().size()
	word(44,119,"<   %d  SEATS   >"%slots,25,PAPER,230,true,0,1)
	var headline="PRESS   A   ON EACH CONTROLLER" if not active else ("WAITING FOR THE CREW" if not p.all_ready() else "ALL SET!   "+device_key("RB")+"   FOR QUICK SHIFT")
	if moving:
		headline="P%d     /     CHOOSE A SEAT"%(p.devices.find(game.moving)+1)
	elif p.LOST in p.devices:
		headline="P%d OFFLINE    /    A TO REJOIN"%(game.reclaim+1)
	word(640,120,headline,29,LIME,560,true)
	word(1235,119,"CPU    /    "+game.SKILLS[p.settings.skill].to_upper(),26,PAPER,280,true,0,-1)
	for i in slots:
		var a=tile_data[i]
		var x=a[0]
		var y=a[1]
		var w=a[2]
		var h=a[3]
		var l=x-w*.5
		var r=x+w*.5
		var c=hue(i)
		var occupied=p.devices[i]!=p.BOT
		var ready=p.ready[i]
		var compact=slots>4
		var floor_y=y+h-(48 if compact else 79)
		tile(l,y,w,h,INK,c if occupied else LINE,4,23,7)
		tile(l+7,y+7,w-14,h-14,AURA.lerp(c,.27),Color.TRANSPARENT,0,18)
		poly([l+8,y+h*.70,l+w*.67,y+8,r-16,y+8,l+w*.58,y+h*.43,r-8,y+h*.32,l+w*.39,y+h-8,l+14,y+h-8,l+w*.39,y+h*.56],Color(c,.18))
		for j in 9:
			for u in 6:
				draw_circle(Vector2(l+19+j*9,y+19+u*9),2.6-.23*u-.08*j,Color(c,.42))
		twinkle(Vector2(r-31,y+h*.40),11+2*sin(4*tick+i),c)
		twinkle(Vector2(l+39,y+h*.64),7,PAPER)
		tile(l+16,y+14,60,38,c,INK,3,13)
		word(l+46,y+33,"P%d"%(i+1),26,INK,52,true)
		var dev=p.devices[i]
		var text="CPU" if dev==p.BOT else ("OFFLINE" if dev==p.LOST else ("PAD" if dev>=0 else ("KEYS %d"%-dev)))
		word(r-18,y+32,text,18+big,PAPER,w*.38,false,2,-1)
		draw_set_transform(Vector2(x,floor_y),0,Vector2(1,.17))
		draw_circle(Vector2.ZERO,minf(.34*w,.32*h),Color("18132ec3"))
		draw_set_transform(Vector2.ZERO)
		var ht=32 if compact else 45
		var by=y+h-(40 if compact else 58)
		if moving:
			var selected=game.cursor==i
			var mine=dev==game.moving
			var badge="STAY" if mine else ("RESERVED" if dev==p.LOST else ("SWAP" if occupied else "MOVE HERE"))
			if selected:
				tile(l-4,y-4,w+8,h+8,Color.TRANSPARENT,LIME,6,24)
			tile(l+14,by,w-28,ht,LIME if selected else PANEL,INK,2,13)
			word(x,by+ht/2,badge if selected else ("THIS PAD" if mine else text),25,INK if selected else PAPER,w-48,true)
			continue
		var col=LIME if ready else (PINK if occupied else Color("4a406c"))
		tile(l+14,by,w-28,ht,col,INK,2,13)
		word(x,by+ht/2,"READY" if ready else (("SPACE" if dev==-1 else ("F" if dev==-2 else "A"))+"   /   READY UP" if occupied else "A   /   JOIN"),23 if compact else 29,INK if occupied else PAPER,w-48,true)
	if moving:
		word(640,609,"Move your controller. Looks and button settings stay with each seat.",21+big,LILAC,1190)
		prompts([["D","Choose seat"],["A","Confirm"],["B","Cancel"]])
		return
	word(640,607,"Left / Right   Seats      •      Up / Down   CPU level      •      "+device_key("LB")+"   Switch seats      •      Space or F   Keyboard",18+big,LILAC,1190)
	prompts([["A","Join / ready"],["RB","Quick Shift"],["START","Pick games"],["Y","Create"],["X","Settings"],["B","Leave / quit"]])

func quick_view():
	var rounds=game.quick_games()
	var people=range(8).filter(func(i):return not p.is_bot(i)).size()
	var bots=game.quick_size-people
	header("Quick Shift","2 MIN PLAY" if game.trio else "78 SEC PLAY")
	word(640,131,"A SHORT DEMO BEFORE EACH ROUND    /    MOST WINS TAKES THE CUP",28+big,PAPER,1150,true)
	for i in rounds.size():
		var entry=rounds[i]
		var x=640+404*(i-(rounds.size()-1)*.5)
		var col=Color(entry.color)
		tile(x-193,181,386,265,PANEL,col,4,20,7)
		draw_texture_rect(previews[entry.id],Rect2(x-182,192,364,152),false)
		draw_prop(entry,Vector2(x,267),128)
		tile(x-172,200,54,42,INK,col,2,13)
		word(x-145,221,"%02d"%(i+1),25,col,45,true)
		tile(x+95,200,78,42,INK)
		word(x+134,221,"%ds"%entry.duration,21,PAPER,65)
		word(x,377,entry.title,32+big,PAPER,356,true)
		var hint={"glitter":"Race for stars","kittens":"Team up to save kittens","office":"File forms and dodge chairs"}
		word(x,418,hint[entry.id],20+big,col,359)
	tile(44,487,1192,100,INK,LINE,3,23,6)
	var info=["%d JOINED"%people,"<   %d CPU   >"%bots,"CPU    /    "+game.SKILLS[p.settings.skill].to_upper()]
	for i in 3:
		var x=247+i*392
		word(x,523,info[i],32+big,LIME if i==1 else PAPER,358,true)
		word(x,561,["Controllers & keys","Left / Right to change","Up / Down for difficulty"][i],18+big,LILAC,355)
	word(640,622,"One point for each winner. Co-op wins count for everyone.",19+big,PAPER,1170)
	prompts([["A","Start shift"],["Y","Two rounds" if game.trio else "Add co-op"],["B","Lobby"]])

func creator_view():
	header("Character studio","PLAYER  %d    /    LOCAL"%(game.profile_index+1))
	tile(28,112,433,509,Color("42356b"),LINE,4,28,8)
	poly([33,530,320,213,225,370,454,266,342,518,179,560],Color("68509a"))
	poly([32,543,265,366,218,460,457,343,407,550,32,552],LIME)
	draw_set_transform(Vector2(245,558),0,Vector2(1,.15))
	draw_circle(Vector2.ZERO,178,INK)
	draw_circle(Vector2.ZERO,170,LILAC)
	draw_set_transform(Vector2.ZERO)
	tile(51,131,75,47,hue(game.profile_index),INK,3)
	word(89,154,"P%d"%(game.profile_index+1),34,INK,65,true)
	twinkle(Vector2(399,178),25,LIME)
	twinkle(Vector2(374,151),10,PAPER)
	word(244,593,["Probably employable.","Has a spare plan.","Reads the fine print.","Brought a broom.","Knows the shortcut.","Might be a ghost.","Has excellent snacks.","Certified night owl."][game.profile_index],25,PAPER,370,true)
	tile(485,112,765,509,PANEL,LINE,4,24,7)
	for i in game.GROUP_NAMES.size():
		var x=500+147*i
		tile(x,126,140,51,LIME if i==game.category else LILAC,INK,3,14)
		word(x+70,151,game.GROUP_NAMES[i].to_upper(),26,INK,130,true)
	var group=game.GROUPS[game.category]
	for i in group.size():
		var k=group[i]
		var active=game.cursor==i
		var y=193+i*52
		var val=game.choices[k][game.draft[k]]
		tile(508,y,718,46,INK,LIME if active else LINE,3 if active else 1,11)
		word(529,y+23,k.capitalize(),20+big,LIME if active else PAPER,235,false,0,1)
		word(974,y+23,("<     "+val+"     >") if active else val,20+big,PAPER,311)
		word(1205,y+23,"%02d / %02d"%[game.draft[k]+1,game.choices[k].size()],16,DIM,92,false,0,-1)
	if group.size()<4:
		word(865,365,"D-pad     /     Choose a feature and try a look",18+big,LILAC,636)
	for i in 5:
		var c=LIME if i==2 else LINE
		tile(521+i*143,425,131,142,Color("64538d") if i!=2 else Color("9c84cc"),c,5 if i==2 else 2,17)
	var tabs={-1:"[   /   ]",-2:"Q   /   E"}.get(p.devices[game.profile_index],"LB  /  RB")
	word(866,593,tabs+"    Change category",20+big,LILAC)
	prompts([["A","Save look"],["X","Surprise me"],["Y","Reset"],["B","Cancel"]])

func format_mode(data:Dictionary)->String:
	match data.mode:
		"Free": return "FREE FOR ALL"
		"Solo": return "%d vs 1"% (maxi(data.min,p.settings.slots)-1)
		"Teams": return "TEAM BATTLE"
		_: return "CO-OP  /  CPU"

func select_view():
	header("Pick your shift","%d GAMES   /   OFFLINE"%game.games.size())
	var sel=game.selection
	var page=maxi(0,sel-1)/6
	var total=game.games.size()
	var pages=ceili(total/6.0)
	var highlight=sel==0
	var preview=highlight and game.preset!=0 and game.queue_ids.is_empty()
	# Set cards show the first rounds in play order. Keep the IDs used for
	# the custom queue and the full five-page browser completely separate.
	var entries=game.curated() if preview else game.games
	tile(36,102,1208,70,LIME if highlight else PANEL,INK if highlight else LINE,3,18,4)
	var fg=INK if highlight else PAPER
	twinkle(Vector2(73,137),17,fg)
	word(112,135,game.SETS[game.preset][0].to_upper(),33,fg,482,true,0,1)
	word(822,135,"%d ROUNDS"%(game.lengths[game.cursor] if game.preset==0 else game.curated().size()),30,fg,240,true)
	word(1208,137,device_key("X")+"    Shuffle length",18+big,fg,230,false,0,-1)
	for index in range(page*6,mini(page*6+6,entries.size())):
		var data=entries[index]
		var x=36+index%3*406
		var y=192+(index%6)/3*190
		var focus=sel==index+1
		var c=LIME if focus else LINE
		tile(x,y,392,178,PANEL,c,5 if focus else 2,18,6)
		var area=Rect2(x+10,y+9,372,111)
		var texture=previews[data.id]
		var ts=texture.get_size()
		draw_texture_rect_region(texture,area,Rect2(0,ts.y*.26,ts.x,ts.y*.53))
		draw_rect(area,Color("170e292d"))
		draw_prop(data,Vector2(x+207,y+66),104)
		tile(x+16,y+17,136,32,INK,Color(data.color),2,11)
		word(x+84,y+32,format_mode(data),17,Color(data.color),122,true)
		tile(x+305,y+17,67,32,INK)
		word(x+339,y+33,"%ds"%data.duration,18)
		if data.id=="custard":
			tile(x+305,y+78,67,31,LIME,INK,2,10)
			word(x+338,y+93,"NEW",20,INK,57,true)
		if preview or index+1 in game.queue_ids:
			tile(x+16,y+77,64,34,LIME,INK,2,10)
			word(x+48,y+93,"#%d"%(index+1 if preview else game.queue_ids.find(index+1)+1),21,INK)
		word(x+195,y+146,data.title,31+big,c if focus else PAPER,356,true)
	# The final row can be empty. Make it a useful controller preview without
	# changing the six-per-page navigation grid or adding a focusable tile.
	if sel>0 and page==pages-1 and total-6*page<=3:
		var entry=game.games[sel-1]
		var accent=Color(entry.color)
		tile(36,389,1204,164,INK,LINE,2,18,4)
		spotlight(127,403,145,126,accent)
		draw_prop(entry,Vector2(126,464),106)
		word(226,425,entry.title.to_upper(),31+big,accent,485,true,0,1)
		word(1206,425,device_key("A")+"   /   Watch the demo",19+big,LILAC,466,false,0,-1)
		word(226,465,entry.get("objective",entry.rules[0]),22+big,PAPER,958,false,0,1)
		for b in 3:
			var x=224+331*b
			tile(x,495,88,39,[LILAC,LIME,Color("73e6ff")][b],INK,2,12)
			word(x+44,514,device_key(["MOVE","A","X"][b]),22,INK,77,true)
			word(x+99,514,entry.controls[b],20+big,PAPER,217,false,0,1)
	if sel==0:
		var names="One point per win. Ties count.   "+device_key("Y")+"   for 3 new games & themed sets."
		if preview:
			names="Play these rounds in order. Empty seats get CPU teammates or rivals."
			if entries.size()>6:
				names="Then   /   "+"   /   ".join(entries.slice(6).map(func(d):return d.title))
		word(640,590,names,20+big,LIME,1130)
	else:
		word(640,590,game.games[sel-1].tagline,24+big,PAPER,1130)
	if preview:
		word(640,625,"SET PREVIEW    /    "+device_key("Y")+"   NEXT SET    /    "+device_key("A")+"   START",17+big,LILAC,960)
	elif pages>1:
		word(640,625,"%s      /      PAGE  %d  OF  %d      /      %s"%[device_key("LB"),page+1,pages,device_key("RB")],17+big,LILAC,780)
	var actions=[["D","Browse all" if preview else "Browse"],["A","Play set" if preview else "How to play"],["X","Shuffle"],["Y","Queue" if sel else ("Next set" if game.queue_ids.is_empty() else "Clear queue")],["B","Lobby"]]
	if not game.queue_ids.is_empty():
		actions.insert(4,["START","Play %d"%game.queue_ids.size()])
	prompts(actions)

func draw_prop(data:Dictionary,at:Vector2,size:float):
	var icon=props.get(data.id)
	if not icon:
		return
	var radius=icon.get_size()
	var sc=size/maxf(radius.x,radius.y)
	draw_set_transform(at,0.12*sin(tick*1.6),Vector2.ONE*sc)
	draw_texture(icon,-radius*.5+Vector2(3,5)/sc,Color("130e268f"))
	draw_texture(icon,-radius*.5)
	draw_set_transform(Vector2.ZERO)
	twinkle(at+Vector2(size*.53,-23),8,Color(data.color))
	twinkle(at+Vector2(-size*.57,14),6,PAPER)

func device_key(code:String)->String:
	var pad=game.host
	if code=="MOVE + X":
		return {-1:"AIM + X",-2:"AIM + H"}.get(pad,"AIM + X")
	if code=="MOVE / A":
		return {-1:"RUN / SPC",-2:"RUN / F"}.get(pad,"RUN / A")
	if code=="STICK + A":
		return {-1:"AIM + SPACE",-2:"AIM + F"}.get(pad,code)
	if pad==-1:
		return {"A":"SPACE","A / X":"SPACE / X","HOLD A":"HOLD SPACE","MOVE":"ARROWS","START":"ENTER","LB":"[","RB":"]"}.get(code,code)
	if pad==-2:
		return {"A":"F","X":"H","A / X":"F / H","MOVE":"WASD","START":"TAB","LB":"Q","RB":"E","Y":"T","HOLD A":"HOLD F","HOLD X":"HOLD H"}.get(code,code)
	return "STICK" if code=="MOVE" else code

func role_label(i:int,short:bool=false)->String:
	var d=game.current
	match d.mode:
		"Solo":
			if d.has("score_labels"):
				return d.score_labels[int(i==game.solo)] if short else d.roles[int(i==game.solo)].to_upper()
			if i==game.solo:
				return d.roles[-1].to_upper() if not short else {"kaiju":"GIANT","button":"HOST"}.get(d.id,"SOLO")
			return "CREW"
		"Co-op": return "ALLY"
		"Teams": return ("SIDE " if not short else "")+d.roles[i%2]
	return ""

func guide_view():
	var data=game.current
	var c=Color(data.color)
	header(data.title,"ROUND   %d  /  %d    •    %ds"%[game.stage+1,game.playlist.size(),data.duration])
	tile(30,106,632,403,PANEL,c,3,18,6)
	for i in 3:
		var x=42+i*204
		var y=476
		var cc=c if i==lesson.phase else LINE
		tile(x,y,200,18,cc,INK,2,7)
		var fill=1.0 if lesson.reduced or lesson.manual else lesson.f
		if i==lesson.phase:
			tile(x+3,y+3,maxf(2,194*fill),12,PAPER,Color.TRANSPARENT,0,5)
	tile(680,106,570,403,PANEL,LINE,3,18,6)
	word(964,141,lesson.objective,31+big,c,539,true)
	for i in 3:
		var y=173+i*66
		var active=i==lesson.phase
		var code=lesson.keycaps[i]
		var cap=LILAC if code=="MOVE" else (LIME if "A" in code else Color("73e6ff"))
		tile(695,y,540,59,INK if active else AURA,c if active else PANEL,3,13)
		tile(705,y+10,97,39,cap,INK,2,12)
		word(754,y+29,device_key(code),21,INK,86,true)
		word(815,y+29,lesson.captions[i],20+big,PAPER if active else Color("dfd8ff"),405,false,0,1)
	draw_line(Vector2(698,385),Vector2(1230,385),LINE,2)
	for i in 3:
		var x=785+i*180
		var label=device_key(["MOVE","A","X"][i])
		var cap=[LILAC,LIME,Color("73e6ff")][i]
		word(x,418,label,23+big,cap,164,true)
		word(x,462,data.controls[i],20+big,PAPER,170)
	var solo=data.mode=="Solo"
	word(44,554,format_mode(data),29+big,LIME,251,true,0,1)
	word(44,601,"<   Change "+data.roles[-1]+"   >" if solo else "Practice is unscored",18+big,PAPER,247,false,0,1)
	var span=minf(188,937.0/game.count)
	var start=777-span*(game.count-1)*.5
	for i in game.count:
		var col=hue(i)
		var x=start+span*i
		var cpu=p.is_bot(i)
		var role=role_label(i)
		var focus=i==game.solo and solo
		var w=span-9
		tile(x-w*.5,531,w,97,INK.lerp(col,.21),LIME if focus else col,4 if focus else 2,14)
		word(x-w*.21,563,"P%d"%(i+1),29,col,w*.42,true)
		word(x+w*.19,563,"CPU" if cpu else ("PAD" if p.devices[i]>=0 else "KEY"),17+big,LILAC if cpu else PAPER,w*.41,true)
		word(x,602,role if role else ("RIVAL" if cpu else "HUMAN"),20+big,LIME if focus else col,w-12,true)
	prompts([["A","Play now"],["X","Practice"],["Y","Next tip" if not lesson.manual or lesson.phase<2 else "Auto tips"],["B","Quick Shift" if game.quick else "Picker"]])

func hud_bounds(i:int)->Rect2:
	var n=game.count
	var half=ceili(n/2.0)
	var span=(524.0/half)
	var w=minf(span-12,239)
	var x=529-(half-i)*span+6 if i<half else 751+(i-half)*span+6
	if n==2 and i==0:
		x=523-w
	return Rect2(x,8,w,58)

# Compact score contract for the on-field countdown. Runtime targets follow crew size.
func objective()->String:
	var w=game.world
	match game.current.id:
		"custard":return "Get %d pies past P%d in 7 serves. Late throws count as stops."%[w.target,w.solo+1]
		"shadow":return "Crew   •   Deliver 3 keys. Shadow   •   Run out the clock."
		"button":return "Host needs %d points. Crew   •   Avoid the trap."%w.required
		"kaiju":return "Stomp the city. Crew   •   Block on gold to hit back."
		"chefs":return "Serve %d bowls together before time runs out."%w.goal
		"reactor":return "Deliver %d cells together. Stand on the switch."%w.goal
		"train":return "Board 10 ghosts in 14 stops. Steer, then whistle."
		"planet":return "Deliver 8 parcels. Line up, shield and launch."
		"glitter":return "Most stars at 0:00 wins. Gate +4, then lap again."
		"office":return "File for points. Gold pays double. Most points wins."
		"slice":return "Most goals wins. Kick during a dash for power."
		"taxi":return "First to 6 fares or most fares at 0:00."
		"gravity":return "Collect mail. Express pays double. Top score wins."
		"fishing":return "Reel in the most loot. Watch the line tension."
		"dating":return "Most hearts wins. Lock early to risk two."
		"disco":return "Most style wins. Let go on the red hand."
		"exam":return "Most marks wins. Remember the order. Wrong −1."
		"seated":return "Freeze on red. Popcorn +3. Most points wins."
		"magnet":return "Most cash wins. Fire into the matching bin."
		"pinball":return "Top score wins. Bells +1. Moving ghost +3."
		"taxes":return "Most coins wins. Stay on a refund for +3."
	return game.current.get("objective",game.current.rules[0])

func hud():
	if game.position.y>=35:
		var c=Color(game.current.color)
		draw_rect(Rect2(0,-40,1280,40),INK)
		draw_rect(Rect2(0,720,1280,40),INK)
		word(26,-20,game.current.title.to_upper(),24,c,510,true,0,1)
		var heading="WARM-UP" if game.training else "ROUND   %d  /  %d"%[game.stage+1,game.playlist.size()]
		word(640,-20,heading,17+big,PAPER)
		word(1254,-20,format_mode(game.current),21,c,310,true,0,-1)
		var icons=["STICK","A","X"]
		if game.host==-1:
			icons=["ARROWS","SPACE","X"]
		elif game.host==-2:
			icons=["WASD","F","H"]
		for k in 3:
			var x=30+306*k
			word(x,739,icons[k],19+big,[LILAC,LIME,Color("65d9ff")][k],86,true,0,1)
			word(x+80,739,game.current.controls[k],17+big,PAPER,210,false,0,1)
		word(1250,739,device_key("START")+"   /   Pause" if game.page=="play" else device_key("Y")+"   /   Emote in play",17+big,LILAC,290,false,0,-1)
	for i in game.count:
		var a=hud_bounds(i)
		var c=hue(i)
		var x=a.position.x
		var w=a.size.x
		var focus=game.current.mode=="Solo" and i==game.solo
		tile(x,7,w,58,INK,INK,4,15,4)
		tile(x+2,9,w-4,54,Color("231e34").lerp(c,.24),c,3,13)
		var fit=game.count<=4
		var role=role_label(i,true)
		if role=="":
			role=game.current.get("metric","PTS")
		var is_lap=game.current.id=="glitter"
		if is_lap:
			role="LAP %d"%(game.world.riders[i].laps+1)
		var recent=game.world.score_times[i]
		var delta=game.world.changes[i]
		var hot=game.world.elapsed-recent<.74
		var pc=LIME if delta>0 else Color("ff7289")
		var pw=73 if fit else 9
		var id_size=28+big if fit else 22+big
		word(x+pw,35 if not role else 26,"P%d"%(i+1),id_size,c,52,true,3,1)
		if role:
			word(x+pw,51,role,15 if fit else 14,LIME if focus else PAPER,58,true,0,1)
		tile(x+w*.56,14,w*.405,44,Color("181421c2"),pc if hot else Color.TRANSPARENT,3 if hot else 0,9)
		var bounce=0.0 if p.settings.reduced or not hot else 5.0*sin(PI*clampf((game.world.elapsed-recent)*3.1,0,1))
		if is_lap:
			var size=28 if fit else 17
			draw_texture_rect(game.world.STAR,Rect2(x+w*.56+3,36-size*.5,size,size),false)
			word(x+w*.76+size*.44,35-bounce,str(game.world.scores[i]),34 if fit else 24,pc if hot else PAPER,w*.39-size-4,true,2)
		else:
			word(x+w*.76,35-bounce,str(game.world.scores[i]),34 if fit else 26,pc if hot else PAPER,w*.33,true,2)
		if hot and not is_lap:
			var delta_at=x+w-13 if fit else x+w-10
			word(delta_at,53,("%+d"%delta),20 if fit else 16,pc,40 if fit else 29,true,4)
		elif focus:
			twinkle(Vector2(x+w-9,15),12,Color("ff566f"))
	var t=ceili(game.world.left)
	var c=Color("ff6577") if t<6 else Color(game.current.color)
	tile(541,6,198,62,INK,c,4,20,4)
	draw_arc(Vector2(578,38),14,0,TAU,32,PAPER,3,true)
	draw_line(Vector2(578,38),Vector2(578,27),PAPER,3)
	draw_line(Vector2(578,38),Vector2(586,42),PAPER,3)
	draw_line(Vector2(573,19),Vector2(583,19),PAPER,4)
	word(659,34,"%02d:%02d"%[t/60,t%60],47,c if t<6 else PAPER,121,true)
	if game.world.status!="":
		var w=minf(1060,FONT.get_string_size(game.world.status,HORIZONTAL_ALIGNMENT_LEFT,-1,18+big).x+30)
		tile(640-w*.5,71,w,33,INK,c,2)
		word(640,87,game.world.status,18+big,PAPER,w-21)
	if game.page=="countdown":
		draw_rect(Rect2(0,104,1280,616),Color("0f092166"))
		var progress=fposmod(game.countdown,1.0)
		var r=91 if p.settings.reduced else 91+11*pow(progress,5)
		var at=Vector2(640,313)
		for side in [-1,1]:
			for j in 4:
				var start=640+(179+j*57)*side
				var tip=start-36*side
				var band=c if (3-j)<ceili(progress*3) else LINE
				poly([start,274,tip,313,start,352,start+21*side,352,tip+21*side,313,start+21*side,274],band)
		draw_circle(at,r+6,INK)
		draw_arc(at,r-3,-PI/2,-PI/2+progress*TAU,76,LIME,8,true)
		word(640,302,str(ceili(game.countdown)),133,LIME,147,true)
		watt(537,249,151,true)
		tile(159,421,962,157,INK,c,4,24,8)
		word(640,449,game.current.title.to_upper(),38,PAPER,900,true)
		word(640,503,objective(),28+big,LIME,902)
		var detail=format_mode(game.current)
		if game.current.mode=="Solo":
			detail+="     /     P%d  IS  THE  %s"%[game.solo+1,game.current.roles[-1].to_upper()]
		if game.current.mode=="Teams":
			detail+="     /     "+game.current.get("side_hint","ALTERNATING SIDES")
		word(640,550,("PRACTICE    /    " if game.training else "")+detail,22+big,c,817,true)
		word(640,609,device_key("A")+"   /   Skip",21+big,PAPER,450,false,5)
	elif game.world.elapsed<.44:
		var rise=0 if p.settings.reduced else game.world.elapsed*141
		word(640,348-rise,"GO!",109,LIME,298,true,12)

func podium_positions()->Array:
	var slots=[]
	var n=game.champion.size()
	if n==0:
		return slots
	var cols=ceili(n*.5) if n>4 else n
	var w=587.0/cols
	var s=minf(2.36,w/112)
	for j in n:
		var row=j/cols
		var across=mini(n-row*cols,cols)
		var x=343+(j%cols-(across-1)*.5)*w
		var y=475 if n<=4 else 325+row*179
		s=minf(s,1.06 if n>4 else 2.22)
		slots.append([x,y,s,game.champion[j]])
	return slots

func final_view():
	confetti()
	header("Final standings","%d  ROUND%s    /    DONE"%[game.playlist.size(),"" if game.playlist.size()==1 else "S"])
	var title="Shared victory!" if game.champion.size()>1 else ("P%d wins the shift!"%(game.champion[0]+1) if game.champion else "The house wins.")
	if game.champion.size()==game.count:
		title="The whole crew wins!"
	tile(32,115,621,511,PANEL,LIME,4,28,9)
	word(344,157,title.to_upper(),46,LIME,569,true)
	if game.champion.is_empty():
		watt(343,346,266,true)
	else:
		for a in podium_positions():
			var col=hue(a[3])
			var size=a[2]
			spotlight(a[0],a[1]-size*120,size*107,size*120,col)
			tile(a[0]-28,a[1]+11,56,33,col,INK,3,10)
			word(a[0],a[1]+27,"P%d"%(a[3]+1),23,INK,51,true)
		for k in 15:
			twinkle(Vector2(71+fposmod(73.8*k,552),202+fposmod(79.33*k,286)),7+3*cos(tick*4+k),Color("ffdd77"))
	var quip="I was rooting for the furniture." if game.champion.is_empty() else ["Your prize is more shifts.","Please clap. It’s in the contract.","Payroll has left the building.","All that work for a tiny cup."][game.points.max()%4]
	tile(49,558,587,50,INK)
	word(344,582,quip,22+big,PAPER,557)
	tile(674,115,571,511,AURA,LINE,3,23,8)
	var ranking=range(game.count)
	ranking.sort_custom(func(a,b):return a<b if game.points[a]==game.points[b] else game.points[a]>game.points[b])
	var gap=minf(85,433.0/game.count)
	var y=387-(game.count-1)*gap*.5
	word(732,147,"RANK",20,LILAC,90,true)
	word(894,147,"CREW",20,LILAC,104,true)
	word(1170,147,"WINS",20,LILAC,94,true)
	for j in game.count:
		var i=ranking[j]
		var won=i in game.champion
		var c=hue(i)
		var h=gap-6
		var rank=1+ranking.filter(func(k):return game.points[k]>game.points[i]).size()
		tile(692,y-h*.5,535,h,INK.lerp(c,.3 if won else .14),c if won else LINE,3 if won else 1,12,3)
		word(730,y,"#%d"%rank,26+big,LIME if won else LILAC,60,true)
		tile(800,y-17,67,35,c,INK,2,10)
		word(833,y,"P%d"%(i+1),25,INK,56,true)
		word(933,y,"CPU" if p.is_bot(i) else ("PAD" if p.devices[i]>=0 else "KEYS"),18+big,PAPER,87)
		if won:
			draw_texture_rect(CUP,Rect2(1010,y-23,46,46),false)
		word(1172,y,str(game.points[i]),31+big,LIME if won else PAPER,85,true)
		y+=gap
	prompts([["A","Rematch"],["Y","Quick start"],["X","Picker"],["B","Lobby"]])

func report_view():
	confetti()
	header("Practice" if game.training else "Round results","%d  /  %d    •    %s"%[game.stage+1,game.playlist.size(),format_mode(game.current)])
	word(640,129,game.summary,36+big,PAPER,1156,true,4)
	var compact=game.count>4
	for i in game.count:
		var a=tile_data[i]
		var x=a[0]
		var y=a[1]
		var w=a[2]
		var h=a[3]
		var c=hue(i)
		var won=i in game.champion
		var left=x-w*.5
		var badge_height=33 if compact else 44
		tile(left,y,w,h,INK.lerp(c,.26 if won else .10),LIME if won else LINE,4,23,7)
		if won:
			spotlight(x,y+6,w*.88,h-(55 if compact else 85),c)
			var cup=50 if compact else 77
			draw_texture_rect(CUP,Rect2(left+w-cup-4,y+6,cup,cup),false)
			twinkle(Vector2(left+w-15,y+13),9+3*sin(tick*6),LIME)
		tile(left+9,y+9,58,badge_height,c,INK,3,11)
		word(left+38,y+9+badge_height*.5,"P%d"%(i+1),25,INK,48,true)
		var label="CPU" if p.is_bot(i) else ("PAD" if p.devices[i]>=0 else "KEYS")
		if compact:
			word(left+37,y+58,label,16,LILAC,55,true)
			if won:
				word(left+w-30,y+69,"WIN",19,LIME,52,true)
		else:
			word(left+39,y+70,label,18,LILAC,56,true)
			var role=role_label(i)
			word(x,y+31,"WIN!" if won else role,27,LIME if won else LILAC,w-165,true)
		var metric="TAGS" if game.current.id=="shadow" and i==game.solo else game.current.metric
		word(x,y+h-(49 if not compact else 34),"%s   %s"%[metric,game.metrics[i]],21 if not compact else 16,c,w-30)
		var record="PRACTICE" if game.training else "%d WIN%s"%[game.points[i],"" if game.points[i]==1 else "S"]
		word(x,y+h-(21 if not compact else 14),record,25 if not compact else 17,PAPER,w-35,true)
	var next="Standings" if game.stage+1==game.playlist.size() else "Next game"
	var items=[["A","Back to tips" if game.training else next],["B","Lobby"]]
	if game.training or game.playlist.size()==1:
		items.insert(1,["X","Replay now"])
		items.insert(2,["Y","Game picker"])
	elif game.stage+1<game.playlist.size():
		items.insert(1,["Y","Skip tips"])
	prompts(items)

func pads_view():
	header("Controller lab","BY SEAT   /   SAVED LOCALLY")
	var seat=game.pad_index
	var dev=p.devices[seat]
	var tone=hue(seat)
	var pad=p.pads[seat]
	var center=Vector2(349,368)
	var radius=137
	var live=dev>=0
	for i in 8:
		var x=110+i*134
		var selected=seat==i
		tile(x,114,119,53,hue(i) if selected else PANEL,hue(i) if p.devices[i]>=0 else LINE,3,16)
		word(x+59,138,"P%d"%(i+1),30,INK if selected else PAPER,90,true)
	tile(112,188,474,432,PANEL,tone,3,22,6)
	draw_circle(center,radius+6,INK)
	draw_arc(center,radius,0,TAU,96,tone,3,true)
	for a in [Vector2.UP,Vector2.RIGHT]:
		draw_line(center-a*radius,center+a*radius,LINE,2)
	draw_circle(center,radius*pad.deadzone/100.0,Color("7668a5"))
	var raw=p.inputs.raw_stick(dev).limit_length() if live else Vector2.ZERO
	var clean=p.inputs.move(dev) if live else Vector2.ZERO
	draw_circle(center+raw*radius,13,PAPER)
	draw_circle(center+clean*radius,9,LIME)
	word(center.x,543,"STICK  %d%%"%roundi(raw.length()*100),24+big,PAPER,316,true)
	word(center.x,581,"GAME  %d%%"%ceili(clean.length()*100),26+big,LIME,316,true)
	tile(609,188,560,432,PANEL,LINE,3,22,6)
	word(889,228,"P%d   /   "%(seat+1)+("CONNECTED" if live else "NO GAMEPAD"),29+big,tone,485,true)
	word(889,283,"Stick dead zone",25+big,PAPER,452)
	tile(690,309,398,19,INK)
	tile(690,309,maxf(2,398*pad.deadzone/40.0),19,tone)
	word(889,358,"%d%%"%pad.deadzone,34,tone,410,true)
	word(889,400,"Raise until GAME reads 0% at rest." if live else "These settings follow the seat.",20+big,PAPER,506)
	word(889,457,"Extra buttons   /   "+("ON" if pad.bumpers else "OFF"),27+big,LIME if pad.bumpers else LILAC,485,true)
	for j in 2:
		var x=650+248*j
		var pressed=live and p.inputs.down(dev,["x","a"][j])
		tile(x,483,230,61,LIME if pressed else INK,tone,2,13)
		word(x+115,513,["LB  =  X","RB  =  A"][j] if pad.bumpers else ["X","A"][j],28,INK if pressed else PAPER,210,true)
	word(889,577,"Original face buttons always work.",19+big,LILAC,500)
	var pair="LB / RB" if game.host>=0 else ("[ / ]" if game.host==-1 else "Q / E")
	prompts([[pair,"Seat"],["D","Left / right"],["Y","Extra buttons"],["X","Reset"],["B","Save"]])

func settings_view():
	header("Settings","SAVED ON THIS DEVICE")
	tile(142,111,996,512,PANEL,LINE,3,25,7)
	for i in game.SETTINGS.size():
		var y=120+i*55
		var val=p.settings[game.SETTINGS[i]]
		var c=LIME if i==game.cursor else LILAC
		tile(163,y,954,50,INK,c if game.cursor==i else PANEL,3)
		word(193,y+25,game.LABELS[i],24+big,c,310,false,0,1)
		if i<4:
			for j in 10:
				tile(585+39*j,y+14,33,22,c if j<val else PANEL,Color.TRANSPARENT,0,5)
		var label=("%d%%"%(val*10)) if i<4 else ("ON" if val else "OFF")
		if game.SETTINGS[i]=="pack":
			label=["FOLEY","ARCADE"][val]
		word(1033,y+25,label,25+big,c,159,true)
	prompts([["D","Move / adjust"],["Y","Controller lab"],["B","Save and back"]])
func center_menu():
	var pause=game.page=="pause"
	if pause:
		draw_rect(Rect2(-1280,-720,3840,2160),Color("08061dba"))
	tile(329,115,622,480,AURA,LILAC,4,26,10)
	if pause:
		watt(438,177,88,true)
	word(640,177,"ON BREAK" if pause else "CLOCK OUT?",57,LIME,550,true)
	if pause:
		for i in (5 if game.training else 4):
			var c=LIME if game.cursor==i else LILAC
			tile(418,236+i*58,444,55,c if game.cursor==i else PANEL)
			word(640,263+i*58,["Resume","Restart round","Settings","Return to lobby","Finish practice"][i],24+big,INK if game.cursor==i else PAPER)
		if p.LOST in p.devices:
			word(640,537,game.reclaim_hint(),20+big,LIME,578)
			word(640,570,"Resume for CPU cover. You can rejoin later.",18+big,PAPER,562)
		else:
			word(640,544,device_key("Y")+"    /    Finish practice" if game.training else "The clock is stopped.",18+big,LILAC,565)
	else:
		word(640,332,"Quit Odd Shift?",30)
		word(640,398,"Your saved looks will be here next time.",19+big,LILAC,560)
	prompts([["A","Select" if pause else "Quit"],["B","Back"]])

func _draw():
	if not game or not p:
		return
	if game.page not in ["countdown","play","pause"]:
		backdrop()
	match game.page:
		"lobby","seats": lobby_view()
		"quick": quick_view()
		"creator": creator_view()
		"select": select_view()
		"guide": guide_view()
		"play","countdown": hud()
		"pause","quit": center_menu()
		"settings": settings_view()
		"pads": pads_view()
		"report": report_view()
		"final": final_view()
	entrance()
	if game.notify_time>0 and not (game.page=="pause" and p.LOST in p.devices and game.message==game.reclaim_hint()):
		tile(205,591,870,51,INK,LIME,3)
		word(640,616,game.message,20+big,LIME,838)
