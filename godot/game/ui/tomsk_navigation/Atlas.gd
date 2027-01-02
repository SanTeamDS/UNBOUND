extends RefCounted
## Atlas index: signed game X / Z in metres; the screen north is game -Z.
const DIM := Vector2(19827.137455,21293.931121)
const GRID := Vector2i(40,43)
const PATH := "res://game/ui/tomsk_navigation/Streets.t21"
var stream: FileAccess
var district_file: FileAccess
var district_offsets:=PackedInt32Array()
var district_cache:={}
var district_order:Array[int]=[]
var names: Array = []
var labels: Array = []
var offsets := PackedInt32Array()
var cache := {}
var order: Array[int] = []
var max_reads_us := 0
var loaded := false

func start() -> bool:
	if loaded: return true
	stream = FileAccess.open(PATH,FileAccess.READ)
	if not stream or stream.get_buffer(4).get_string_from_ascii() != "T21M" or stream.get_32()!=1: return false
	var count := stream.get_32()
	if count<2 or count>4000000: return false
	var index = JSON.parse_string(stream.get_buffer(count).get_string_from_utf8())
	if not index is Dictionary: return false
	names = index.names
	labels = index.labels
	offsets = stream.get_buffer((GRID.x*GRID.y+1)*4).to_int32_array()
	loaded = offsets.size()==GRID.x*GRID.y+1 and offsets[-1]==stream.get_length() and names.size()>1
	district_file=FileAccess.open("res://game/ui/tomsk_navigation/District.t21",FileAccess.READ)
	if district_file and district_file.get_buffer(4).get_string_from_ascii()=="T21L" and district_file.get_32()==1:
		district_offsets=district_file.get_buffer((GRID.x*GRID.y+1)*4).to_int32_array()
	return loaded

func batches(cell:int)->Array:
	if district_cache.has(cell):return district_cache[cell]
	if district_offsets.size()!=GRID.x*GRID.y+1:return []
	district_file.seek(district_offsets[cell])
	var batches0:Array=[]
	for i in 5:
		var length:=district_file.get_32()
		batches0.append(district_file.get_buffer(length).to_vector2_array() if length>0 else PackedVector2Array())
	if district_order.size()>=256:district_cache.erase(district_order.pop_front())
	district_order.append(cell)
	district_cache[cell]=batches0
	return batches0

func key(p: Vector2) -> Vector2i:
	return Vector2i(((p+DIM*.5)/500.).floor()).clampi(0,10000).min(GRID-Vector2i.ONE)

func tile(k: int) -> Array:
	if cache.has(k): return cache[k]
	var now := Time.get_ticks_usec()
	stream.seek(offsets[k])
	var bytes := stream.get_buffer(offsets[k+1]-offsets[k])
	var a: Array = []
	var at := 2
	for i in bytes.decode_u16(0):
		var id := bytes.decode_u32(at)
		var nid := bytes.decode_u16(at+4)
		var rank := bytes.decode_u8(at+6)
		var n := bytes.decode_u16(at+7)
		var points := PackedVector2Array()
		var yy := PackedFloat32Array()
		points.resize(n)
		yy.resize(n)
		at+=9
		for j in n:
			points[j] = Vector2(bytes.decode_float(at), bytes.decode_float(at+4))
			yy[j] = bytes.decode_s16(at+8)*.1
			at+=10
		var bounds:=Rect2(points[0],Vector2.ZERO)
		for pt in points:bounds=bounds.expand(pt)
		a.append([id,nid,rank,points,yy,bounds.grow(.5)])
	if order.size()>=48: cache.erase(order.pop_front())
	cache[k]=a
	order.append(k)
	max_reads_us=maxi(max_reads_us,Time.get_ticks_usec()-now)
	return a

func rows_in(area: Rect2) -> Array:
	if not loaded or not Rect2(-DIM*.5,DIM).intersects(area): return []
	var lo:=key(area.position)
	var hi:=key(area.end)
	var seen:={}
	var rows:Array=[]
	for z in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			for row in tile(z*GRID.x+x):
				if not seen.has(row[0]):
					seen[row[0]]=true
					rows.append(row)
	return rows

func pick(at:Vector3, heading:Vector2, current:int) -> int:
	var q:=Vector2(at.x,at.z)
	var score:=INF
	var found:=0
	var unnamed:=INF
	for row in rows_in(Rect2(q-Vector2(29,29),Vector2(58,58))):
		var pts:PackedVector2Array=row[3]
		var heights:PackedFloat32Array=row[4]
		for i in range(1,pts.size()):
			var ab:=pts[i]-pts[i-1]
			var t:=clampf((q-pts[i-1]).dot(ab)/maxf(.001,ab.length_squared()),0.,1.)
			var dist:=q.distance_to(pts[i-1]+ab*t)
			var rank:int=row[2]
			if dist > [7.,13.,17.,22.,27.][rank]: continue
			var h:=lerpf(heights[i-1],heights[i],t)
			var penalty:=clampf(absf(at.y-h)-5.,0.,12.)*.65 if h> -3000. else 0.
			var this_score:=dist + penalty + 3.8*(1.-absf(heading.dot(ab.normalized())))
			if row[1]==0:
				if rank>=1:unnamed=minf(unnamed,this_score)
				continue
			if row[1]==current: this_score-=2.2
			if this_score<score:
				score=this_score
				found=row[1]
	if unnamed+5.<score:return 0
	return found

