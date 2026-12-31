extends Node3D
## T5: streamed road whitebox and geographic graph. At-grade physical support
## remains exclusively the exact T3 terrain collision (layer33); no duplicated
## coplanar road shapes. Unknown structure elevations are marker-only.
const PACK:="res://game/world/tomsk/TomskRoads.t5r"
const GRAPH:="res://game/world/tomsk/TomskRoadGraph.t5g"
const NX:=40
const NZ:=43
const COUNT:=NX*NZ
const GROUPS:=5
const DIM:=Vector2(19827.137455,21293.931121)
const CELL:=500.0
const SKIN:=0.018
const STATIC_ROAD_LAYER:=33
const VIS_PC:=2
const VIS_MOBILE:=1
const WARM_PC:=12
const WARM_MOBILE:=5
var _source:FileAccess
var _graph:FileAccess
var _ready_mesh:=false
var _ready_graph:=false
var _draw:=false
var _mobile:=false
var _overview:=false
var _offset:PackedInt64Array
var _packed:PackedInt32Array
var _raw:PackedInt32Array
var _tri:PackedInt32Array
var _vert:PackedInt32Array
var _goff:PackedInt64Array
var _gpacked:PackedInt32Array
var _graw:PackedInt32Array
var _gedges:PackedInt32Array
var _edge_owner:PackedInt32Array
var _ref_offsets:PackedInt32Array
var _refs:PackedInt32Array
var _entries:Dictionary={}
var _graph_entries:Dictionary={}
var _graph_lru:Array[int]=[]
var _visual:Dictionary={}
var _near_bridge:Dictionary={}
var _warm:Array[int]=[]
var _wanted:Dictionary={}
var _pending:Array[int]=[]
var _pair:Array[Vector2i]=[]
var _mats:Array[StandardMaterial3D]=[]
var _errors:=0
var _reads:=0
var _graph_reads:=0
var _mesh_count:=0
var _bridge_builds:=0
var _cache_hits:=0
var _read_bytes:=0
var _metadata_offset:=0
var _metadata_size:=0
var _metadata_raw:=0
var _metadata:Dictionary={}
var provisional_bridge_edge_ids:PackedInt32Array
func _ready()->void:
	name="TomskRoads"
	_draw=DisplayServer.get_name()!="headless";_mobile=OS.has_feature("mobile")
	for color in [Color("#8b9292"),Color("#c1c3ba"),Color("#c4b397"),Color("#af6998"),Color("#929899")]:
		var mat:=StandardMaterial3D.new();mat.albedo_color=color;mat.roughness=1.0;mat.cull_mode=BaseMaterial3D.CULL_DISABLED
		_mats.append(mat)
	_ready_mesh=_open_mesh();_ready_graph=_open_graph()
	set_process(_draw and _ready_mesh)
func _fail(reason:String)->bool:
	push_error("Tomsk T5 "+reason);_errors+=1;return false
func _open_mesh()->bool:
	_source=FileAccess.open(PACK,FileAccess.READ)
	if _source==null:return _fail("mesh pack missing")
	if _source.get_length()<32+24*COUNT or _source.get_buffer(4).get_string_from_ascii()!="T5R1":return _fail("mesh pack magic/size")
	var version:=_source.get_32();var x:=_source.get_32();var z:=_source.get_32();var n:=_source.get_32();var groups:=_source.get_32();var desc:=_source.get_32();var payload:=_source.get_32()
	if version!=1 or x!=NX or z!=NZ or n!=COUNT or groups!=GROUPS or desc!=24 or payload!=32+24*COUNT:return _fail("mesh header")
	_offset.resize(COUNT);_packed.resize(COUNT);_raw.resize(COUNT);_tri.resize(COUNT);_vert.resize(COUNT)
	for id in COUNT:
		_offset[id]=_source.get_64();_packed[id]=_source.get_32();_raw[id]=_source.get_32();_tri[id]=_source.get_32();_vert[id]=_source.get_32()
		if _packed[id]>0 and (_offset[id]<payload or _offset[id]+_packed[id]>_source.get_length() or _raw[id]<16+8*GROUPS or _raw[id]>16*1024*1024):return _fail("mesh descriptor "+str(id))
	return true
func _open_graph()->bool:
	_graph=FileAccess.open(GRAPH,FileAccess.READ)
	if _graph==null:return _fail("graph pack missing")
	if _graph.get_length()<32+24*COUNT or _graph.get_buffer(4).get_string_from_ascii()!="T5G1":return _fail("graph pack magic/size")
	var version:=_graph.get_32();var x:=_graph.get_32();var z:=_graph.get_32();var n:=_graph.get_32();var ne:=_graph.get_32();var nr:=_graph.get_32();var payload:=_graph.get_32()
	if version!=1 or x!=NX or z!=NZ or n!=COUNT or ne>500000 or nr>2000000 or payload!=32+24*COUNT+4*(ne+COUNT+1+nr) or payload>_graph.get_length():return _fail("graph header")
	_goff.resize(COUNT);_gpacked.resize(COUNT);_graw.resize(COUNT);_gedges.resize(COUNT)
	var max_end:=payload
	for id in COUNT:
		_goff[id]=_graph.get_64();_gpacked[id]=_graph.get_32();_graw[id]=_graph.get_32();_gedges[id]=_graph.get_32();_graph.get_32()
		if _gpacked[id]>0 and (_goff[id]<payload or _goff[id]+_gpacked[id]>_graph.get_length() or _graw[id]<=0 or _graw[id]>32*1024*1024):return _fail("graph descriptor "+str(id))
		if _gpacked[id]>0:max_end=maxi(max_end,_goff[id]+_gpacked[id])
	_edge_owner=_graph.get_buffer(ne*4).to_int32_array();_ref_offsets=_graph.get_buffer((COUNT+1)*4).to_int32_array();_refs=_graph.get_buffer(nr*4).to_int32_array()
	if _edge_owner.size()!=ne or _ref_offsets.size()!=COUNT+1 or _refs.size()!=nr or _ref_offsets[0]!=0 or _ref_offsets[-1]!=nr:return _fail("graph index truncated")
	for i in ne:
		if _edge_owner[i]<0 or _edge_owner[i]>=COUNT or _gpacked[_edge_owner[i]]<=0:return _fail("graph owner reference")
	for id in COUNT:
		if _ref_offsets[id]>_ref_offsets[id+1]:return _fail("graph refs")
		for i in range(_ref_offsets[id],_ref_offsets[id+1]):
			if _refs[i]<0 or _refs[i]>=ne:return _fail("graph edge reference")
	# Optional metadata trailer; graph routing remains opt-in QA/source inspection.
	if max_end<_graph.get_length():
		if _graph.get_length()<max_end+16:return _fail("graph metadata footer size")
		_graph.seek(_graph.get_length()-16)
		_metadata_offset=_graph.get_64();_metadata_size=_graph.get_32();_metadata_raw=_graph.get_32()
		if _metadata_offset!=max_end or _metadata_size<=0 or _metadata_offset+_metadata_size!=_graph.get_length()-16 or _metadata_raw>64*1024*1024:return _fail("graph metadata footer")
	return true
static func tile_at(point:Vector3)->Vector2i:
	return (Vector2i(((Vector2(point.x,point.z)+DIM/2.0)/CELL).floor())).clamp(Vector2i.ZERO,Vector2i(NX-1,NZ-1))
static func origin(id:int)->Vector3:
	@warning_ignore("integer_division")
	var z:=id/NX
	return Vector3((id%NX)*CELL-DIM.x*.5,0,z*CELL-DIM.y*.5)
func _decode(id:int)->Dictionary:
	if not _ready_mesh or id<0 or id>=COUNT or _packed[id]<=0:return {}
	_source.seek(_offset[id]);var packed:=_source.get_buffer(_packed[id]);_reads+=1;_read_bytes+=packed.size()
	if packed.size()!=_packed[id]:_fail("short mesh read");return {}
	var raw:=packed.decompress_dynamic(_raw[id],FileAccess.COMPRESSION_GZIP)
	if raw.size()!=_raw[id] or raw.slice(0,4).get_string_from_ascii()!="T5M1" or raw.decode_u32(4)!=1 or raw.decode_u32(8)!=GROUPS:_fail("mesh sector magic/len "+str(id));return {}
	var at:=16;var ntri:=0;var nvert:=0;var arrays:Array=[]
	for i in GROUPS:
		if at+8>raw.size():_fail("mesh group index");return {}
		var nv:=raw.decode_u32(at);var ni:=raw.decode_u32(at+4);at+=8
		if ni%3!=0 or nv>1000000 or at+nv*12+ni*4>raw.size():_fail("mesh group counts");return {}
		var xyz:=raw.slice(at,at+nv*12).to_float32_array();at+=nv*12
		var inds:=raw.slice(at,at+ni*4).to_int32_array();at+=ni*4
		var pts:=PackedVector3Array();pts.resize(nv)
		for j in nv:pts[j]=Vector3(xyz[3*j],xyz[3*j+1],xyz[3*j+2])
		for j in inds:
			if j<0 or j>=nv:_fail("mesh group bounds");return {}
		ntri+=ni/3;nvert+=nv
		arrays.append({"pts":pts,"index":inds})
	if at!=raw.size() or ntri!=_tri[id] or nvert!=_vert[id]:_fail("mesh sector final count "+str(id));return {}
	return {"groups":arrays}
func _entry(id:int)->Dictionary:
	if _entries.has(id):
		_warm.erase(id);_cache_hits+=1
		return _entries[id]
	var dec:=_decode(id)
	if dec.is_empty():return dec
	var e:Dictionary={"groups":dec.groups}
	_entries[id]=e
	return e
func _mesh(id:int)->ArrayMesh:
	var e:=_entry(id)
	if e.is_empty():return null
	if e.has("mesh"):return e.mesh
	var mesh:=ArrayMesh.new()
	var groups:Array=e.groups
	for i in GROUPS:
		var g:Dictionary=groups[i]
		var pts:PackedVector3Array=g.pts;var ins:PackedInt32Array=g.index
		if ins.is_empty():continue
		var normal:=PackedVector3Array();normal.resize(pts.size());normal.fill(Vector3.UP)
		var a:=[];a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX]=pts;a[Mesh.ARRAY_NORMAL]=normal;a[Mesh.ARRAY_INDEX]=ins
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		mesh.surface_set_material(mesh.get_surface_count()-1,_mats[i])
	e.mesh=mesh
	# Keep raw vertices only for bridge group; standard road surface is visual-only.
	var keep:Array=[];keep.resize(GROUPS)
	for i in GROUPS:
		keep[i]=groups[i] if i==4 else {}
	e.groups=keep
	_entries[id]=e;_mesh_count+=1
	return mesh
func _show(id:int)->bool:
	if _visual.has(id):return true
	var mesh:=_mesh(id)
	if mesh==null or mesh.get_surface_count()==0:return false
	var n:=MeshInstance3D.new();n.name="RoadSkin_%04d"%id;n.position=origin(id);n.mesh=mesh
	n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n);_visual[id]=n
	return true
func _remove(id:int)->void:
	if not _visual.has(id):return
	var n:MeshInstance3D=_visual[id];remove_child(n);n.queue_free();_visual.erase(id)
	if _entries.has(id) and not _warm.has(id):_warm.append(id)
func _trim()->void:
	var max_cache:=WARM_MOBILE if _mobile else WARM_PC
	while _warm.size()>max_cache:
		var id:int=_warm.pop_front()
		if not _visual.has(id) and not _near_bridge.has(id):_entries.erase(id)
func _ids(centers:Array[Vector2i],radius:int)->Dictionary:
	var d:={}
	for e in centers:
		for z in range(maxi(0,e.y-radius),mini(NZ,e.y+radius+1)):
			for x in range(maxi(0,e.x-radius),mini(NX,e.x+radius+1)):
				var id:=z*NX+x
				if _packed[id]>0:d[id]=true
	return d
func prepare_focus(foot:Vector3,vehicle:Vector3)->void:
	if not _ready_mesh:return
	var centers:Array[Vector2i]=[tile_at(foot),tile_at(vehicle)]
	if centers==_pair:return
	_pair=centers
	if not _draw or _overview:return
	_wanted=_ids(centers,VIS_MOBILE if _mobile else VIS_PC)
	for id:int in _visual.keys():
		if not _wanted.has(id):_remove(id)
	_pending.clear()
	# Central tiles are visible immediately, additional tiles warm within frame budget.
	for c in centers:
		var id:=c.y*NX+c.x
		if _wanted.has(id) and not _visual.has(id):_show(id)
	for id:int in _wanted:
		if not _visual.has(id):_pending.append(id)
	_pending.sort_custom(func(a:int,b:int):return _dkey(a,centers)<_dkey(b,centers))
	_trim()
func _dkey(id:int,cs:Array[Vector2i])->float:
	@warning_ignore("integer_division")
	var p:=Vector2i(id%NX,id/NX)
	var d:=10000.0
	for c in cs:d=minf(d,Vector2(p-c).length_squared())
	return d+float(id)/100000.0
func _process(_dt:float)->void:
	if _overview:return
	var start:=Time.get_ticks_usec()
	var budget:=1 if _mobile else 2
	for i in budget:
		if _pending.is_empty():break
		if i>0 and Time.get_ticks_usec()-start>2500:break
		var id:int=_pending.pop_front()
		if _wanted.has(id) and not _show(id):_errors+=1
	_trim()
func load_overview_for_qa()->bool:
	if not OS.get_cmdline_user_args().has("--t5-render-views") or not _draw or not _ready_mesh:return false
	_overview=true;_pending.clear()
	var ok:=true
	for id in COUNT:
		if _packed[id]>0:ok=_show(id) and ok
	return ok
func clear_overview_for_qa(foot:Vector3,vehicle:Vector3)->void:
	if not _overview:return
	_overview=false;_pair.clear();prepare_focus(foot,vehicle)
func _owner_graph(owner:int)->Dictionary:
	if not _ready_graph or owner<0 or owner>=COUNT or _gpacked[owner]<=0:return {}
	if _graph_entries.has(owner):
		_graph_lru.erase(owner);_graph_lru.append(owner);return _graph_entries[owner]
	_graph.seek(_goff[owner]);var p:=_graph.get_buffer(_gpacked[owner]);_graph_reads+=1
	var raw:=p.decompress_dynamic(_graw[owner],FileAccess.COMPRESSION_GZIP)
	if p.size()!=_gpacked[owner] or raw.size()!=_graw[owner]:_fail("graph sector decode");return {}
	var v:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not v is Dictionary or not v.get("edge_records",[]) is Array or v.edge_records.size()!=_gedges[owner]:_fail("graph sector JSON");return {}
	var index:Dictionary={}
	for e:Dictionary in v.edge_records:index[int(e.id)]=e
	v.by_id=index
	_graph_entries[owner]=v;_graph_lru.append(owner)
	while _graph_lru.size()>6:
		_graph_entries.erase(_graph_lru.pop_front())
	return v
func graph_edge(id:int)->Dictionary:
	if not _ready_graph or id<0 or id>=_edge_owner.size():return {}
	var v:=_owner_graph(_edge_owner[id])
	if v.is_empty():return {}
	var e:Dictionary=v.by_id.get(id,{})
	if e.is_empty():return e
	# Return shallow copy with source way tags and exact provisional control profile if present.
	var result:=e.duplicate()
	result["source_tags"]=v.get("source_way_tags",{}).get(str(int(e.way_id)),{})
	result["control_profile"]=v.get("candidate_s_world_y",{}).get(str(id),{})
	result["runtime_support"]="provisional_engineered_bridge_single_terrain" if provisional_bridge_edge_ids.has(id) else "base_terrain_or_unresolved"
	return result
func graph_sector(point:Vector3)->Array:
	if not _ready_graph:return []
	var c:=tile_at(point);var id:=c.y*NX+c.x;var result:=[]
	var grouped:Dictionary={}
	for i in range(_ref_offsets[id],_ref_offsets[id+1]):
		var edge_id:=_refs[i];var owner:=_edge_owner[edge_id]
		if not grouped.has(owner):grouped[owner]=[]
		grouped[owner].append(edge_id)
	for owner:int in grouped:
		var owner_data:=_owner_graph(owner)
		if owner_data.is_empty():continue
		for edge_id:int in grouped[owner]:
			var e:Dictionary=owner_data.by_id.get(edge_id,{})
			if e.is_empty():continue
			var q:=e.duplicate()
			q["source_tags"]=owner_data.get("source_way_tags",{}).get(str(int(e.way_id)),{})
			q["control_profile"]=owner_data.get("candidate_s_world_y",{}).get(str(edge_id),{})
			q["runtime_support"]="provisional_engineered_bridge_single_terrain" if provisional_bridge_edge_ids.has(edge_id) else "base_terrain_or_unresolved"
			result.append(q)
	return result
func graph_metadata_for_qa()->Dictionary:
	if not _ready_graph or _metadata_size<=0:return {}
	if not _metadata.is_empty():return _metadata
	_graph.seek(_metadata_offset)
	var raw:=_graph.get_buffer(_metadata_size).decompress_dynamic(_metadata_raw,FileAccess.COMPRESSION_GZIP)
	if raw.size()!=_metadata_raw:return {}
	var v:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if v is Dictionary:_metadata=v
	return _metadata
# At-grade support is T3's one terrain layer33. No T5 ground collision.
func stats()->Dictionary:
	var active_tri:=0;var resident_bytes:=0
	for id:int in _visual:active_tri+=_tri[id]
	for id:int in _entries:resident_bytes+=_raw[id]
	return {"ready":_ready_mesh,"graph_ready":_ready_graph,"edge_count":_edge_owner.size(),"sector_refs":_refs.size(),"visual_sectors":_visual.size(),"resident_sectors":_entries.size(),"cached_inactive":_warm.size(),"visual_triangles":active_tri,"resident_raw_bytes":resident_bytes,"pending":_pending.size(),"mesh_reads":_reads,"graph_reads":_graph_reads,"graph_cached":_graph_entries.size(),"mesh_builds":_mesh_count,"bridge_bodies":_near_bridge.size(),"bridge_builds":_bridge_builds,"cache_hits":_cache_hits,"read_bytes":_read_bytes,"errors":_errors,"overview":_overview}
func _exit_tree()->void:
	set_process(false);_pending.clear();_entries.clear();_graph_entries.clear();_visual.clear();_near_bridge.clear();_source=null;_graph=null
# Explicit diagnostic only. Reads actual baked triangle, not source road candidate.
func qa_skin_height(point:Vector3, allowed:Array=[0,1,2])->float:
	var c:=tile_at(point);var id:=c.y*NX+c.x
	var d:=_decode(id)
	if d.is_empty():return NAN
	var o:=origin(id);var p:=Vector2(point.x-o.x,point.z-o.z)
	for group:int in allowed:
		var g:Dictionary=d.groups[group]
		var v:PackedVector3Array=g.pts;var ins:PackedInt32Array=g.index
		for i in range(0,ins.size(),3):
			var a:=v[ins[i]];var b:=v[ins[i+1]];var c3:=v[ins[i+2]]
			var av:=Vector2(a.x,a.z);var u:=Vector2(b.x,b.z)-av;var w:=Vector2(c3.x,c3.z)-av
			var den:=u.cross(w)
			if absf(den)<0.0000001:continue
			var rel:=p-av;var s:=rel.cross(w)/den;var t:=u.cross(rel)/den
			if s>=-0.00002 and t>=-0.00002 and s+t<=1.00002:return a.y+(b.y-a.y)*s+(c3.y-a.y)*t
	return NAN
