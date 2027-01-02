extends SceneTree
# Isolated actual World microbenchmark. No gameplay or project-settings edits.
var w:Node3D
var t:Node3D
var fixture:Dictionary
var output:=""
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	if not ok:failures+=1;printerr("FAIL ",label)
func pos(a:Array)->Vector3:return Vector3(float(a[0]),0,float(a[1]))
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path))
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	check(t!=null and w.map_index==3 and t.roads.stats().ready,"actual World")
	if t==null:quit(1);return
	w.set_physics_process(false);w.set_process(false)
	var far:=Vector3(-8000,0,-7000);t.prepare_focus(far,far);await ticks(3)
	# Measure actual patch deserialization and index creation separately.
	var load_us:Array=[];var coarse_refs:=0;var fine_refs:=0
	for rep in 5:
		var start_load:=Time.get_ticks_usec()
		var index=preload("res://game/world/tomsk/TomskT7PatchRuntime.gd").new()
		index.load_patch()
		load_us.append(Time.get_ticks_usec()-start_load)
		if rep==4:
			for id in index.refs:
				for bin in index.refs[id]:coarse_refs+=index.refs[id][bin].size()
			for id in index.refs_fine:
				for bin in index.refs_fine[id]:fine_refs+=index.refs_fine[id][bin].size()
	var rows:Array=[];var tested:Dictionary={}
	for rec:Dictionary in fixture.runs:
		var id:=int(rec.sector)
		if tested.has(id):continue
		tested[id]=true
		@warning_ignore("integer_division")
		var cell:=Vector2i(id%40,id/40)
		var aa:=pos(rec.start_xz);var bb:=pos(rec.end_xz);var mid:=aa.lerp(bb,.5)
		var dir:=(bb-aa).normalized();var side:=Vector3(-dir.z,0,dir.x)
		check(not t._support.has(cell),"cold sector not resident")
		var query_points:=PackedVector3Array()
		for k in 401:
			for offset in [-1.0,0.0,1.0]:query_points.append(aa.lerp(bb,k/400.0)+side*float(offset))
		# 11 repeats; first two retained as warm-up but excluded from summary.
		for rep in 11:
			t._shape_cache.erase(cell);t._shape_cache_order.erase(cell)
			var before:=Time.get_ticks_usec()
			var part:CollisionShape3D=t._shape_for(cell)
			var shape_us:=Time.get_ticks_usec()-before
			await ticks(2)
			var ray_start:=Time.get_ticks_usec()
			var hit:Dictionary=t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(mid.x,300,mid.z),Vector3(mid.x,-30,mid.z),32))
			var ray_us:=Time.get_ticks_usec()-ray_start
			check(not hit.is_empty(),"cold registered Jolt shape ray")
			var count:=0
			if part.shape is ConcavePolygonShape3D:count=part.shape.get_faces().size()/3
			t.remove_child(part);part.queue_free();await ticks(2)
			# Roads _mesh invokes the actual decode and ArrayMesh construction,
			# dummy renderer here: not a GPU upload benchmark.
			t.roads._entries.erase(id);t.roads._warm.erase(id)
			before=Time.get_ticks_usec();var mesh:ArrayMesh=t.roads._mesh(id);var road_us:=Time.get_ticks_usec()-before
			check(mesh!=null,"cold road mesh")
			var road_tri:=0
			if mesh!=null:
				for i in mesh.get_surface_count():road_tri+=mesh.surface_get_array_index_len(i)/3
			before=Time.get_ticks_usec();var sum_y:=0.0
			for q:Vector3 in query_points:sum_y+=t.height_at(q)
			var height_us:=Time.get_ticks_usec()-before
			check(is_finite(sum_y),"height query")
			rows.append({"sector":id,"repeat":rep,"cold_shape_us":shape_us,"first_ray_us":ray_us,"road_mesh_us":road_us,"height_calls":query_points.size(),"height_total_us":height_us,"shape_triangles":count,"road_triangles":road_tri,"height_checksum":sum_y})
		print("PERF sector=",id," completed ",11)
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"rows":rows,"failures":failures,"headless":true,"mode":OS.get_cmdline_user_args(),"load_patch_us":load_us,"coarse_refs":coarse_refs,"fine_refs":fine_refs}));f.close()
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 25:OS.delay_msec(8);await process_frame
	print("PERF DONE failures=",failures);quit(failures)
