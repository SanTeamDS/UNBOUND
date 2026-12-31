extends RefCounted
## RC12 1bd359f. Install before _ready, never on a running chassis.
static func use_rc12(body: RigidBody3D) -> void:
	assert(not body.is_inside_tree())
	var spec: Resource = body.get("spec").duplicate()
	if spec.hatch:
		spec.anti_roll = 5700.0
	elif not spec.offroad:
		spec.frequency = Vector2(1.62, 1.73)
		spec.anti_roll = 10800.0
		spec.front_roll_share = 0.57
	body.set_script(preload("VehicleController.gd"))
	body.set("spec", spec)
