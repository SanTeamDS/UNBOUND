extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## T4: local offline sector reader. One owner mesh and at most one body per
## sector, no building-per-node explosion; wheel support bit 32 is never set.
## Read only the header/CSR index; sector bytes are read on demand from one
## exported binary pack. Near collision precedes unloading old support.
const PACK := "res://game/world/tomsk/TomskBuildings.t4b"
const GRID_X := 40
const GRID_Z := 43
const COUNT := GRID_X * GRID_Z
const DIM := Vector2(19827.137455,21293.931121)
const CELL := 500.0
const STATIC_LAYER := 1
const VIS_PC := 2
const VIS_MOBILE := 1
const COLLISION_RADIUS := 1
const CACHE_PC := 24
const CACHE_MOBILE := 10
const CACHE_BYTES_PC := 8 * 1024 * 1024
const CACHE_BYTES_MOBILE := 3 * 1024 * 1024
var _source:FileAccess
var _t12_skin:RefCounted
var _t14_detail:RefCounted
var _header_ok := false
var _draw := false
var _mobile := false
var _offset:PackedInt64Array
var _sizes:PackedInt32Array
var _raw_sizes:PackedInt32Array
var _triangles:PackedInt32Array
var _vertices:PackedInt32Array
var _ref_offsets:PackedInt32Array
var _refs:PackedInt32Array
var _entries:Dictionary = {}
var _visual:Dictionary = {}
var _collision:Dictionary = {}
var _idle:Array[int] = []
var _warm_shapes:Array[int] = []
var _desired_visual:Dictionary = {}
var _pending:Array[int] = []
var _prefetch:Array[int] = []
var _prediction:Array[Vector2i] = []
var _prefetched_shapes:=0
var _pair:Array[Vector2i] = []
var _overview := false
var _material:StandardMaterial3D
var _facade_data:Dictionary={}
var _facade_material:ShaderMaterial
var _urban:=RuntimeFlags.args().has("--tomsk-t7-urban-height")
var _urban_roofs:=RuntimeFlags.args().has("--tomsk-t7-urban-height") and RuntimeFlags.args().has("--tomsk-t7-urban-roofs")
var _urban_facade_next:=RuntimeFlags.args().has("--tomsk-t7-urban-facade-next")
var _loaded_bytes_total := 0
var _reads := 0
var _shape_builds := 0
var _mesh_builds := 0
var _cache_hits := 0
var _errors := 0

func _ready() -> void:
	name="TomskBuildings"
	_mobile=(OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget"))
	_draw=DisplayServer.get_name()!="headless"
	_material=StandardMaterial3D.new()
	_material.albedo_color=Color("#dedbd0")
	_material.roughness=1.0
	if _urban_roofs and RuntimeFlags.args().has("--tomsk-t12-buildings"):
		var skin=preload("res://game/world/tomsk/TomskT12BuildingSkins.gd").new()
		if skin.open_sidecar(): _t12_skin=skin
		else: push_error("Tomsk T12 visual attribute pack rejected, using base buildings")
	if _t12_skin!=null and RuntimeFlags.args().has("--tomsk-t14-buildings"):
		var detail=preload("res://game/world/tomsk/TomskT14BuildingDetail.gd").new()
		if detail.open_detail(): _t14_detail=detail
		else: push_error("Tomsk T14 details unavailable; retaining T12")
	if _t12_skin==null and _draw and _urban and RuntimeFlags.args().has("--tomsk-t7-urban-facades"):
		var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(("res://game/world/tomsk/TomskT7FacadesRoofNextUV.json" if _urban_roofs else "res://game/world/tomsk/TomskT7FacadesNextUV.json") if _urban_facade_next else "res://game/world/tomsk/TomskT7FacadesRoof.json" if _urban_roofs else "res://game/world/tomsk/TomskT7Facades.json"));assert(data is Dictionary)
		for k:String in data:_facade_data[int(k)]=data[k]
		_facade_material=ShaderMaterial.new();_facade_material.shader=preload("res://game/world/tomsk/TomskT7UrbanFacadeNext.gdshader") if _urban_facade_next else preload("res://game/world/tomsk/TomskT7UrbanFacade.gdshader")
	_header_ok=_open_pack()
	set_process(_draw and _header_ok)

func _open_pack() -> bool:
	_source=FileAccess.open("res://game/world/tomsk/TomskT7BuildingsUrbanRoof.t4b" if _urban_roofs else "res://game/world/tomsk/TomskT7BuildingsUrban.t4b" if _urban else "res://game/world/tomsk/TomskT7BuildingsSupplement.t4b" if RuntimeFlags.args().has("--tomsk-t7-extra-building") else PACK,FileAccess.READ)
	if _source==null:
		push_error("Tomsk T4 data pack missing: "+PACK);_errors+=1;return false
	if _source.get_length()<32 or _source.get_buffer(4).get_string_from_ascii()!="T4B1":
		push_error("Tomsk T4 bad pack magic");_errors+=1;return false
	var version:=_source.get_32()
	var x:=_source.get_32()
	var z:=_source.get_32()
	var n:=_source.get_32()
	var nr:=_source.get_32()
	var desc:=_source.get_32()
	var payload:=_source.get_32()
	if version!=1 or x!=GRID_X or z!=GRID_Z or n!=COUNT or desc!=24 or nr>COUNT*24 or payload!=32+24*COUNT+4*(COUNT+1+nr) or payload>_source.get_length():
		push_error("Tomsk T4 invalid header/index");_errors+=1;return false
	_offset.resize(COUNT);_sizes.resize(COUNT);_raw_sizes.resize(COUNT);_triangles.resize(COUNT);_vertices.resize(COUNT)
	for id in COUNT:
		_offset[id]=_source.get_64()
		_sizes[id]=_source.get_32()
		_raw_sizes[id]=_source.get_32()
		_triangles[id]=_source.get_32()
		_vertices[id]=_source.get_32()
		if _sizes[id]>0 and (_offset[id]<payload or _offset[id]+_sizes[id]>_source.get_length() or _raw_sizes[id]<32 or _raw_sizes[id]>8*1024*1024):
			push_error("Tomsk T4 bad owner range %s"%id);_errors+=1;return false
	_ref_offsets=_source.get_buffer(4*(COUNT+1)).to_int32_array()
	_refs=_source.get_buffer(4*nr).to_int32_array()
	if _ref_offsets.size()!=COUNT+1 or _refs.size()!=nr or _ref_offsets[0]!=0 or _ref_offsets[-1]!=nr:
		push_error("Tomsk T4 truncated CSR");_errors+=1;return false
	for i in COUNT:
		if _ref_offsets[i]>_ref_offsets[i+1]:_errors+=1;return false
	for id in _refs:
		if id<0 or id>=COUNT or _sizes[id]==0:_errors+=1;return false
	return true

static func tile_at(point:Vector3)->Vector2i:
	return Vector2i(((Vector2(point.x,point.z)+DIM/2.0)/CELL).floor()).clamp(Vector2i.ZERO,Vector2i(GRID_X-1,GRID_Z-1))

func _origin(id:int)->Vector3:
	var x:=id%GRID_X
	@warning_ignore("integer_division")
	var z:=id/GRID_X
	return Vector3(x*CELL-DIM.x*.5,0,z*CELL-DIM.y*.5)

func _get_owners(centers:Array[Vector2i],radius:int)->Dictionary:
	var out:={}
	for center in centers:
		for z in range(maxi(0,center.y-radius),mini(GRID_Z,center.y+radius+1)):
			for x in range(maxi(0,center.x-radius),mini(GRID_X,center.x+radius+1)):
				var id:=z*GRID_X+x
				for at in range(_ref_offsets[id],_ref_offsets[id+1]):
					out[_refs[at]]=true
	return out

func _decode(id:int)->Dictionary:
	if not _header_ok or id<0 or id>=COUNT or _sizes[id]<=0:return {}
	_source.seek(_offset[id])
	var packed:=_source.get_buffer(_sizes[id])
	_reads+=1;_loaded_bytes_total+=packed.size()
	if packed.size()!=_sizes[id]:_errors+=1;return {}
	var raw:=packed.decompress_dynamic(_raw_sizes[id],FileAccess.COMPRESSION_GZIP)
	if raw.size()!=_raw_sizes[id] or raw.size()<32 or raw.slice(0,4).get_string_from_ascii()!="T4M1" or raw.decode_u32(4)!=1:
		push_error("Tomsk T4 sector decode %s"%id);_errors+=1;return {}
	var nv:=raw.decode_u32(8);var ni:=raw.decode_u32(12)
	if nv!=_vertices[id] or ni!=_triangles[id]*3 or ni%3!=0 or raw.size()!=32+nv*24+ni*4:
		push_error("Tomsk T4 sector size %s"%id);_errors+=1;return {}
	var p:=_origin(id)
	if absf(raw.decode_double(16)-p.x)>.01 or absf(raw.decode_double(24)-p.z)>.01:
		push_error("Tomsk T4 sector origin mismatch %s"%id);_errors+=1;return {}
	var xyz:=raw.slice(32,32+nv*12).to_float32_array()
	var nn:=raw.slice(32+nv*12,32+nv*24).to_float32_array()
	var inds:=raw.slice(32+nv*24).to_int32_array()
	var pts:=PackedVector3Array();var normals:=PackedVector3Array();pts.resize(nv);normals.resize(nv)
	for j in nv:
		pts[j]=Vector3(xyz[j*3],xyz[j*3+1],xyz[j*3+2])
		normals[j]=Vector3(nn[j*3],nn[j*3+1],nn[j*3+2])
	return {"pts":pts,"normals":normals,"indices":inds}

func _resource(id:int,want_mesh:bool,want_shape:bool)->Dictionary:
	var e:Dictionary=_entries.get(id,{})
	if _idle.has(id):_idle.erase(id);_cache_hits+=1
	if want_shape and _warm_shapes.has(id):_warm_shapes.erase(id);_cache_hits+=1
	var make_mesh:=want_mesh and not e.has("mesh")
	var make_shape:=want_shape and not e.has("shape")
	if make_mesh or make_shape:
		var dec:Dictionary={}
		# BuildingMesh is indexed; get_faces() expands clockwise faces directly.
		# If mesh already exists, making nearby collision from it avoids disk read.
		if make_mesh or (make_shape and not e.has("mesh")):
			dec=_decode(id)
			if dec.is_empty():return {}
		if make_mesh:
			var a:Array=[];a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX]=dec.pts;a[Mesh.ARRAY_NORMAL]=dec.normals;a[Mesh.ARRAY_INDEX]=dec.indices
			var facade:Dictionary=_facade_data.get(id,{})
			if not facade.is_empty():
				var nv:int=dec.pts.size();assert(int(facade.vertices)==nv)
				var raw:=Marshalls.base64_to_raw(str(facade.blob)).decompress(int(facade.raw_bytes),FileAccess.COMPRESSION_DEFLATE).to_float32_array()
				assert(raw.size()==nv*7)
				var uv:=PackedVector2Array();var uv2:=PackedVector2Array();var color:=PackedColorArray();uv.resize(nv);uv2.resize(nv);color.resize(nv)
				for j in nv:
					uv[j]=Vector2(raw[j*7],raw[j*7+1]);color[j]=Color(raw[j*7+2],raw[j*7+3],raw[j*7+4],1.0);uv2[j]=Vector2(raw[j*7+5],raw[j*7+6])
				a[Mesh.ARRAY_TEX_UV]=uv;a[Mesh.ARRAY_TEX_UV2]=uv2;a[Mesh.ARRAY_COLOR]=color
			var t12_applied:bool=(_t12_skin!=null and _t12_skin.call("apply",id,dec.pts.size(),a)==true)
			var t14_applied:bool=t12_applied and _t14_detail!=null and _t14_detail.call("apply",id,dec.pts.size(),a)==true
			var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
			mesh.surface_set_material(0,_t14_detail.get("material") if t14_applied else (_t12_skin.get("material") if t12_applied else (_facade_material if not facade.is_empty() else _material)));e["mesh"]=mesh;_mesh_builds+=1
		if make_shape:
			var faces:=PackedVector3Array()
			if e.has("mesh"):
				var m:ArrayMesh=e.mesh;faces=m.get_faces()
			else:
				var pos:PackedVector3Array=dec.pts;var inds:PackedInt32Array=dec.indices
				faces.resize(inds.size())
				for i in inds.size():faces[i]=pos[inds[i]]
			if faces.size()!=_triangles[id]*3:
				push_error("Tomsk T4 collider face count mismatch %s"%id);_errors+=1;return {}
			var shape:=ConcavePolygonShape3D.new();shape.set_faces(faces)
			e["shape"]=shape;_shape_builds+=1
		_entries[id]=e
	return e

func _ensure_visual(id:int)->bool:
	if not _draw:return true
	if _visual.has(id):return true
	var e:=_resource(id,true,false)
	if e.is_empty():return false
	var draw:=MeshInstance3D.new()
	draw.name="BuildingMesh_%04d"%id
	draw.position=_origin(id)
	draw.mesh=e.mesh
	add_child(draw);_visual[id]=draw
	if e.has("shape") and not _collision.has(id) and not _warm_shapes.has(id):_warm_shapes.append(id)
	return true

func _ensure_collision(id:int)->bool:
	if _collision.has(id):return true
	var e:=_resource(id,_draw,true)
	if e.is_empty():return false
	var body:=StaticBody3D.new()
	body.name="BuildingBody_%04d"%id
	body.position=_origin(id);body.collision_layer=STATIC_LAYER;body.collision_mask=0
	body.set_meta("tomsk_building_owner",id)
	var cs:=CollisionShape3D.new();cs.shape=e.shape
	body.add_child(cs);add_child(body);_collision[id]=body
	# A near collision must never appear before its visual counterpart.
	if _draw and not _ensure_visual(id):
		_remove_collision(id);return false
	return true

func _touch_idle(id:int)->void:
	if _entries.has(id) and not _visual.has(id) and not _collision.has(id) and not _idle.has(id):
		_warm_shapes.erase(id);_idle.append(id)

func _remove_collision(id:int)->void:
	if not _collision.has(id):return
	var n:StaticBody3D=_collision[id]
	# Detach synchronously; queued-free bodies outside tree cannot cause ghost walls.
	remove_child(n);n.queue_free();_collision.erase(id)
	if _visual.has(id) and not _warm_shapes.has(id):_warm_shapes.append(id)
	_touch_idle(id)

func _remove_visual(id:int)->void:
	if not _visual.has(id):return
	var n:MeshInstance3D=_visual[id]
	remove_child(n);n.queue_free();_visual.erase(id)
	_touch_idle(id)

func _idle_bytes()->int:
	var total:=0
	for id in _idle+_warm_shapes:
		if _entries.has(id):
			total+=_raw_sizes[id]
			if _t12_skin!=null and _entries[id].has("mesh"):total+=_vertices[id]*12
			if _t14_detail!=null and _entries[id].has("mesh"):total+=_vertices[id]*4
	return total

func _trim_idle()->void:
	var limit:=CACHE_MOBILE if _mobile else CACHE_PC
	var bytes:=CACHE_BYTES_MOBILE if _mobile else CACHE_BYTES_PC
	while _idle.size()+_warm_shapes.size()>limit or _idle_bytes()>bytes:
		if not _idle.is_empty():
			var id:int=_idle.pop_front()
			if not _visual.has(id) and not _collision.has(id):_entries.erase(id)
		elif not _warm_shapes.is_empty():
			var id:int=_warm_shapes.pop_front()
			if _entries.has(id) and not _collision.has(id):_entries[id].erase("shape")
		else:break

func prepare_focus(foot:Vector3,vehicle:Vector3)->void:
	if not _header_ok:return
	var centers:Array[Vector2i]=[tile_at(foot),tile_at(vehicle)]
	if centers==_pair:
		if _draw:_schedule_prefetch(foot,vehicle,centers)
		return
	_pair=centers
	var near:=_get_owners(centers,COLLISION_RADIUS)
	# Activate owners intersecting the two near windows before deactivating old ones.
	for id:int in near:
		if not _ensure_collision(id):_errors+=1
	for id:int in _collision.keys():
		if not near.has(id):_remove_collision(id)
	if _draw and not _overview:
		_desired_visual=_get_owners(centers,VIS_MOBILE if _mobile else VIS_PC)
		for id:int in near:_desired_visual[id]=true
		for id:int in _visual.keys():
			if not _desired_visual.has(id):_remove_visual(id)
		_pending.clear()
		for id:int in _desired_visual:
			if not _visual.has(id):_pending.append(id)
		# Near centers first, deterministic order on ties.
		_pending.sort_custom(func(a:int,b:int):return _distance_key(a,centers)<_distance_key(b,centers))
	# Budgeted warm collision shapes are reused across adjacent cell transitions.
	# They have no StaticBody3D while inactive and share the same count/byte cap.
	_trim_idle()
	if _draw:_schedule_prefetch(foot,vehicle,centers)

func _distance_key(id:int,cs:Array[Vector2i])->float:
	@warning_ignore("integer_division")
	var p:=Vector2i(id%GRID_X,id/GRID_X)
	var d:=100000.0
	for c in cs:d=minf(d,Vector2(p-c).length_squared())
	return d+float(id)/100000.0

func _schedule_prefetch(foot:Vector3,vehicle:Vector3,centers:Array[Vector2i])->void:
	# Predict the neighboring 500m cells only near an edge, no physical bodies
	# yet. A stationary/distant focus never starts world-sized prefetch.
	var future:Array[Vector2i]=[]
	var points:Array[Vector3]=[foot,vehicle]
	for i in 2:
		var loc:=Vector2(points[i].x,points[i].z)+DIM*.5-Vector2(centers[i])*CELL
		var dx:=(-1 if loc.x<120.0 else (1 if loc.x>380.0 else 0))
		var dz:=(-1 if loc.y<120.0 else (1 if loc.y>380.0 else 0))
		for q:Vector2i in [Vector2i(dx,0),Vector2i(0,dz),Vector2i(dx,dz)]:
			if q==Vector2i.ZERO:continue
			var nc:=centers[i]+q
			if nc.x>=0 and nc.x<GRID_X and nc.y>=0 and nc.y<GRID_Z and not future.has(nc):future.append(nc)
	if future==_prediction:return
	_prediction=future;_prefetch.clear()
	var upcoming:=_get_owners(future,COLLISION_RADIUS)
	for id:int in upcoming:
		if _collision.has(id) or (_entries.has(id) and _entries[id].has("shape")):continue
		_prefetch.append(id)
	_prefetch.sort_custom(func(a:int,b:int):return _distance_key(a,centers)<_distance_key(b,centers))
	# Avoid churn if two separated foci predict unusually many owners.
	var cap:=CACHE_MOBILE if _mobile else CACHE_PC
	if _prefetch.size()>cap:_prefetch.resize(cap)

func _process(_dt:float)->void:
	if _overview:return
	var start:=Time.get_ticks_usec()
	var budget:=1 if _mobile else 2
	for i in budget:
		if _pending.is_empty():break
		if i>0 and Time.get_ticks_usec()-start>3000:break
		var id:int=_pending.pop_front()
		if _desired_visual.has(id) and not _ensure_visual(id):_errors+=1
	if not _prefetch.is_empty() and Time.get_ticks_usec()-start<3000:
		var id:int=_prefetch.pop_front()
		if not _collision.has(id) and not (_entries.has(id) and _entries[id].has("shape")):
			if not _resource(id,false,true).is_empty():
				_prefetched_shapes+=1
				if _visual.has(id):
					if not _warm_shapes.has(id):_warm_shapes.append(id)
				else:_touch_idle(id)
	_trim_idle()

## Diagnostic top view: same actual World geometry, all owners visible without
## increasing physics radius. Normal gameplay never keeps the full city resident.
func load_overview_for_qa()->bool:
	if not RuntimeFlags.args().has("--t4-render-views") or not _draw or not _header_ok:return false
	_overview=true;_pending.clear();_prefetch.clear();_prediction.clear()
	var ok:=true
	for id in COUNT:
		if _sizes[id]>0:ok=_ensure_visual(id) and ok
	return ok

func clear_overview_for_qa(foot:Vector3,vehicle:Vector3)->void:
	if not _overview:return
	_overview=false;_pair.clear();prepare_focus(foot,vehicle)

func stats()->Dictionary:
	var active_tri:=0;var phys_tri:=0;var active_raw:=0
	for id:int in _visual:active_tri+=_triangles[id]
	for id:int in _collision:phys_tri+=_triangles[id]
	for id:int in _entries:active_raw+=_raw_sizes[id]
	return {"ready":_header_ok,"visual_owners":_visual.size(),"collision_owners":_collision.size(),"resident_owners":_entries.size(),"cached_inactive":_idle.size()+_warm_shapes.size(),"cached_visual_shapes":_warm_shapes.size(),"cached_raw_bytes":_idle_bytes(),"entry_raw_bytes":active_raw,"visual_triangles":active_tri,"collision_triangles":phys_tri,"pending_visual":_pending.size(),"sector_reads":_reads,"shape_builds":_shape_builds,"mesh_builds":_mesh_builds,"cache_hits":_cache_hits,"prefetched_shapes":_prefetched_shapes,"read_bytes_total":_loaded_bytes_total,"errors":_errors,"mobile_policy":_mobile,"overview":_overview}

func has_collision_owner(id:int)->bool:
	return _collision.has(id)

func _exit_tree()->void:
	set_process(false)
	_pending.clear();_prefetch.clear();_prediction.clear();_entries.clear();_idle.clear();_warm_shapes.clear();_visual.clear();_collision.clear()
	_source=null;_header_ok=false
