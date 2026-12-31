extends RefCounted
## Additive R4 motion, in the same +Z facing model frame as native_gait.
## The input pose is a fresh ground sample, never the previous output.
const JOINTS := ["Spine", "Chest", "Neck", "Head", "LeftShoulder", "RightShoulder"]
var ids := PackedInt32Array()
var frames: Array[Quaternion] = []
var effort := 0.0
var breath_phase := 0.0
var gaze := 0.0
var weight := 0.0

func configure(sk: Skeleton3D) -> void:
	ids.clear()
	frames.clear()
	for joint in JOINTS:
		var id := sk.find_bone(joint)
		if id < 0:
			return
		ids.append(id)
		var parent := sk.get_bone_parent(id)
		frames.append(sk.get_bone_global_rest(parent).basis.orthonormalized().get_rotation_quaternion())

func _add(q: Array[Quaternion], slot: int, angles: Vector3) -> void:
	var basis := frames[slot]
	var delta := basis.inverse() * Quaternion.from_euler(angles * weight) * basis
	q[ids[slot]] = (delta * q[ids[slot]]).normalized()

func apply(pose: Dictionary, dt: float, speed: float, turn: float, gait, allowed: bool) -> void:
	if ids.size() != JOINTS.size():
		return
	var moving := smoothstep(.12, 1.65, speed)
	var exertion := smoothstep(1.3, 6.2, speed) if allowed else 0.0
	effort = lerpf(effort, exertion, 1.0-exp(-dt*(.95 if exertion > effort else .32)))
	breath_phase = fposmod(breath_phase + dt*TAU*lerpf(.235, .54, effort), TAU)
	if not allowed:
		gaze = 0.0
		weight = 0.0
		return
	weight = move_toward(weight, 1.0, dt*6.0)
	gaze = lerpf(gaze, clampf(turn*.095, -.18, .18), 1.0-exp(-dt*12.0))
	var q: Array[Quaternion] = pose.rotations
	# Native gait already pitched the spine. Add a smaller, distributed
	# response and counter-rotate the neck to steady the visual horizon.
	var lean: Vector3 = gait._lean
	var inhale := sin(breath_phase) + .13*sin(2.0*breath_phase)
	var breath := inhale * deg_to_rad(.55 + .48*effort) * (1.0-.45*moving)
	var stride := sin(TAU*gait.phase) * moving
	var lift := breath*.83
	var swing := stride*deg_to_rad(.65+.55*effort)
	_add(q, 0, lean*.18)
	_add(q, 1, lean*Vector3(.42,.3,.38) + Vector3(-breath,0,0))
	_add(q, 2, Vector3(-lean.x*.54 + breath*.6, gaze*.55, -lean.z*.58))
	_add(q, 3, Vector3(-lean.x*.31 + breath*.25, gaze*.45, -lean.z*.32))
	_add(q, 4, Vector3(0, swing*.5, lift+swing))
	_add(q, 5, Vector3(0, swing*.5, -lift+swing))
