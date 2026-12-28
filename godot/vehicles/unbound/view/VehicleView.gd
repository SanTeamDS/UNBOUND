extends Node

signal rear_lamps_changed(lit: bool, braking: bool)

const Cockpit = preload("res://vehicles/unbound/view/Cockpit.gd")
const MODEL = preload("res://vehicles/unbound/view/sport97.glb")
const GEOMETRY = preload("res://vehicles/unbound/view/geometry.json")
var paint := ShaderMaterial.new()
var rear: StandardMaterial3D
var reverse: StandardMaterial3D
var front: StandardMaterial3D
var hubs: Array[Node3D] = []
var brakes: Array[Node3D] = []
var beams: Array[SpotLight3D] = []
var reverse_beams: Array[SpotLight3D] = []
var cockpit: Cockpit
var _lamp_state := -1
var steering_wheel: Node3D
var chassis: RigidBody3D

func attach(car: RigidBody3D) -> void:
	var windows: StandardMaterial3D
	var hatch: bool = "spec" in car and car.spec.hatch
	var scene: PackedScene = load("res://vehicles/unbound/view/hatch.glb") if hatch else MODEL
	var model := scene.instantiate()
	for part in model.get_children():
		part.owner = null
	var body := car.get_node("VisualBody")
	var shell: MeshInstance3D = model.get_node("Shell")
	# Keep the curved panels intact at chase distance. Distant cars still use mesh LODs.
	var mobile := RenderingServer.get_current_rendering_method() != "forward_plus"
	shell.lod_bias = 0.32 if mobile else 3.0
	shell.reparent(body, false)
	paint.shader = preload("res://vehicles/unbound/view/paint.gdshader")
	paint.set_shader_parameter("hatch",hatch)
	var shared := {}
	for i in shell.mesh.get_surface_count():
		var source := shell.mesh.surface_get_material(i)
		var key := source.resource_name
		if hatch:
			key = {"HD_M_Paint":"Sport_Paint","HD_M_Red_optical_polycarbonate":"Sport_Signal",
				"HD_M_Clear_rear_optical_polycarbonate":"Sport_Reverse","HD_M_Precision_pressed_optical_glass":"Sport_Daylight",
				"HD_M_Clear_automotive_glass":"Sport_Automotive_Glass"}.get(key,key)
		if key == "Sport_Paint":
			shell.set_surface_override_material(i, paint)
			continue
		if key not in ["Sport_Signal","Sport_Reverse","Sport_Daylight","Sport_Automotive_Glass","Sport_Prism"]:
			continue
		if shared.has(key):
			shell.set_surface_override_material(i,shared[key])
			continue
		var mat := source.duplicate() as StandardMaterial3D
		shared[key] = mat
		match key:
			"Sport_Signal":
				rear = mat
				mat.albedo_color = Color("980512")
			"Sport_Reverse":
				reverse = mat
				mat.albedo_color = Color("40505e")
			"Sport_Daylight":
				front = mat
				mat.albedo_color = Color("bddef5")
			"Sport_Automotive_Glass":
				windows = mat
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
				mat.albedo_color = Color(0.053,0.093,0.125,0.68)
				mat.roughness = 0.075
				mat.metallic_specular = 0.68
				mat.clearcoat_enabled = true
				mat.clearcoat = 0.55
				mat.clearcoat_roughness = 0.08
				shell.set_surface_override_material(i, mat)
				continue
			"Sport_Prism":
				mat.albedo_color = Color("6385a2")
				mat.metallic = 0.72
				mat.roughness = 0.13
				shell.set_surface_override_material(i, mat)
				continue
		mat.roughness = 0.16
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.9
		mat.clearcoat_roughness = 0.09
		mat.emission_enabled = true
		shell.set_surface_override_material(i, mat)
	if not hatch:
		cockpit = Cockpit.new()
		body.add_child(cockpit)
		cockpit.setup(car,windows,shell)
	else:
		chassis = car
		steering_wheel = model.get_node("Steering")
		steering_wheel.reparent(body,false)
	rear.emission = Color(1,0.045,0.008)
	reverse.emission = Color(0.9,0.96,1)
	front.emission = Color(0.79,0.91,1)
	var wheel_materials := {}
	var liners := MultiMesh.new()
	liners.transform_format = MultiMesh.TRANSFORM_3D
	liners.mesh = _arch_liner()
	liners.instance_count = 4
	var arches := MultiMeshInstance3D.new()
	arches.name = "Liners"
	arches.multimesh = liners
	body.add_child(arches)
	arches.visible = not hatch
	for id in ["FL","FR","RL","RR"]:
		var hub := car.get_node("Wheel"+id) as Node3D
		var brake := model.get_node("Brake"+id) as Node3D
		var rim := model.get_node("Rim"+id) as MeshInstance3D
		rim.lod_bias = 0.42 if mobile else 2.0
		var is_front: bool = id.begins_with("F")
		var side := -1.0 if id.ends_with("L") else 1.0
		var radius: float = GEOMETRY.data.front_radius if is_front else GEOMETRY.data.rear_radius
		var center := Vector3((0.50 if is_front else 0.665)*side,radius,
			GEOMETRY.data.wheelbase*(-0.5 if is_front else 0.5))
		var basis := Basis(Vector3.UP,PI if side < 0 else 0.0)
		basis.x *= 1.51 if is_front else 1.0
		liners.set_instance_transform(hubs.size(),Transform3D(basis,center))
		_finish_wheel(rim,wheel_materials)
		rim.reparent(hub,false)
		brake.reparent(car,false)
		hubs.append(hub)
		brakes.append(brake)
	model.free()
	for side in [-1,1]:
		var beam := SpotLight3D.new()
		body.add_child(beam)
		beam.position = Vector3(side*0.613,0.622,-2.14)
		if hatch: beam.position = Vector3(side*0.6,0.84,-1.96)
		beam.rotation_degrees.x = -7
		beam.spot_range = 28
		beam.spot_angle = 29
		beam.light_energy = 5
		beams.append(beam)
		# Aim outwards from just behind the bumper. The vehicle faces -Z.
		var backup := SpotLight3D.new()
		backup.name = "ReverseLeft" if side < 0 else "ReverseRight"
		backup.position = Vector3(side * 0.53, 0.86, 2.08)
		if hatch: backup.position = Vector3(side*0.79,0.75,1.88)
		backup.rotation_degrees = Vector3(-19, 180 + side * 9, 0)
		backup.light_color = Color("edf5ff")
		backup.light_energy = 2.5
		backup.spot_range = 8.0
		backup.spot_angle = 40.0
		backup.spot_angle_attenuation = 0.62
		backup.spot_attenuation = 0.65
		body.add_child(backup)
		reverse_beams.append(backup)
	update_lamps({},false)
	_physics_process(0)

func _arch_liner() -> ArrayMesh:
	# Inboard shield and curved liner, fixed to the chassis above the tire.
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color("101216")
	rubber.roughness = 0.97
	rubber.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(rubber)
	var outer := Vector3.RIGHT*0.292
	var a := Vector3.ZERO
	var lip := Vector3.ZERO
	var first := Vector3.ZERO
	for i in 33:
		var angle := lerpf(-2.16,2.16,i/32.0)
		var b := Vector3(0,cos(angle),sin(angle))*0.458
		var edge := b+outer
		if i == 0:
			first = b
		# Tuck the skirt ends inside the painted arch at sill height.
		if edge.y < -0.19:
			edge.x -= 0.018
			edge.y = -0.220
			edge.z = signf(edge.z)*0.419
		if i > 0:
			for point in [Vector3.ZERO,a,b,a,lip,b,b,lip,edge]:
				surface.add_vertex(point)
		a = b
		lip = edge
	# Close the lower inboard opening behind the spokes.
	for i in 16:
		var angle := lerpf(2.16,TAU-2.16,(i+1)/16.0)
		var b := Vector3(0,cos(angle),sin(angle))*0.334
		b.y = maxf(b.y,-0.26)
		if i == 15:
			b = first
		for point in [Vector3.ZERO,a,b]:
			surface.add_vertex(point)
		a = b
	surface.generate_normals()
	surface.index()
	return surface.commit()

func _finish_wheel(rim: MeshInstance3D, materials: Dictionary) -> void:
	for i in rim.mesh.get_surface_count():
		var source: StandardMaterial3D = rim.mesh.surface_get_material(i)
		var key := source.resource_name
		if not materials.has(key):
			match key:
				"Sport_Tire_Rubber":
					var tire := ShaderMaterial.new()
					tire.shader = preload("res://vehicles/unbound/view/rubber.gdshader")
					materials[key] = tire
				"Sport_Graphite","Sport_Steel":
					var metal := source.duplicate() as StandardMaterial3D
					var alloy := key == "Sport_Graphite"
					metal.albedo_color = Color("68727f") if alloy else Color("c2bbaf")
					metal.metallic = 0.88
					metal.roughness = 0.31 if alloy else 0.39
					metal.clearcoat_enabled = alloy
					metal.clearcoat = 0.48
					metal.clearcoat_roughness = 0.17
					materials[key] = metal
				_: continue
		rim.set_surface_override_material(i,materials[key])

func update_lamps(data: Dictionary, headlights: bool) -> void:
	var braking: bool = data.get("braking",false)
	var reversing: bool = data.get("gear",1) < 0
	var state := int(braking) | (int(reversing) << 1) | (int(headlights) << 2)
	var changed := state ^ _lamp_state
	if changed & 5:
		rear.emission_energy_multiplier = 5.0 if braking else (0.30 if headlights else 0.0)
		rear_lamps_changed.emit(braking or headlights, braking)
	if changed & 2:
		reverse.emission_energy_multiplier = 4.5 if reversing else 0.0
		for beam in reverse_beams:
			beam.visible = reversing
	if changed & 4:
		front.emission_energy_multiplier = 3.5 if headlights else 0.9
		for beam in beams:
			beam.visible = headlights
	_lamp_state = state

func _physics_process(_delta: float) -> void:
	if steering_wheel:
		steering_wheel.basis = Basis(Vector3(0,0.36,0.933).normalized(),-chassis.steering*5.0)
	# Hub X survives wheel spin, so the caliper follows steering alone.
	for i in hubs.size():
		var axis := hubs[i].basis.x
		brakes[i].position = hubs[i].position
		brakes[i].rotation.y = atan2(-axis.z,axis.x)
