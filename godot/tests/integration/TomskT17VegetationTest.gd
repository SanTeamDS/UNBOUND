extends SceneTree
func _init()->void:
	call_deferred("_go")
func _go()->void:
	var h=load("res://game/world/tomsk/TomskT17Plants.gd").new()
	if not h.load_plants():
		push_error("T17 reader could not load pack");quit(2);return
	var n:=0
	for k:String in h.models:
		var m:ArrayMesh=h.models[k];var a:Array=m.surface_get_arrays(0);var b:=m.get_aabb()
		if m.get_surface_count()!=1 or m.surface_get_material(0)!=h.material or absf(b.position.y)>0.21 or not is_finite(b.size.y):
			push_error("T17 mesh invalid "+k);quit(3);return
		if a[Mesh.ARRAY_INDEX].size()/3!=h.triangles[k] or a[Mesh.ARRAY_VERTEX].size()!=a[Mesh.ARRAY_TEX_UV].size():
			push_error("T17 vertex format mismatch "+k);quit(4);return
		n+=1
	for kind:String in ["tree","pine","shrub","verge_grass"]:
		for tier in 4:
			for i in 200:
				var k:String=h.key_for(kind,"test:"+str(i),tier)
				if not h.models.has(k) or k!=h.key_for(kind,"test:"+str(i),tier):quit(5);return
	var low=load("res://game/world/tomsk/TomskT17Plants.gd").new()
	if not low.load_plants(true) or low.material.get_shader_parameter("botanical_atlas").get_size()!=Vector2(1024,1024):push_error("T17 mobile atlas invalid");quit(6);return
	print("T17 HEADLESS PASS ",n," reusable meshes, valid surface arrays, deterministic mesh selection; ",h.triangles)
	quit()
