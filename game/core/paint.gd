extends Node2D
# Center-based typography. UI at 1280 × 720, with additional letter room on Deck.
const FONT = preload("res://assets/ui.ttf")
const DISPLAY = preload("res://assets/title.ttf")
const INK = Color("110f22")
const LIME = Color("c5fc53")
const LILAC = Color("bfabff")
const PAPER = Color("faf7ff")
const HUES = ["c687ff", "48efab", "ffda45", "ff6775", "66d7ff", "ff9844", "ff89d8", "99a5ff"]

# Reuse identical panel geometry. The cap also covers animated colors.
var _tiles:Dictionary={}
static func hue(i:int) -> Color:
	return Color(HUES[i % 8])

func word(x:float,y:float,s:String,pt:int,c:Color=PAPER,width:float=0,display:bool=false,outline:int=0,align:int=0):
	var font = DISPLAY if display else FONT
	var f := pt
	var w:float = font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,f).x
	while width>0 and w>width and f>10:
		f-=1
		w=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,f).x
	var pos = Vector2(x-w*(1.0-align)/2,y+(font.get_ascent(f)-font.get_descent(f))*0.5).round()
	if outline>0:
		draw_string_outline(font,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,f,outline,INK)
	draw_string(font,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,f,c)

# Shared white coverage masks preserve rounded corners, borders and the
# offset shadow. The legacy vector path remains for translucent outlined fills.
# One scalable texture patch replaces hundreds of triangles per StyleBoxFlat.
static var caps:Dictionary={}
static func build_cap(radius:int,soft:bool)->Texture2D:
	var side=radius*2+4
	var im=Image.create(side,side,false,Image.FORMAT_RGBA8)
	im.fill(Color.WHITE)
	var t=1.5 if soft else .55
	for x in radius+2:
		for y in radius+2:
			var d=Vector2(maxf(0,radius+.5-x),maxf(0,radius+.5-y)).length()
			var a=smoothstep(-t,t,radius-d)
			var ink=Color(1,1,1,a)
			im.set_pixel(x,y,ink)
			im.set_pixel(side-1-x,y,ink)
			im.set_pixel(x,side-1-y,ink)
			im.set_pixel(side-1-x,side-1-y,ink)
	return ImageTexture.create_from_image(im)

func panel(rect:Rect2,fill:Color,radius:int,soft:bool=false):
	var radius_px=mini(radius,floori(minf(rect.size.x,rect.size.y)*.5))
	if radius_px<=0:
		draw_rect(rect,fill)
		return
	var k=-radius_px if soft else radius_px
	if not caps.has(k):
		caps[k]=build_cap(radius_px,soft)
	var tex:Texture2D=caps[k]
	var m=Vector2.ONE*(radius_px+1)
	RenderingServer.canvas_item_add_nine_patch(get_canvas_item(),rect.grow(1),Rect2(Vector2.ZERO,tex.get_size()),tex.get_rid(),m,m,RenderingServer.NINE_PATCH_STRETCH,RenderingServer.NINE_PATCH_STRETCH,true,fill)

func tile(x:float,y:float,w:float,h:float,fill:Color,border:Color=Color.TRANSPARENT,stroke:int=0,r:int=16,shadow:int=0):
	if r<=42 and (stroke==0 or (border.a==1.0 and fill.a==1.0 and minf(w,h)>stroke*2)):
		if shadow>0:
			panel(Rect2(x,y+shadow,w,h),Color("090718ba"),r,true)
		if stroke>0:
			panel(Rect2(x,y,w,h),border,r)
		panel(Rect2(x+stroke,y+stroke,w-stroke*2,h-stroke*2),fill,r-stroke)
		return
	var key=Vector4i(fill.to_rgba32(),border.to_rgba32(),stroke,r+shadow*256)
	var b:StyleBoxFlat=_tiles.get(key)
	if b:
		draw_style_box(b,Rect2(x,y,w,h))
		return
	if _tiles.size()>=320:
		_tiles.clear()
	b=StyleBoxFlat.new()
	_tiles[key]=b
	b.bg_color=fill
	b.set_corner_radius_all(r)
	b.set_border_width_all(stroke)
	b.border_color=border
	if shadow>0:
		b.shadow_color=Color("090718ba")
		b.shadow_offset=Vector2(0,shadow)
		b.shadow_size=1
	draw_style_box(b,Rect2(x,y,w,h))

func poly(points:Array,c:Color):
	var p := PackedVector2Array()
	for i in range(0,points.size(),2):
		p.append(Vector2(points[i],points[i+1]))
	draw_colored_polygon(p,c)

func twinkle(p:Vector2,r:float,c:Color):
	if r < 0.8:
		return
	var s:=PackedVector2Array()
	for k in 8:
		s.append(p+Vector2.RIGHT.rotated(k*PI/4)*r*(0.34 if k%2 else 1.0))
	draw_colored_polygon(s,c)
