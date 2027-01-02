extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## Optional Overture ML footprint preview with modeled historic heights.
## NOT a verified current building database. Visual-only; no collision bodies.
var source:Dictionary={}
var views:Dictionary={}
var mobile:=false
var mat:StandardMaterial3D
func _ready()->void:
	name="TomskT7MLBuildingsVisual"
	mobile=OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")
	if not RuntimeFlags.args().has("--tomsk-t7-ml-buildings"):return
	var d:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7ExtraBuildingsVisual.json"));assert(d is Dictionary)
	for k:String in d:source[int(k)]=d[k]
	mat=StandardMaterial3D.new();mat.albedo_color=Color("#a6b8bf");mat.roughness=1.0;mat.cull_mode=BaseMaterial3D.CULL_BACK
func _show(id:int)->void:
	if views.has(id):return
	var d:Dictionary=source[id];var raw:=Marshalls.base64_to_raw(str(d.blob)).decompress(int(d.raw_bytes),FileAccess.COMPRESSION_DEFLATE)
	assert(raw.size()==int(d.raw_bytes) and raw.slice(0,4).get_string_from_ascii()=="T4M1")
	var nv:=raw.decode_u32(8);var ni:=raw.decode_u32(12);assert(nv==int(d.vertices) and ni==int(d.triangles)*3)
	var xyz:=raw.slice(32,32+nv*12).to_float32_array();var nn:=raw.slice(32+nv*12,32+nv*24).to_float32_array();var ii:=raw.slice(32+nv*24).to_int32_array();var pts:=PackedVector3Array();var normals:=PackedVector3Array();pts.resize(nv);normals.resize(nv)
	for j in nv:
		pts[j]=Vector3(xyz[j*3],xyz[j*3+1],xyz[j*3+2]);normals[j]=Vector3(nn[j*3],nn[j*3+1],nn[j*3+2])
	var arr:=[];arr.resize(Mesh.ARRAY_MAX);arr[Mesh.ARRAY_VERTEX]=pts;arr[Mesh.ARRAY_NORMAL]=normals;arr[Mesh.ARRAY_INDEX]=ii
	var m:=ArrayMesh.new();m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr);m.surface_set_material(0,mat)
	var node:=MeshInstance3D.new();node.name="MLProvisional_%04d"%id;node.mesh=m;node.position=Vector3(raw.decode_double(16),0,raw.decode_double(24));node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mobile else GeometryInstance3D.SHADOW_CASTING_SETTING_ON;add_child(node);views[id]=node
func prepare_focus(foot:Vector2i,vehicle:Vector2i)->void:
	var wanted:Dictionary={};var radius:=1 if mobile else 2
	for id:int in source:
		@warning_ignore("integer_division")
		var cell:=Vector2i(id%40,id/40)
		for c:Vector2i in [foot,vehicle]:
			if absi(c.x-cell.x)<=radius and absi(c.y-cell.y)<=radius:wanted[id]=true
	for id:int in views.keys():
		if not wanted.has(id):
			var old:Node=views[id];remove_child(old);old.queue_free();views.erase(id)
	for id:int in wanted:_show(id)
func stats()->Dictionary:
	var count:=0;var physics_nodes:=0
	for id:int in views:count+=int(source[id].triangles)
	for n:Node in get_children():
		if n is CollisionObject3D or n is CollisionShape3D:physics_nodes+=1
	return {"active_sectors":views.size(),"triangles":count,"physics_nodes":physics_nodes,"source_sectors":source.size()}
