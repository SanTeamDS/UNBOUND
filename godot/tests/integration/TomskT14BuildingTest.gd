extends SceneTree
# T14 game default: absolutely identical triangles/mesh/physics, no visible roof cut.
func _init()->void:
	call_deferred("_go")
func _go()->void:
	var b=load("res://game/world/tomsk/TomskBuildings.gd").new()
	root.add_child(b)
	if b._t14_detail==null or b._t12_skin==null or not b._header_ok:
		push_error("T14 runtime not active");quit(2);return
	var meshes:=0
	var faces:=0
	for id in [526, 973, 974, 975, 1054, 493, 854, 896, 1260, 936, 1015, 575]:
		if not b._sizes[id]:continue
		var e:Dictionary=b._resource(id,true,true);var de:Dictionary=b._decode(id)
		var m:ArrayMesh=e.mesh;var arr:Array=m.surface_get_arrays(0);var nv:int=de.pts.size()
		var base:Array=[];base.resize(Mesh.ARRAY_MAX)
		if not b._t12_skin.call("apply",id,nv,base):quit(4);return
		if m.surface_get_material(0)!=b._t14_detail.material or arr[Mesh.ARRAY_CUSTOM1].size()!=nv*4 or arr[Mesh.ARRAY_CUSTOM0]!=base[Mesh.ARRAY_CUSTOM0] or arr[Mesh.ARRAY_TEX_UV]!=base[Mesh.ARRAY_TEX_UV]:
			push_error("T14 attribute mismatch");quit(4);return
		var points:PackedVector3Array=arr[Mesh.ARRAY_VERTEX];var index:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
		if points!=de.pts or index!=de.indices or m.get_faces()!=e.shape.get_faces():
			push_error("T14 changed physical or visual geometry");quit(5);return
		meshes+=1;faces+=index.size()/3
	var test_owner:int=575
	var normal_mesh:ArrayMesh=b._resource(test_owner,true,false).mesh
	var trial:Array=b._t14_detail.preview_roof(test_owner,normal_mesh.surface_get_arrays(0))
	if trial.is_empty() or trial[Mesh.ARRAY_VERTEX].size()<=normal_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size():
		push_error("T14 roof diagnostic path invalid");quit(6);return
	var diag:=ArrayMesh.new();diag.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,trial)
	if diag.get_surface_count()!=1 or diag.get_faces().is_empty() or diag.get_faces()==normal_mesh.get_faces() or b._resource(test_owner,true,true).mesh!=normal_mesh:
		push_error("T14 diagnostic unexpectedly applied to game");quit(6);return
	if meshes<8 or b._t14_detail.errors!=0:
		push_error("T14 incomplete QA");quit(6);return
	print("T14 HEADLESS PASS meshes=",meshes," source triangles=",faces," attribute bytes read=",b._t14_detail.decoded_bytes," matching T12 UV and CUSTOM0 plus identical game visual/collision geometry; diagnostic roof isolated")
	b.free();quit()
