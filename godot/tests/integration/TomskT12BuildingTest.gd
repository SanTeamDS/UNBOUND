extends SceneTree
# Loads the same patched streamer and its production mesh/shape paths. No display/vehicle/GPU.
func _init()->void:
	call_deferred("_go")
func _go()->void:
	var b=load("res://game/world/tomsk/TomskBuildings.gd").new()
	root.add_child(b)
	if b._t12_skin==null or not b._header_ok:
		push_error("T12 runtime not active");quit(2);return
	var meshes:=0
	var faces:=0
	for id in [526, 973, 974, 975, 1054, 493, 854, 896, 1260]:
		if not b._sizes[id]:continue
		var e:Dictionary=b._resource(id,true,true)
		var de:Dictionary=b._decode(id)
		if not e.has("shape") or not e.has("mesh"):
			quit(3);return
		var m:ArrayMesh=e.mesh
		var arr:Array=m.surface_get_arrays(0)
		var nv:int=de.pts.size()
		if m.surface_get_material(0)!=b._t12_skin.material or arr[Mesh.ARRAY_CUSTOM0].size()!=nv*4 or arr[Mesh.ARRAY_TEX_UV].size()!=nv:
			push_error("T12 attribute size mismatch");quit(4);return
		var points:PackedVector3Array=arr[Mesh.ARRAY_VERTEX];var index:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
		if points!=de.pts or index!=de.indices or m.get_faces()!=e.shape.get_faces():
			push_error("T12 changed geometry");quit(5);return
		meshes+=1;faces+=index.size()/3
	if meshes<4 or b._t12_skin.errors!=0 or meshes!=b._t12_skin.read_sectors:
		push_error("T12 incomplete QA");quit(6);return
	print("T12 HEADLESS PASS meshes=",meshes," source triangles=",faces," attribute bytes=",b._t12_skin.decoded_bytes," matching original vertices, indices and shape faces")
	b.free();quit(0)
