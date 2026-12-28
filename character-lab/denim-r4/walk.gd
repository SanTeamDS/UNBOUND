extends SceneTree
# Internal QA in a disposable copy of the game. Keep sampled data local.
func _initialize() -> void:
    call_deferred("_sample")

func _sample() -> void:
    var driver = load("res://native_assets/native_body.scn").instantiate()
    var args = OS.get_cmdline_user_args()
    var path = "res://Foundation.glb" if args.has("--foundation") else "res://Denim.glb"
    var model = load(path).instantiate()
    root.add_child(driver)
    root.add_child(model)
    var source: Skeleton3D = driver.get_node("GeneralSkeleton")
    var display: Skeleton3D = model.find_children("*","Skeleton3D",true,false)[0]
    var gait = preload("res://game/player/native_gait.gd").new()
    gait.configure(source,load("res://native_assets/kevin_ground_native.res"))
    var adapter = preload("res://original_body_retarget.gd").new()
    if not adapter.configure(source,display):
        quit(1)
        return
    var frames := {}
    for step in 126:
        var sample = gait.sample(1.0/60,Vector3(0,0,-1.52))
        gait.apply(source,sample)
        source.force_update_all_bone_transforms()
        adapter.apply()
        display.force_update_all_bone_transforms()
        if step<63 or step%3!=0:
            continue
        var bones := {}
        for i in display.get_bone_count():
            var t := display.get_bone_global_pose(i)
            if not t.is_finite():
                quit(2)
                return
            var q := t.basis.get_rotation_quaternion()
            bones[display.get_bone_name(i)]={"q":[q.x,q.y,q.z,q.w],"p":[t.origin.x,t.origin.y,t.origin.z]}
        frames[str(step)] = bones
    var file = FileAccess.open(OS.get_cmdline_user_args()[0],FileAccess.WRITE)
    file.store_string(JSON.stringify(frames))
    file.close()
    print("R4 stride frames ",frames.size())
    driver.free()
    model.free()
    quit()
