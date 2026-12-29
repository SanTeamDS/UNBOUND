extends MeshInstance3D
## Indirect occlusion under the chassis. Reuse suspension contacts, no ray casts.
var body: RigidBody3D
var footprint := Vector2.ZERO

func attach(vehicle: RigidBody3D) -> void:
	body = vehicle
	name = "ChassisOcclusion"
	top_level = true
	visible = false
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	gi_mode = GI_MODE_DISABLED
	visibility_range_end = 48.0
	var plane := PlaneMesh.new()
	footprint = Vector2((body.spec.front_track+body.spec.rear_track)*0.25,body.spec.wheelbase*0.5)
	plane.size = 2.0*(footprint+Vector2(0.65,1.0))
	var mat := ShaderMaterial.new()
	mat.shader = preload("chassis_occlusion.gdshader")
	mat.set_shader_parameter("half_axles",footprint)
	plane.material = mat
	mesh = plane
	body.add_child(self)

func _physics_process(_dt: float) -> void:
	if body.wheels.size()!=4 or body.global_basis.y.y < 0.85:
		hide()
		return
	var center := Vector3.ZERO
	var up := Vector3.ZERO
	for wheel in body.wheels:
		if not wheel.grounded:
			hide()
			return
		center += wheel.contact_point
		up += wheel.normal
	center *= 0.25
	up = up.normalized()
	# Avoid projecting a floating sheet across steps or a curb.
	for wheel in body.wheels:
		if absf(up.dot(wheel.contact_point-center)) > 0.03:
			hide()
			return
	var right := up.cross(body.global_basis.z).normalized()
	global_transform = Transform3D(Basis(right,up,right.cross(up)),center+up*0.024)
	if not visible:
		reset_physics_interpolation()
		show()
