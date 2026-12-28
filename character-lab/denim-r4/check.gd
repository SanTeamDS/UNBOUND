extends SceneTree

func _initialize() -> void:
    for label in ["Foundation","Denim"]:
        var scene = load("res://"+label+".glb").instantiate()
        root.add_child(scene)
        var rigs = scene.find_children("*","Skeleton3D",true,false)
        if rigs.size()!=1 or rigs[0].get_bone_count()!=55:
            quit(1)
            return
        var meshes = scene.find_children("*","MeshInstance3D",true,false)
        var triangles := 0
        for mesh in meshes:
            if mesh.skin == null or mesh.get_node(mesh.skeleton)!=rigs[0]:
                quit(2)
                return
            for i in mesh.mesh.get_surface_count():
                var arrays = mesh.mesh.surface_get_arrays(i)
                triangles += int(arrays[Mesh.ARRAY_INDEX].size()/3)
                for k in range(0,arrays[Mesh.ARRAY_WEIGHTS].size(),4):
                    var total := 0.0
                    for slot in 4:
                        total += arrays[Mesh.ARRAY_WEIGHTS][k+slot]
                    if abs(total-1.0)>0.001:
                        quit(3)
                        return
        print(label," bones=55 meshes=",meshes.size()," triangles=",triangles)
        scene.free()
    quit(0)
