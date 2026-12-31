extends Node3D

const CABIN = preload("res://vehicles/unbound/view/sport97_cabin.glb")
const WHEEL = preload("res://vehicles/unbound/view/sport97_steering.glb")
var car: RigidBody3D
var shell_mesh: MeshInstance3D
var body_lod: float
var glass: StandardMaterial3D
var wheel: Node3D
var instruments := Node3D.new()
var needles: Array[Node3D] = []
var speed: Label3D
var gear: Label3D
var revs: Label3D
var data := {}
var strip := MultiMesh.new()
var bars: Array[MeshInstance3D] = []
var finishes := {}
var clock := 0.0
var _cabin: MeshInstance3D
var _full: Mesh
var _front: Mesh
var _rear: AABB

func setup(vehicle: RigidBody3D, windows: StandardMaterial3D, shell: MeshInstance3D) -> void:
	car = vehicle
	glass = windows
	shell_mesh = shell
	body_lod = shell.lod_bias
	var interior := CABIN.instantiate()
	add_child(interior)
	_cabin = interior.get_node_or_null("Cabin")
	if _cabin and _cabin.mesh.has_meta("driver_front"):
		_full = _cabin.mesh
		_front = _full.get_meta("driver_front")
		_rear = _full.get_meta("driver_rear_bounds")
	var column := Node3D.new()
	add_child(column)
	column.position = Vector3(-0.3471, 0.94251, 0.00881)
	column.rotation.x = -0.283
	wheel = WHEEL.instantiate()
	column.add_child(wheel)
	for part in find_children("*","MeshInstance3D",true,false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.lod_bias = 0.25
		var overrides := {}
		for i in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(i) as StandardMaterial3D
			if not source or source.emission_enabled or source.resource_name.contains("Silver"):
				continue
			var mat := ShaderMaterial.new()
			mat.shader = preload("res://vehicles/unbound/view/trim.gdshader")
			mat.set_shader_parameter("finish",source.albedo_color)
			mat.set_shader_parameter("metal",source.metallic)
			mat.set_shader_parameter("rough",source.roughness)
			mat.set_shader_parameter("leather",source.resource_name in ["C8 | Graphite hide","C8 | Saffron","C8 | Microfibre"])
			overrides[i] = mat
		finishes[part] = overrides
	add_child(instruments)
	instruments.visible = false
	var orange := StandardMaterial3D.new()
	orange.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	orange.albedo_color = Color(1.6,0.12,0.014)
	for x in [-0.32485,-0.21449,-0.43521]:
		var pivot := Node3D.new()
		instruments.add_child(pivot)
		pivot.position = Vector3(x,0.96832,-0.142)
		var bar := MeshInstance3D.new()
		var shape := BoxMesh.new()
		var size := 0.054 if needles.is_empty() else 0.023
		shape.size = Vector3(0.0026,size,0.001)
		bar.mesh = shape
		bar.material_override = orange
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(bar)
		bar.position.y = size*0.5
		needles.append(pivot)
	speed = _label(Vector3(-0.32485,0.994,-0.140),0.00029)
	gear = _label(Vector3(-0.32485,0.955,-0.140),0.0002)
	_label(Vector3(-0.32485,0.981,-0.140),0.00012).text = "km/h"
	revs = _label(Vector3(0.068,0.955,-0.190),0.00021)
	for i in 3:
		_label(Vector3(-0.097,0.979+i*0.02314,-0.190),0.00014).text = ["BRK","GAS","RPM"][i]
		var fill := MeshInstance3D.new()
		fill.mesh = BoxMesh.new()
		fill.mesh.size = Vector3(0.089,0.0045,0.001)
		fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fill.material_override = orange if i == 1 else orange.duplicate()
		if i != 1:
			fill.material_override.albedo_color = Color("ccedff")
		fill.position = Vector3(0,0.9701+i*0.02314,-0.190)
		instruments.add_child(fill)
		bars.append(fill)
	var lights := MultiMeshInstance3D.new()
	var led := BoxMesh.new()
	led.size = Vector3(0.0062,0.009,0.001)
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.vertex_color_use_as_albedo = true
	led.material = lit
	strip.transform_format = MultiMesh.TRANSFORM_3D
	strip.use_colors = true
	strip.mesh = led
	strip.instance_count = 25
	for i in 25:
		strip.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3((i-12)*0.0094,1.049,-0.191)))
		strip.set_instance_color(i,Color("ff5922") if i >= 20 else Color("92defa"))
	lights.multimesh = strip
	lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instruments.add_child(lights)

func _label(at: Vector3, scale_px: float) -> Label3D:
	var label := Label3D.new()
	instruments.add_child(label)
	label.position = at
	label.font_size = 64
	label.pixel_size = scale_px
	label.outline_size = 0
	label.modulate = Color(0.75,1,1.3)
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return label

# Only World opts in. Its mirrors exclude the vehicle and its reflection
# probe sees scenery only. Test the whole discarded region in camera space.
func update_driver_view(eye: Camera3D) -> void:
	if not _front:
		return
	var target := _full
	if eye and eye.is_current() and glass and glass.albedo_color.a < 0.3:
		var local := eye.get_camera_transform().affine_inverse() * _cabin.get_global_transform_interpolated()
		var behind: AABB = local * _rear
		# Positive Z is behind the eye. Hysteresis stays on the safe side.
		if behind.position.z > (0.01 if _cabin.mesh == _front else 0.035):
			target = _front
	if target != _cabin.mesh:
		_cabin.mesh = target
		if instruments.visible:
			for i in finishes[_cabin]:
				_cabin.set_surface_override_material(i, finishes[_cabin][i])

func _process(dt: float) -> void:
	# DriveCamera already signals cabin entry by changing this vehicle's glass.
	var active := glass != null and glass.albedo_color.a < 0.3
	if active != instruments.visible:
		instruments.visible = active
		shell_mesh.lod_bias = 2.0 if active else body_lod
		for part in finishes:
			for i in finishes[part]:
				part.set_surface_override_material(i, finishes[part][i] if active else null)
			part.lod_bias = 8.0 if active else 0.25
		clock = 0
	if not active:
		return
	clock -= dt
	if clock > 0:
		return
	clock = 0.05
	if car.has_method("write_dashboard"):
		car.call("write_dashboard",data)
	elif car.has_method("get_telemetry"):
		data = car.call("get_telemetry")
	var kmh := float(data.get("speed_kmh",0))
	var rpm := float(data.get("rpm",0))
	var ratio := int(data.get("gear",0))
	speed.text = "%03d" % roundi(kmh)
	gear.text = "R" if ratio < 0 else ("N" if ratio == 0 else str(ratio))
	strip.visible_instance_count = clampi(roundi(rpm/320.0),0,25)
	revs.text = "%s   /   %04d" % [gear.text, roundi(rpm)]
	var gas := float(car.get("drive")) if "drive" in car else 0.0
	var brake := float(car.get("service")) if "service" in car else 0.0
	var values := [rpm/8000.0,gas,brake]
	for i in 3:
		var fraction := clampf(float(values[2-i]),0,1)
		bars[i].visible = fraction > 0.001
		bars[i].scale.x = maxf(0.001,fraction)
		bars[i].position.x = -0.11748 + 0.0445*fraction
		needles[i].rotation.z = 2.34 - 4.68*clampf(values[i],0,1)

func _physics_process(_dt: float) -> void:
	if "steering" in car:
		wheel.rotation.z = -float(car.get("steering"))*5.0
