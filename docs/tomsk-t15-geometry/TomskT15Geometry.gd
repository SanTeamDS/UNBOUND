extends Node3D
## Separate opt-in visual geometry. No collision/graph/terrain modifications.
const ROOT := "res://game/world/tomsk/"
var source:Dictionary={}
var origin:=Vector2.ZERO
var archive:FileAccess
var mats:Array[Material]=[]
var active:Dictionary={}
var pending:Array[int]=[]
var previous_a:=Vector2i(-200,-200)
var previous_b:=Vector2i(-200,-200)
var built:=0
var errors:=0
var _headless:=false
func _ready()->void:
	name="TomskT15Geometry"
	_headless=DisplayServer.get_name()=="headless"
	var doc:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT15Geometry.index.json"))
	if not doc is Dictionary or doc.get("schema",0)!=1:errors+=1;push_error("T15 index");return
	for p:String in doc.sectors:source[int(p)]=doc.sectors[p]
	origin=Vector2(float(doc.origin[0]),float(doc.origin[1]))
	archive=FileAccess.open(ROOT+"TomskT15Geometry.pack",FileAccess.READ)
	if archive==null or archive.get_buffer(8)!=PackedByteArray([84,49,53,71,1,0,0,0]):archive=null;errors+=1;push_error("T15 pack");return
	var road:Material
	var parent:Node=get_parent()
	if not parent.has_node("TomskRoads"):parent=parent.get_parent()
	if parent!=null and parent.has_node("TomskRoads"):
		var r:Node=parent.get_node("TomskRoads")
		var arr:Variant=r.get("_city_generic_mats")
		if arr is Array and not arr.is_empty():road=arr[0]
		elif r.get("_mats") is Array and not r._mats.is_empty():road=r._mats[0]
	if road==null:
		var fallback:=StandardMaterial3D.new();fallback.albedo_color=Color("#8b9292");fallback.roughness=1.;road=fallback
	mats.append(road)
	for i in [2,3]:
		var mat:=ShaderMaterial.new();mat.shader=preload("res://game/world/tomsk/TomskT10Streets.gdshader")
		mat.set_shader_parameter("tint",Color("#aaa69b") if i==2 else Color("#c2bfb2"))
		mat.set_shader_parameter("finish",i);mats.append(mat)
	set_process(false)
func _load_sector(sec:int)->void:
	var data:Dictionary=source[sec]
	var mesh:=ArrayMesh.new()
	for layer:String in data:
		var r:Array=data[layer];var offset:=int(r[0]);var n:=int(r[1]);var count:=3*int(r[2])
		if count<=0 or count>300000 or offset<8 or offset+n>archive.get_length() or int(layer)<0 or int(layer)>=mats.size():errors+=1;push_error("T15 sector header");return
		archive.seek(offset)
		var b:=archive.get_buffer(n).decompress(count*12,FileAccess.COMPRESSION_DEFLATE)
		if b.size()!=count*12:errors+=1;push_error("T15 sector decode");return
		var vals:=b.to_float32_array()
		var p:=PackedVector3Array();var nn:=PackedVector3Array();p.resize(count);nn.resize(count)
		for j in count:p[j]=Vector3(vals[3*j],vals[3*j+1],vals[3*j+2])
		for j in range(0,count,3):
			var normal:Vector3=((p[j+2]-p[j]).cross(p[j+1]-p[j])).normalized()
			for k in 3:nn[j+k]=normal
		var a:=[];a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX]=p;a[Mesh.ARRAY_NORMAL]=nn
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a);mesh.surface_set_material(mesh.get_surface_count()-1,mats[int(layer)])
	var visual:=MeshInstance3D.new()
	visual.mesh=mesh;visual.name="RoadEdgeDetail_%04d"%sec
	@warning_ignore("integer_division")
	visual.position=Vector3(origin.x+float(sec%40)*500.,0.,origin.y+float(sec/40)*500.)
	visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual);active[sec]=visual;built+=1
func cell(p:Vector3)->Vector2i:return Vector2i(((Vector2(p.x,p.z)-origin)/500.).floor())
func prepare_focus(foot:Vector3,other:Vector3)->void:
	if archive==null:return
	var a:=cell(foot);var b:=cell(other)
	if a==previous_a and b==previous_b:return
	previous_a=a;previous_b=b
	var wanted:Dictionary={}
	for centre:Vector2i in [a,b]:
		for z in range(maxi(0,centre.y-1),mini(42,centre.y+1)+1):
			for x in range(maxi(0,centre.x-1),mini(39,centre.x+1)+1):
				var s:=x+40*z
				if source.has(s):wanted[s]=true
	for s:int in active.keys():
		if not wanted.has(s):
			var old:Node=active[s];remove_child(old);old.queue_free();active.erase(s)
	pending.clear()
	for s:int in wanted:
		if not active.has(s):pending.append(s)
	set_process(not pending.is_empty())
func _process(_delta:float)->void:
	if pending.is_empty():set_process(false);return
	_load_sector(pending.pop_front())
	if pending.is_empty():set_process(false)
func stats()->Dictionary:return {"indexed":source.size(),"active":active.size(),"built":built,"pending":pending.size(),"errors":errors}

