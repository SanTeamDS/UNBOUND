extends SceneTree

func _initialize() -> void:
    var args: PackedStringArray = OS.get_cmdline_user_args()
    if args.size()!=2:
        printerr("usage: assets-directory report")
        quit(2)
        return
    var dir: String = args[0]
    var input: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("asset-provenance.json")))
    if not input is Dictionary:
        printerr("manifest unreadable")
        quit(2)
        return
    var reports: Array = []
    var fails: Array = []
    for row: Dictionary in input.files:
        for lod: String in row.lod:
            var exp: Dictionary = row.lod[lod]
            var file: String = dir.path_join("glb").path_join(exp.file)
            var doc := GLTFDocument.new()
            var state := GLTFState.new()
            var error: Error = doc.append_from_file(file,state)
            if error!=OK:
                fails.append({"file":exp.file,"err":error})
                continue
            var scene: Node = doc.generate_scene(state)
            if scene==null:
                fails.append({"file":exp.file,"err":"no_scene"})
                continue
            var meshes: Array[Node]=scene.find_children("*","MeshInstance3D",true,false)
            if scene is MeshInstance3D:
                meshes.push_front(scene)
            if meshes.size()!=1 or not scene.find_children("*","CollisionObject3D",true,false).is_empty():
                fails.append({"file":exp.file,"err":"unexpected_children"})
                scene.free()
                continue
            var m: Mesh = meshes[0].mesh
            var box: AABB=m.get_aabb()
            var expected_min=Vector3(float(exp.bounds_min_xyz_m[0]),float(exp.bounds_min_xyz_m[1]),float(exp.bounds_min_xyz_m[2]))
            var expected_max=Vector3(float(exp.bounds_max_xyz_m[0]),float(exp.bounds_max_xyz_m[1]),float(exp.bounds_max_xyz_m[2]))
            var triangles: int=0
            var missing_mats: int=0
            for s: int in m.get_surface_count():
                var a: Array=m.surface_get_arrays(s)
                @warning_ignore("integer_division")
                triangles+=a[Mesh.ARRAY_INDEX].size()/3 if a[Mesh.ARRAY_INDEX]!=null else a[Mesh.ARRAY_VERTEX].size()/3
                if m.surface_get_material(s)==null:
                    missing_mats+=1
            var error_aabb: float=max(box.position.distance_to(expected_min),box.end.distance_to(expected_max))
            var ok: bool=error_aabb<.0002 and triangles==int(exp.triangles) and m.get_surface_count()==int(exp.surfaces) and missing_mats==0
            var res: Dictionary={"file":exp.file,"triangles":triangles,"materials":m.get_surface_count(),"aabb_error_m":error_aabb,"collision_nodes":0,"pass":ok}
            reports.append(res)
            if not ok:
                fails.append(res)
            scene.free()
    var output:FileAccess=FileAccess.open(args[1],FileAccess.WRITE)
    output.store_string(JSON.stringify({"checks":reports.size(),"errors":fails.size(),"failures":fails,"results":reports},"\t"))
    print("T9 GLTF original asset import ",reports.size()," files, ",fails.size()," failures")
    quit(0 if fails.is_empty() else 1)
