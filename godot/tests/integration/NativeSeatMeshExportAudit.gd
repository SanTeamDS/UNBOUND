extends SceneTree
# Diagnostic only; export actual native skin data used by the runtime rig.
const RIG=preload("res://game/player/native_humanoid.gd")
func _initialize()->void:call_deferred("run")
func matrix(t:Transform3D)->Array:
	return [t.basis.x.x,t.basis.y.x,t.basis.z.x,t.origin.x,t.basis.x.y,t.basis.y.y,t.basis.z.y,t.origin.y,t.basis.x.z,t.basis.y.z,t.basis.z.z,t.origin.z,0.,0.,0.,1.]
func run()->void:
	var r:=RIG.new();root.add_child(r)
	var sk:Skeleton3D=r.skeleton;var m:MeshInstance3D=r.character_mesh;var skin:Skin=m.skin
	var result:Dictionary={"names":[],"rest":[],"parents":[],"binds":[],"surfaces":[]}
	for i in sk.get_bone_count():
		result.names.append(String(sk.get_bone_name(i)));result.rest.append(matrix(sk.get_bone_global_rest(i)));result.parents.append(sk.get_bone_parent(i))
	for i in skin.get_bind_count():
		var id:=sk.find_bone(skin.get_bind_name(i))
		if id<0:id=skin.get_bind_bone(i)
		result.binds.append([id,matrix(skin.get_bind_pose(i))])
	for surf in m.mesh.get_surface_count():
		var a:Array=m.mesh.surface_get_arrays(surf)
		if a[Mesh.ARRAY_VERTEX]==null:continue
		var vs:Array=[]
		for v:Vector3 in a[Mesh.ARRAY_VERTEX]:vs.append([v.x,v.y,v.z])
		var mat:=m.mesh.surface_get_material(surf)
		result.surfaces.append({"vertices":vs,"triangles":Array(a[Mesh.ARRAY_INDEX]) if a[Mesh.ARRAY_INDEX]!=null else [],"bones":Array(a[Mesh.ARRAY_BONES]),"weights":Array(a[Mesh.ARRAY_WEIGHTS]),"material":mat.resource_name if mat!=null else ""})
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():quit(1);return
	var f:=FileAccess.open(args[0],FileAccess.WRITE)
	if f==null:quit(1);return
	f.store_string(JSON.stringify(result));f.close();r.free();quit()
