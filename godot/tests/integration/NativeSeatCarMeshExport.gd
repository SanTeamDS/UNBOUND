extends SceneTree
# Diagnostic only: dump actual Godot imported/rendered Sport97 MeshInstance
# triangles with all observed scene transforms, door closed. No car edits.
const WORLD=preload("res://game/World.tscn")
func _initialize()->void:call_deferred("run")
func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():quit(1);return
	var out:=args[0]
	if DirAccess.make_dir_recursive_absolute(out)!=OK:quit(1);return
	var h:=WORLD.instantiate();root.add_child(h)
	for i in 120:await physics_frame
	var car:RigidBody3D=h.car
	h.session.car.set_door_ratio(0.)
	var wanted:Dictionary={"Cabin":"cabin","Shell":"shell","DoorLeftInner":"door_inner","DoorLeftShell":"door_shell"}
	var meshes:Dictionary={}
	for n in car.find_children("*","MeshInstance3D",true,false):
		if wanted.has(String(n.name)) and not meshes.has(wanted[String(n.name)]):
			meshes[wanted[String(n.name)]]=n
	if meshes.size()!=4:push_error("actual imported meshes incomplete");quit(1);return
	var report:Dictionary={}
	for key:String in meshes:
		var mi:=meshes[key] as MeshInstance3D
		if mi==null or mi.mesh==null:push_error("actual mesh absent "+key);quit(1);return
		var m:=car.global_transform.affine_inverse()*mi.global_transform
		var floats:=PackedFloat32Array()
		var invalid:=0
		for surf in mi.mesh.get_surface_count():
			var a:Array=mi.mesh.surface_get_arrays(surf)
			if a[Mesh.ARRAY_VERTEX]==null:continue
			var points:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
			var v:=PackedVector3Array();v.resize(points.size())
			for i in points.size():v[i]=m*points[i]
			var ids:=PackedInt32Array(a[Mesh.ARRAY_INDEX]) if a[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
			if ids.is_empty():
				ids.resize(points.size())
				for i in points.size():ids[i]=i
			for i in range(0,ids.size()-2,3):
				if mini(ids[i],mini(ids[i+1],ids[i+2]))<0 or maxi(ids[i],maxi(ids[i+1],ids[i+2]))>=v.size():
					invalid+=1;continue
				for j in 3:
					var p:=v[ids[i+j]]
					floats.append(p.x);floats.append(p.y);floats.append(p.z)
		var file:=FileAccess.open(out.path_join(key+".f32"),FileAccess.WRITE)
		if file==null:quit(1);return
		file.store_buffer(floats.to_byte_array());file.close()
		report[key]={"node":String(mi.get_path()),"triangles":int(float(floats.size())/9.),"invalid":invalid}
		print(key," actual imported triangles ",report[key].triangles," invalid ",invalid)
	var file:=FileAccess.open(out.path_join("meshes.json"),FileAccess.WRITE);file.store_string(JSON.stringify(report));file.close()
	h.vehicle_audio.bind_vehicle(null);h.queue_free()
	await process_frame
	quit(0)
