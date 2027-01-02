extends RefCounted
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## QA-only, present only in isolated T7 test project. The ordinary World path
## does not load any experimental data without --tomsk-t7-patch.
var faces:Dictionary={}
var refs:Dictionary={}
const BIN:float=8.0
const FINE:float=2.0
var refs_fine:Dictionary={}
var visual_faces:Dictionary={}
var fast_index:=false
var lazy_index:=false
var index_order:Array[int]=[]
var index_build_us:Array[int]=[]
func load_patch()->void:
	if not RuntimeFlags.args().has("--tomsk-t7-patch"):return
	fast_index=RuntimeFlags.args().has("--tomsk-t7-fast-index")
	lazy_index=RuntimeFlags.args().has("--tomsk-t7-lazy-index")
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7TerrainDistrictOpt.json" if RuntimeFlags.args().has("--tomsk-t7-district-opt") else "res://game/world/tomsk/TomskT7TerrainDistrictR075.json" if RuntimeFlags.args().has("--tomsk-t7-district-r075") else "res://game/world/tomsk/TomskT7TerrainDistrict.json" if RuntimeFlags.args().has("--tomsk-t7-district") else "res://game/world/tomsk/TomskT7TerrainCoreCompact.json" if RuntimeFlags.args().has("--tomsk-t7-core-compact") else "res://game/world/tomsk/TomskT7TerrainCompact.json" if RuntimeFlags.args().has("--tomsk-t7-compact") else ("res://game/world/tomsk/TomskT7TerrainExpanded.json" if RuntimeFlags.args().has("--tomsk-t7-expanded") else ("res://game/world/tomsk/TomskT7TerrainLocal.json" if RuntimeFlags.args().has("--tomsk-t7-local") else ("res://game/world/tomsk/TomskT7TerrainHalf.json" if RuntimeFlags.args().has("--tomsk-t7-half") else "res://game/world/tomsk/TomskT7Terrain.json")))))
	assert(data is Dictionary and data.size()==(7 if RuntimeFlags.args().has("--tomsk-t7-district") else 2))
	for key:String in data:
		var id:=int(key)
		var count:=int(data[key].count)
		var bytes:=Marshalls.base64_to_raw(str(data[key].blob)).decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array()
		assert(bytes.size()==count*3 and count%3==0)
		var points:=PackedVector3Array()
		points.resize(count)
		for j in count:points[j]=Vector3(bytes[j*3],bytes[j*3+1],bytes[j*3+2])
		faces[id]=points
		if not lazy_index:_build_index(id)
	if RuntimeFlags.args().has("--tomsk-t7-visual-compact") and DisplayServer.get_name()!="headless":
		var vis:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7TerrainDistrictOptVisual.json" if RuntimeFlags.args().has("--tomsk-t7-district-opt") else "res://game/world/tomsk/TomskT7TerrainDistrictR075Visual.json" if RuntimeFlags.args().has("--tomsk-t7-district-r075") else "res://game/world/tomsk/TomskT7TerrainDistrictVisual.json" if RuntimeFlags.args().has("--tomsk-t7-district") else "res://game/world/tomsk/TomskT7TerrainCompact.json"))
		assert(vis is Dictionary and vis.size()==data.size())
		for key:String in vis:
			var count:=int(vis[key].count)
			var bytes:=Marshalls.base64_to_raw(str(vis[key].blob)).decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array()
			assert(bytes.size()==count*3 and count%3==0)
			var points:=PackedVector3Array();points.resize(count)
			for j in count:points[j]=Vector3(bytes[j*3],bytes[j*3+1],bytes[j*3+2])
			visual_faces[int(key)]=points
func _build_index(id:int)->void:
	var start:=Time.get_ticks_usec()
	var points:PackedVector3Array=faces[id]
	var spatial:Dictionary={}
	var fine:Dictionary={}
	for j in range(0,points.size(),3):
		var a:=Vector2(points[j].x,points[j].z)
		var b:=Vector2(points[j+1].x,points[j+1].z)
		var c:=Vector2(points[j+2].x,points[j+2].z)
		var low:=a.min(b).min(c)
		var high:=a.max(b).max(c)
		var small:bool=fast_index and maxf(high.x-low.x,high.y-low.y)<=BIN
		var step:float=FINE if small else BIN
		var bucket:Dictionary=fine if small else spatial
		var lo:=Vector2i((low/step).floor())
		var hi:=Vector2i((high/step).floor())
		for z in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				var bin:=Vector2i(x,z)
				if not bucket.has(bin):bucket[bin]=[]
				bucket[bin].append(j)
	refs[id]=spatial
	refs_fine[id]=fine
	index_build_us.append(Time.get_ticks_usec()-start)
func warm_sector(id:int)->void:
	if not faces.has(id) or not lazy_index:return
	if not refs.has(id):_build_index(id)
	index_order.erase(id);index_order.append(id)
	var limit:=3 if OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget") else 6
	while index_order.size()>limit:
		var old:int=index_order.pop_front();refs.erase(old);refs_fine.erase(old)
func height_at(id:int,p:Vector3)->float:
	if lazy_index:warm_sector(id)
	var f:PackedVector3Array=faces[id]
	var spatial:Dictionary=refs[id]
	var bin:=Vector2i((Vector2(p.x,p.z)/BIN).floor())
	if fast_index:
		var fine:Dictionary=refs_fine[id]
		var h:float=_query(f,fine.get(Vector2i((Vector2(p.x,p.z)/FINE).floor()),[]),p)
		if is_finite(h):return h
	return _query(f,spatial.get(bin,[]),p)
func _query(f:PackedVector3Array,candidates:Array,p:Vector3)->float:
	for j:int in candidates:
		var a:=f[j];var b:=f[j+1];var c:=f[j+2]
		# Scalar float arithmetic avoids independent short-vector truncation.
		var ux:float=float(b.x)-float(a.x);var uz:float=float(b.z)-float(a.z)
		var vx:float=float(c.x)-float(a.x);var vz:float=float(c.z)-float(a.z)
		var wx:float=float(p.x)-float(a.x);var wz:float=float(p.z)-float(a.z)
		var den:=ux*vz-uz*vx
		if absf(den)<1e-12:continue
		var s:float=(wx*vz-wz*vx)/den;var t:float=(ux*wz-uz*wx)/den
		if s>=-0.00001 and t>=-0.00001 and s+t<=1.00001:return float(a.y)+s*(float(b.y)-float(a.y))+t*(float(c.y)-float(a.y))
	return NAN

