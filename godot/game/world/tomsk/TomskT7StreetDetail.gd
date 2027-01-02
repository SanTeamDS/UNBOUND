extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## QA-only visual curb model built from mapped sidewalk geometry.
## No StaticBody, CollisionShape or wheel support is created.
var source:Dictionary={}
var views:Dictionary={}
var mobile:=false
var _mat:StandardMaterial3D
func _ready()->void:
	name="TomskT7StreetDetail";mobile=OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")
	if not RuntimeFlags.args().has("--tomsk-t7-detail"):return
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7Curbs.json"));assert(raw is Dictionary)
	for k:String in raw:source[int(k)]=raw[k]
	_mat=StandardMaterial3D.new();_mat.albedo_color=Color("#aeb1b0");_mat.roughness=.92;_mat.cull_mode=BaseMaterial3D.CULL_DISABLED
func _show(id:int)->void:
	if views.has(id):return
	var d:Dictionary=source[id];var count:=int(d.count);var raw:=Marshalls.base64_to_raw(str(d.blob)).decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array();assert(raw.size()==count*3 and count%3==0)
	var verts:=PackedVector3Array();verts.resize(count);var norms:=PackedVector3Array();norms.resize(count)
	for j in count:verts[j]=Vector3(raw[j*3],raw[j*3+1],raw[j*3+2])
	for j in range(0,count,3):
		var n:Vector3=(verts[j+1]-verts[j]).cross(verts[j+2]-verts[j]).normalized()
		if absf(n.y)>.7 and n.y<0:n=-n
		for k in 3:norms[j+k]=n
	var a:=[];a.resize(Mesh.ARRAY_MAX);a[Mesh.ARRAY_VERTEX]=verts;a[Mesh.ARRAY_NORMAL]=norms
	var m:=ArrayMesh.new();m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a);m.surface_set_material(0,_mat)
	var v:=MeshInstance3D.new();v.name="CurbVisual_%04d"%id;v.mesh=m;v.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mobile else GeometryInstance3D.SHADOW_CASTING_SETTING_ON;add_child(v);views[id]=v
func prepare_focus(foot:Vector2i,vehicle:Vector2i)->void:
	var wanted:Dictionary={};var radius:=1 if mobile else 2
	for id:int in source:
		@warning_ignore("integer_division")
		var c:=Vector2i(id%40,id/40)
		for q:Vector2i in [foot,vehicle]:
			if absi(c.x-q.x)<=radius and absi(c.y-q.y)<=radius:wanted[id]=true
	for id:int in views.keys():
		if not wanted.has(id):
			var old:Node=views[id];remove_child(old);old.queue_free();views.erase(id)
	for id:int in wanted:_show(id)
func stats()->Dictionary:
	var count:=0;var physics_nodes:=0
	for id:int in views:count+=int(float(source[id].count)/3.0)
	for n:Node in get_children():
		if n is CollisionObject3D or n is CollisionShape3D:physics_nodes+=1
	return {"active_sectors":views.size(),"triangles":count,"physics_nodes":physics_nodes,"source_sectors":source.size()}
