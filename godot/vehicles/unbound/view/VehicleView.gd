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
var _rest_pose_synced := false
var chassis: RigidBody3D
var _finishes: Array[ShaderMaterial] = []
var _amber_pass: ShaderMaterial
var _glass: StandardMaterial3D
static var _film: WeakRef
static var _prisms: WeakRef

# A repeating moulded cell for lamps without UVs. Mips merge distant cells.
static func _lens_texture() -> ImageTexture:
	var texture: ImageTexture = _prisms.get_ref() if _prisms else null
	if not texture:
		var cell := Image.create(32,32,false,Image.FORMAT_RGB8)
		for y in 32:
			for x in 32:
				var u := (x + 0.5) / 32.0
				var v := (y + 0.5) / 32.0
				var rib := sin(PI*u)*sin(PI*v)
				var intensity := 0.56 + 0.44*sqrt(rib)
				cell.set_pixel(x,y,Color(intensity,intensity,intensity))
		cell.generate_mipmaps()
		texture = ImageTexture.create_from_image(cell)
		_prisms = weakref(texture)
	return texture

# One mipmapped, single-channel film shared by the vehicles. Glass lacks UVs.
static func _glass_film() -> ImageTexture:
	var texture: ImageTexture = _film.get_ref() if _film else null
	if not texture:
		var noise := FastNoiseLite.new()
		noise.seed = 1597
		noise.frequency = 0.085
		var field := noise.get_seamless_image(128,128)
		field.convert(Image.FORMAT_R8)
		field.generate_mipmaps()
		texture = ImageTexture.create_from_image(field)
		_film = weakref(texture)
	return texture

var _detail := 1
var _dirt := 0.0
var _base_dirt := 0.0
var _runtime_dirt := 0.0
var _water := -1.0
var rain_rate := 0.0
var _paint_speed := -1.0

func apply_finish(detail: int, dirt: float) -> void:
	_detail = clampi(detail, 0, 2)
	_base_dirt = clampf(dirt, 0.0, 1.0)
	_dirt = clampf(_base_dirt + _runtime_dirt, 0.0, 1.0)
	if not paint.shader:
		return
	for mat in _finishes:
		mat.set_shader_parameter("surface_detail", _detail)
		mat.set_shader_parameter("dirt", _dirt)
	if cockpit:
		for overrides in cockpit.finishes.values():
			for mat in overrides.values():
				mat.set_shader_parameter("surface_detail", _detail)
	# Keep the original single material and lamp switching for every light.
	var prism := _lens_texture() if _detail > 0 else null
	for lens: StandardMaterial3D in [front, rear, reverse]:
		if lens and lens.emission_texture != prism:
			lens.uv1_triplanar = prism != null
			lens.uv1_scale = Vector3(44,72,44) if prism else Vector3.ONE
			# ADD would wash the red stop lamps out to white.
			lens.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY if prism else BaseMaterial3D.EMISSION_OP_ADD
			lens.emission_texture = prism
			lens.albedo_texture = prism
	_water = -1.0
	_sync_water()

func update_contamination(dt: float, speed: float, wetness: float) -> void:
	# Deposit per metre of loaded wheel travel. Rain can rinse a parked car.
	var pickup := 0.0
	if speed > 0.5 and is_instance_valid(chassis) and "wheels" in chassis:
		for wheel in chassis.wheels:
			if wheel.grounded and wheel.load_n >= 100.0 and wheel.surface != "ice":
				pickup += 0.00030 if wheel.paved else 0.0012
		pickup *= speed * (1.0 + wetness * 0.65) / maxf(chassis.wheels.size(), 1)
	var wash := rain_rate * (0.014 + minf(speed, 40.0) * 0.0004)
	_runtime_dirt = clampf(_runtime_dirt + (pickup - wash) * dt, 0.0, 0.72)
	var effective := minf(1.0, _base_dirt + _runtime_dirt)
	if effective == _dirt or (absf(effective - _dirt) < 0.001 and _runtime_dirt > 0.0 and _runtime_dirt < 0.72 and effective < 1.0):
		return
	_dirt = effective
	for mat in _finishes:
		mat.set_shader_parameter("dirt", _dirt)
	_sync_glass()

func _sync_water() -> void:
	# DrivingLab already animates this parameter while the pavement dries.
	var value = paint.get_shader_parameter("wetness")
	var water := float(value) if value != null else 0.0
	if water == _water:
		return
	_water = water
	for mat in _finishes:
		if mat != paint:
			mat.set_shader_parameter("wetness", water)
	_sync_glass()

func _sync_glass() -> void:
	var water := _water
	# DriveCamera owns the window alpha, including transitions into the cabin.
	if _glass:
		var film := _detail == 2
		if film != _glass.uv1_triplanar:
			_glass.uv1_triplanar = film
			_glass.uv1_scale = Vector3(1.6,0.64,1.6) if film else Vector3.ONE
			_glass.roughness_texture = _glass_film() if film else null
			_glass.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		# Compensate for the mid-grey mean of the roughness field.
		_glass.roughness = (0.075 + _dirt * 0.13 - water * 0.035)*(1.95 if film else 1.0)
		_glass.clearcoat_enabled = _detail > 0
		_glass.clearcoat = 0.32 + water * 0.29 - _dirt * 0.23
		_glass.clearcoat_roughness = 0.08 + _dirt * 0.09 - water * 0.04
		_glass.metallic_specular = 0.54 + water * 0.09 - _dirt * 0.08

func _hardware(source: StandardMaterial3D, cabin := false, coated := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://vehicles/unbound/view/hardware.gdshader")
	mat.set_shader_parameter("finish",source.albedo_color)
	mat.set_shader_parameter("metal",source.metallic)
	mat.set_shader_parameter("rough",source.roughness)
	mat.set_shader_parameter("reflectance",source.metallic_specular)
	mat.set_shader_parameter("coated",coated)
	mat.set_shader_parameter("cabin",cabin)
	mat.set_shader_parameter("leather",source.resource_name in ["Sport_Upholstery","Sport_Saffron",
		"HD_M_Cabin_charcoal_vinyl","HD_M_Graphite_woven_upholstery","Cabin | grained charcoal","Cabin | anthracite"])
	_finishes.append(mat)
	return mat

func _interior(part: MeshInstance3D, i: int, shared: Dictionary) -> void:
	var source := part.mesh.surface_get_material(i) as StandardMaterial3D
	if not source:
		return
	var key := source.resource_name
	if source.albedo_texture:
		if not shared.has(key):
			var printed := source.duplicate() as StandardMaterial3D
			printed.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			shared[key] = printed
	elif not source.emission_enabled and (key.begins_with("Cabin |") or key in [
			"Sport_Upholstery","Sport_Saffron","HD_M_Cabin_charcoal_vinyl","HD_M_Interior_satin_metal",
			"HD_M_Graphite_woven_upholstery","HD_M_Seat_centre_tweed","HD_M_Interior_rubber"]):
		if not shared.has(key):
			shared[key] = _hardware(source,true)
	else:
		return
	part.set_surface_override_material(i,shared[key])

func attach(car: RigidBody3D) -> void:
	chassis = car
	var windows: StandardMaterial3D
	var hatch: bool = "spec" in car and car.spec.hatch
	var offroad: bool = "spec" in car and car.spec.offroad
	var scene: PackedScene = load("res://vehicles/unbound/view/hatch.glb") if hatch else MODEL
	if offroad: scene = load("res://vehicles/unbound/view/offroad.glb")
	var model := scene.instantiate()
	for part in model.get_children():
		part.owner = null
	var body := car.get_node("VisualBody")
	if offroad:
		body.scale = car.spec.model_scale
	var shell: MeshInstance3D = model.get_node("Shell")
	# Keep the curved panels intact at chase distance. Distant cars still use mesh LODs.
	var mobile := RenderingServer.get_current_rendering_method() != "forward_plus"
	shell.lod_bias = 0.32 if mobile else 3.0
	shell.reparent(body, false)
	paint.shader = preload("res://vehicles/unbound/view/paint.gdshader")
	_finishes.append(paint)
	paint.set_shader_parameter("hatch",hatch)
	paint.set_shader_parameter("offroad",offroad)
	var amber_surfaces: Array[int] = []
	var shared := {}
	for i in shell.mesh.get_surface_count():
		var source := shell.mesh.surface_get_material(i)
		var key := source.resource_name
		if hatch:
			key = {"HD_M_Paint":"Sport_Paint","HD_M_Red_optical_polycarbonate":"Sport_Signal",
				"HD_M_Clear_rear_optical_polycarbonate":"Sport_Reverse","HD_M_Precision_pressed_optical_glass":"Sport_Daylight",
				"HD_M_Clear_automotive_glass":"Sport_Automotive_Glass"}.get(key,key)
		if key in ["HD_M_Amber_optical_polycarbonate", "AmberTrim"]:
			amber_surfaces.append(i)
			continue
		if key == "Sport_Paint":
			shell.set_surface_override_material(i, paint)
			continue
		if key in ["Sport_Satin_Polymer","HD_M_Exterior_satin_polymer","HD_M_Bumper_graphite_polypropylene","Basalt","Sport_Steel","TrailSilver","HD_M_Lock_stainless_steel","EPDM","HD_M_Window_EPDM_rubber"]:
			if not shared.has(key):
				var trim := source.duplicate() as StandardMaterial3D
				var polished := key in ["Sport_Steel","TrailSilver","HD_M_Lock_stainless_steel"]
				var seal := key in ["EPDM","HD_M_Window_EPDM_rubber"]
				trim.metallic = 0.92 if polished else 0.0
				trim.roughness = 0.23 if polished else (0.78 if seal else 0.42)
				trim.metallic_specular = 0.51 if polished else (0.24 if seal else 0.36)
				shared[key] = _hardware(trim)
			shell.set_surface_override_material(i,shared[key])
			continue
		if key not in ["Sport_Signal","Sport_Reverse","Sport_Daylight","Sport_Automotive_Glass","Sport_Prism"]:
			_interior(shell,i,shared)
			continue
		if shared.has(key):
			shell.set_surface_override_material(i,shared[key])
			continue
		var mat := source.duplicate() as StandardMaterial3D
		shared[key] = mat
		match key:
			"Sport_Signal":
				rear = mat
				mat.albedo_color = Color("650410")
			"Sport_Reverse":
				reverse = mat
				mat.albedo_color = Color("40505e")
			"Sport_Daylight":
				front = mat
				mat.albedo_color = Color("82929e")
			"Sport_Automotive_Glass":
				windows = mat
				_glass = mat
				# The depth prepass makes panes opaque to headlights. Separate
				# shadow coverage from the camera-dependent cockpit tint.
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				var pane_shadow := ShaderMaterial.new()
				pane_shadow.shader = preload("res://vehicles/unbound/view/glass_shadow.gdshader")
				mat.next_pass = pane_shadow
				mat.albedo_color = Color(0.054,0.083,0.084,0.54)
				mat.roughness = 0.075
				mat.metallic_specular = 0.54
				mat.clearcoat_enabled = true
				mat.clearcoat = 0.32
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
	# Preserve the original material instances on the independently partitioned
	# Sport driver door. Closed geometry is the baseline; no new paint/glass shader.
	var door_shell := shell.get_node_or_null("DoorLeftPivot/DoorLeftShell") as MeshInstance3D
	if door_shell != null:
		door_shell.lod_bias = shell.lod_bias
		for i in door_shell.mesh.get_surface_count():
			var door_name: String = door_shell.mesh.surface_get_material(i).resource_name
			for k in shell.mesh.get_surface_count():
				if shell.mesh.surface_get_material(k).resource_name == door_name:
					var shared_override := shell.get_surface_override_material(k)
					if shared_override != null:
						door_shell.set_surface_override_material(i, shared_override)
					break
	if not amber_surfaces.is_empty():
		body.child_entered_tree.connect(_bind_indicator_group.bind(shell, amber_surfaces))
	if not hatch and not offroad:
		cockpit = Cockpit.new()
		body.add_child(cockpit)
		cockpit.setup(car,windows,shell)
	else:
		steering_wheel = model.get_node("Steering")
		steering_wheel.reparent(body,false)
		if offroad: model.get_node("Displays").reparent(body,false)
		for part in body.find_children("*","MeshInstance3D",true,false):
			if part != shell and part.mesh:
				for i in part.mesh.get_surface_count():
					_interior(part,i,shared)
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
	arches.visible = not hatch and not offroad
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
		if offroad:
			var wheel_scale := Vector3.ONE * float(car.spec.model_scale.y)
			rim.scale = wheel_scale
			brake.scale = wheel_scale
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
		if offroad: beam.position = Vector3(side*0.76,1.39,-2.36)
		beam.rotation_degrees.x = -7
		beam.spot_range = 28
		beam.shadow_enabled = true
		beam.shadow_blur = 1.05
		beam.light_specular = 0.32
		beam.spot_angle = 29
		beam.light_energy = 5
		beams.append(beam)
		# Aim outwards from just behind the bumper. The vehicle faces -Z.
		var backup := SpotLight3D.new()
		backup.name = "ReverseLeft" if side < 0 else "ReverseRight"
		backup.position = Vector3(side * 0.53, 0.86, 2.08)
		if hatch: backup.position = Vector3(side*0.79,0.75,1.88)
		if offroad: backup.position = Vector3(side*0.88,1.38,2.17)
		backup.rotation_degrees = Vector3(-19, 180 + side * 9, 0)
		backup.light_color = Color("edf5ff")
		backup.light_energy = 2.5
		backup.spot_range = 8.0
		backup.shadow_enabled = true
		backup.shadow_blur = 1.05
		backup.light_specular = 0.32
		backup.spot_angle = 40.0
		backup.spot_angle_attenuation = 0.62
		backup.spot_attenuation = 0.65
		body.add_child(backup)
		reverse_beams.append(backup)
	apply_finish(_detail, _base_dirt)
	update_lamps({},false)
	_physics_process(0)

# RoadLights adds its groups after attach(). Retain its blink timing, HUD and
# cancellation logic. Parked cars without those groups keep the source material.
func _bind_indicator_group(group: Node, shell: MeshInstance3D, surfaces: Array[int]) -> void:
	if group.name not in [&"SignalLeft", &"SignalRight"]:
		return
	if not _amber_pass:
		_amber_pass = ShaderMaterial.new()
		_amber_pass.shader = preload("res://vehicles/unbound/view/amber_lens.gdshader")
		_amber_pass.render_priority = 1
		var lens := shell.get_active_material(surfaces[0]).duplicate() as StandardMaterial3D
		# Keep the amber lens distinguishable from its lit state in direct sun.
		lens.albedo_color = lens.albedo_color.darkened(0.35)
		lens.next_pass = _amber_pass
		for surface in surfaces:
			shell.set_surface_override_material(surface, lens)
	var parameter := &"left_on" if group.name == &"SignalLeft" else &"right_on"
	group.visibility_changed.connect(_sync_indicator.bind(group, parameter))
	_sync_indicator(group, parameter)
	# Suppress the generic floating strips on models with authored lenses.
	group.child_entered_tree.connect(func(child: Node):
		if child is MeshInstance3D:
			child.hide()
	)

func _sync_indicator(group: Node3D, parameter: StringName) -> void:
	_amber_pass.set_shader_parameter(parameter, group.visible)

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
				"Sport_Tire_Rubber","TrailRubber","HD_M_Tire_rubber":
					var tire := ShaderMaterial.new()
					tire.shader = preload("res://vehicles/unbound/view/rubber.gdshader")
					tire.set_shader_parameter("radius",chassis.spec.front_radius if chassis and "spec" in chassis else 0.4317)
					materials[key] = tire
					_finishes.append(tire)
				"Sport_Graphite","Sport_Steel","HD_M_Machined_wheel_alloy","RimGrey","Alloy":
					var metal := source.duplicate() as StandardMaterial3D
					var alloy := key != "Sport_Steel"
					if key.begins_with("Sport_"): metal.albedo_color = Color("51555a") if alloy else Color("c2bbaf")
					if key == "HD_M_Machined_wheel_alloy":
						metal.albedo_color = Color("929699")
					metal.metallic = 0.88
					metal.roughness = 0.225 if alloy else 0.36
					materials[key] = _hardware(metal,false,alloy)
				_: continue
		rim.set_surface_override_material(i,materials[key])

func update_lamps(data: Dictionary, headlights: bool) -> void:
	var braking: bool = data.get("braking",false)
	var reversing: bool = data.get("gear",1) < 0
	var state := int(braking) | (int(reversing) << 1) | (int(headlights) << 2)
	var changed := state ^ _lamp_state
	if changed & 5:
		rear.emission_energy_multiplier = 2.8 if braking else (0.30 if headlights else 0.0)
		rear_lamps_changed.emit(braking or headlights, braking)
	if changed & 2:
		reverse.emission_energy_multiplier = 4.5 if reversing else 0.0
		for beam in reverse_beams:
			beam.visible = reversing
	if changed & 4:
		front.emission_energy_multiplier = 3.5 if headlights else 0.36
		for beam in beams:
			beam.visible = headlights
	_lamp_state = state

func _physics_process(_delta: float) -> void:
	if paint.shader:
		_sync_water()
		if is_instance_valid(chassis):
			var speed := chassis.linear_velocity.length()
			if absf(speed - _paint_speed) >= 0.1 or (speed == 0.0 and _paint_speed != 0.0):
				paint.set_shader_parameter("vehicle_speed", speed)
				_paint_speed = speed
			update_contamination(_delta, speed, _water)
	# Keep the first stationary pose and refresh immediately on wake.
	# Weather and paint above remain live while Jolt sleeps.
	if chassis.sleeping and _rest_pose_synced:
		return
	_rest_pose_synced = chassis.sleeping
	if steering_wheel:
		steering_wheel.basis = Basis(Vector3(0,0.36,0.933).normalized(),-chassis.steering*5.0)
	# Hub X survives wheel spin, so the caliper follows steering alone.
	for i in hubs.size():
		var axis := hubs[i].basis.x
		brakes[i].position = hubs[i].position
		brakes[i].rotation.y = atan2(-axis.z,axis.x)
