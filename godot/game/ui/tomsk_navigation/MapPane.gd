extends Control
const Style = preload("res://game/ui/shell/BreakoutStyle.gd")
const Atlas = preload("res://game/ui/tomsk_navigation/Atlas.gd")
const COL := [Color("#afa18f"),Color("#827665"),Color("#484238"),Color("#201e19"),Color("#141310")]
var ground:=Sprite2D.new()
const ROAD_W := [1.0,2.4,4.,6.,8.]
var db:Atlas
var detailed:Texture2D
var overview:Texture2D
var map_center:=Vector2.ZERO
var subject:=Vector2.ZERO
var direction:=Vector2.UP
var mpp:=2.
var turn:=0.
var small:=false
var destination:=Vector2.INF
const TARGET:=Color("#ff531e")
var follow:=true
var current_id:=0
var last_us:=0
var peak_us:=0
var scale_m:=0.
var scale_px:=0.
var _face:Font
var _live := {}
var _stamp := Vector2(INF,INF)
var _cache_radius := 0.
var _used: Array[Rect2]=[]
var _names:Dictionary={}
func _ready() -> void:
	mouse_filter=MOUSE_FILTER_IGNORE
	clip_contents=true
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_face=Style.font()
	ground.show_behind_parent=true
	var ink:=ShaderMaterial.new()
	ink.shader=preload("res://game/ui/tomsk_navigation/MapPrint.gdshader")
	ground.material=ink
	add_child(ground)
func to_screen(p:Vector2)->Vector2:
	return (p-map_center).rotated(turn)/mpp+size*.5
func to_world(pos:Vector2)->Vector2:
	return map_center+((pos-size*.5)*mpp).rotated(-turn)
func set_zoom(value:float, at:Vector2)->void:
	var old:=to_world(at)
	mpp=clampf(value,.24,maxf(28.,maxf(Atlas.DIM.x/maxf(1.,size.x),Atlas.DIM.y/maxf(1.,size.y))*1.12))
	map_center=limit_center(map_center+old-to_world(at))
	queue_redraw()
func limit_center(value:Vector2)->Vector2:
	var half:=Atlas.DIM*.5
	var slack:Vector2=(half-size*mpp*.5).max(Vector2.ZERO)
	return value.clamp(-slack,slack)
func reset_position()->void:
	map_center=limit_center(subject)
	follow=true
	queue_redraw()
func _draw() -> void:
	var begin:=Time.get_ticks_usec()
	if not db or not db.loaded or not overview or size.x<=0:return
	var vec:=size*mpp
	var local:=maxf(vec.x,vec.y)<1650.
	var district:=not local and not small and mpp<=7.5 and db.district_offsets.size()>0
	var xf:=Transform2D(turn,Vector2.ONE/mpp,0.,size*.5-map_center.rotated(turn)/mpp)
	draw_set_transform_matrix(xf)
	ground.texture=detailed if local or district else overview
	ground.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ground.rotation=turn
	ground.position=xf.origin
	ground.scale=Atlas.DIM/ground.texture.get_size()/mpp
	if district:
		# No game-thread tessellation or per-edge read during district panning.
		var bounds:=Rect2(map_center-vec*.5,vec)
		var lower:=db.key(bounds.position)
		var upper:=db.key(bounds.end)
		for y in range(lower.y,upper.y+1):
			for x in range(lower.x,upper.x+1):
				var layers:=db.batches(y*40+x)
				for k in range(1,layers.size()):
					if not layers[k].is_empty():
						draw_multiline(layers[k],COL[k],maxf(.75,ROAD_W[k]/mpp)*mpp,true)
	var candidates:Array=[]
	if local:
		var cover:=vec.length()*.5
		if _stamp.distance_to(map_center)+cover>_cache_radius or _cache_radius>cover*2.+130.:
			_stamp=map_center
			_cache_radius=cover+65.
			_live.clear()
			for row in db.rows_in(Rect2(_stamp-Vector2.ONE*_cache_radius,Vector2.ONE*_cache_radius*2.)):
				var rank:int=row[2]
				if not _live.has(rank):_live[rank]=[]
				_live[rank].append(row)
		var cs:=absf(cos(turn))
		var sn:=absf(sin(turn))
		var extent:=Vector2(vec.x*cs+vec.y*sn,vec.x*sn+vec.y*cs)
		var visible_area:=Rect2(map_center-extent*.5,extent).grow(6.*mpp)
		for rank in range(5):
			for row in _live.get(rank,[]):
				if not visible_area.intersects(row[5]):continue
				var pts:PackedVector2Array=row[3]
				var width:=clampf(ROAD_W[rank]/mpp,.72,9.)*mpp
				draw_polyline(pts,COL[rank],width,true)
				if row[1]>0 and rank>=1:
					candidates.append([pts[pts.size()>>1],int(row[1]),rank])
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_used.clear()
	_names.clear()
	_used.append(Rect2(to_screen(subject)-Vector2(12,15),Vector2(24,30)))
	var np:=Vector2(21,23)
	if destination.is_finite() and _marker_position().distance_to(np)<29:
		np.x=84
	_used.append(Rect2(np-Vector2.ONE*17,Vector2.ONE*34))
	_used.append(Rect2(Vector2(0,size.y-28),Vector2(140,28)))
	if destination.is_finite():
		_draw_destination()
	if not small and not follow:
		var center:=size*.5
		_used.append(Rect2(center-Vector2.ONE*11,Vector2.ONE*22))
		for axis in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			draw_line(center+axis*4,center+axis*11,Color.BLACK,4,true)
			draw_line(center+axis*4,center+axis*11,Color.WHITE,2,true)
	if not local:
		var max_count:=4 if small else (13 if mpp>12. else 21)
		for row in db.labels:
			if _names.size()>=max_count: break
			if row[2]<(3 if mpp>8. else 2):continue
			_label(Vector2(row[0],row[1]),int(row[3]))
	else:
		for j in range(candidates.size()-1,-1,-1):
			if _names.size()>=(3 if small else 20):break
			_label(candidates[j][0],candidates[j][1])
	var pin:=to_screen(subject)
	if Rect2(Vector2.ZERO,size).grow(-3).has_point(pin):
		var head:=direction.rotated(turn).normalized()
		var right:=head.orthogonal()
		var r:=10. if small else 14.
		draw_circle(pin,r+4.,Color("#161511c7"),true,-1.,true)
		var points:=PackedVector2Array([pin+head*r*1.35,pin-head*r*.8+right*r*.78,pin-head*r*.43,pin-head*r*.8-right*r*.78])
		draw_colored_polygon(points,Color("#ff4815"))
		points.append(points[0])
		draw_polyline(points,Color("#fff0df"),1.7,true)
	var north:=Vector2.UP.rotated(turn)
	draw_circle(np,15,Color("#171714d9"),true,-1.,true)
	draw_line(np-north*7.,np+north*8.,Color("#f8ead8"),1.4,true)
	draw_colored_polygon(PackedVector2Array([np+north*11.,np+north*2.+north.orthogonal()*3.,np+north*2.-north.orthogonal()*3.]),Color("#ff8055"))
	var unit:=pow(10.,floor(log(maxf(15.,minf(size.x*.26,110.)*mpp))/log(10.)))
	if unit*5./mpp<=minf(size.x*.31,110.):unit*=5.
	elif unit*2./mpp<=minf(size.x*.31,110.):unit*=2.
	var ux:=unit/mpp
	scale_m=unit
	scale_px=ux
	var a:=Vector2(11,size.y-11)
	var st:=("%.1f км"%(unit/1000.)).replace(".0 "," ") if unit>=1000. else "%d м"%roundi(unit)
	draw_rect(Rect2(a-Vector2(5,21),Vector2(maxf(ux+10,52),27)),Color("#141310ed"))
	_caption(a+Vector2(1,-5),st,11)
	draw_line(a,a+Vector2(ux,0),Color("#fff0df"),2.,true)
	draw_line(a-Vector2(0,4),a,Color.WHITE,1.3,true)
	draw_line(a+Vector2(ux,-4),a+Vector2(ux,0),Color.WHITE,1.3,true)
	last_us=Time.get_ticks_usec()-begin
	peak_us=maxi(peak_us,last_us)
func _marker_position()->Vector2:
	var center:=size*.5
	var delta:=to_screen(destination)-center
	var bounds:=(center-Vector2.ONE*15).max(Vector2.ONE)
	var ratio:=maxf(absf(delta.x)/bounds.x,absf(delta.y)/bounds.y)
	return center+delta/maxf(1.,ratio)

func _draw_destination()->void:
	var at:=_marker_position()
	var delta:=to_screen(destination)-size*.5
	_used.append(Rect2(at-Vector2.ONE*13,Vector2.ONE*26))
	if at.distance_to(to_screen(subject))<16:
		draw_circle(to_screen(subject),17 if small else 21,TARGET,false,2,true)
	elif not at.is_equal_approx(to_screen(destination)):
		draw_circle(at,12,Color("#151512"),true,-1,true)
		var f:=delta.normalized()
		var side:=f.orthogonal()
		draw_colored_polygon(PackedVector2Array([at+f*10,at-f*6+side*7,at-f*6-side*7]),TARGET)
	else:
		draw_circle(at,12,Color("#151512"),true,-1,true)
		draw_circle(at,8,TARGET,false,3,true)
		draw_circle(at,3,TARGET,true,-1,true)
	var meters:=subject.distance_to(destination)
	var caption:="%.1f км"%(meters/1000.) if meters>=1000 else "%d м"%roundi(meters)
	if not small:caption="По прямой  ·  "+caption
	var width:=_face.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+16.
	var box:=Rect2(Vector2(size.x-width-5,5),Vector2(width,24))
	if box.grow(13).has_point(at):box.position.y=size.y-29
	_used.append(box)
	draw_rect(box,Color("#151512ed"))
	draw_rect(Rect2(box.position,Vector2(3,24)),TARGET)
	_caption(box.position+Vector2(9,17),caption.replace(".",","),14)

func _label(pos:Vector2,id:int)->void:
	if _names.has(id):return
	var p:=to_screen(pos)
	var s:=String(db.names[id])
	var sz:=12 if small else 15
	var w:=_face.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	if small and w>size.x*.82:return
	var box:=Rect2(p-Vector2(w*.5+4,sz*.55+3),Vector2(w+8,sz+6))
	if not Rect2(Vector2(4,4),size-Vector2(8,8)).encloses(box):return
	for used in _used:
		if used.grow(3).intersects(box):return
	_used.append(box)
	_names[id]=true
	var baseline:=Vector2(p.x-w*.5,p.y+sz*.35)
	draw_string_outline(_face,baseline,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,5,Color("#fff0df"))
	draw_string(_face,baseline,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,Color("#141310"))
func _caption(pos:Vector2,s:String,sz:int)->void:
	draw_string_outline(_face,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,4,Color("#191813"))
	draw_string(_face,pos,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,Color("#fff0df"))

