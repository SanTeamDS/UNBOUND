extends SceneTree
# Calibration ONLY: no mesh arrays, original shape, UVs, weights or animations read.
func _initialize():
	var node=load("res://native_assets/native_body.scn").instantiate()
	var sk:Skeleton3D=node.get_node("GeneralSkeleton")
	var joints:Dictionary={}
	for i in sk.get_bone_count():
		var p=sk.get_bone_global_rest(i).origin
		joints[String(sk.get_bone_name(i))]={"p":[p.x,p.y,p.z],"parent":String(sk.get_bone_name(sk.get_bone_parent(i))) if sk.get_bone_parent(i)>=0 else ""}
	var f=FileAccess.open(OS.get_environment("UNBOUND_CALIBRATION"),FileAccess.WRITE)
	f.store_string(JSON.stringify(joints,"  "));f.close();node.free();quit()