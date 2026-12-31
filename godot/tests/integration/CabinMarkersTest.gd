extends SceneTree
# Confirm each marker against the actual scaled seat cushion triangles.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var parking := preload("res://game/interaction/RiversideParking.gd").new()
	root.add_child(parking)
	parking.setup()
	var failed := false
	for model in parking.cars:
		var body: RigidBody3D = parking.cars[model].body
		var profile := preload("res://game/interaction/StaticCabinProfile.gd").new()
		if not profile.bind(body):
			push_error(model+" steering/shell mismatch")
			failed = true
			continue
		var shell := profile.shell
		var local := body.global_transform.affine_inverse() * shell.global_transform
		var error := INF
		for i in shell.mesh.get_surface_count():
			var material := shell.mesh.surface_get_material(i)
			if not material or not ("sage twill" in material.resource_name or "upholstery" in material.resource_name): continue
			var arrays := shell.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for j in range(0,indices.size(),3):
				var top := profile.seat + Vector3.UP * .1
				var hit = Geometry3D.segment_intersects_triangle(top,top-Vector3.UP*.2,
					local*points[indices[j]],local*points[indices[j+1]],local*points[indices[j+2]])
				if hit != null: error = minf(error,profile.seat.distance_to(hit))
		print(model," seat error (m) ",error)
		if error > .005: failed = true
	quit(int(failed))

