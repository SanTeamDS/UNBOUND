extends SceneTree

const View = preload("res://vehicles/unbound/view/VehicleView.gd")
const Controller = preload("res://vehicles/unbound/core/VehicleController.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(3.2,1.8,4.0)
	camera.look_at(Vector3.UP*0.8)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45,30,0)
	root.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30,30)
	floor_mesh.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = preload("res://lab/grid.gdshader")
	floor_mesh.material_override = grid
	root.add_child(floor_mesh)
	for model in ["Sport","Hatch","Offroad"]:
		var car: Controller = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		if model != "Sport":
			car.spec = load("res://vehicles/unbound/core/" + model + ".tres")
		car.freeze = true
		root.add_child(car)
		var view := View.new()
		root.add_child(view)
		view.attach(car)
		var tires := 0
		var leather := 0
		var metal := 0
		if view.cockpit:
			for overrides in view.cockpit.finishes.values():
				for mat in overrides.values():
					leather += int(mat.get_shader_parameter("leather"))
		for mat in view._finishes:
			if mat.shader == preload("res://vehicles/unbound/view/rubber.gdshader"):
				tires += 1
			if mat.shader == preload("res://vehicles/unbound/view/hardware.gdshader"):
				leather += int(mat.get_shader_parameter("leather"))
				metal += int(mat.get_shader_parameter("metal") > 0.5)
		check(tires > 0 and leather > 0 and metal > 0, model + " material coverage")
		var glass := view._glass
		glass.albedo_color.a = 0.14
		var dry := PackedByteArray()
		for level in [0,1,2,0]:
			var water: float = 0.5 * level
			grid.set_shader_parameter("surface_detail",level)
			view.apply_finish(level,water)
			view.paint.set_shader_parameter("wetness",water)
			await physics_frame
			await process_frame
			for mat in view._finishes:
				check(mat.get_shader_parameter("surface_detail") == level, "Detail")
				check(mat.get_shader_parameter("dirt") == water, "Dirt")
				check(mat.get_shader_parameter("wetness") == water, "Water")
			check(is_equal_approx(glass.albedo_color.a,0.14), "Camera tint")
			if DisplayServer.get_name() != "headless" and level != 1:
				RenderingServer.force_draw(false)
				var frame := root.get_texture().get_image()
				check(frame != null and not frame.is_empty(), "Rendered frame")
				if level == 0:
					dry = frame.get_data()
				else:
					check(dry != frame.get_data(), "Visible finish change")
		print(model," materials ",view._finishes.size()," tires ",tires," leather ",leather," metal ",metal)
		view.queue_free()
		car.queue_free()
		await process_frame
	print(RenderingServer.get_current_rendering_method()," finish failures ",failures)
	quit(1 if failures else 0)
