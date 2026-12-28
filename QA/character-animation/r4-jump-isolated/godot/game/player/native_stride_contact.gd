extends RefCounted
## Horizontal-only contact correction. Pose input is refreshed from authored tracks
## each frame. No changes to the collision body, chain lengths, ankle orientation,
## vertical clearance, or knee bend plane. Terrain IK still owns elevation.

const MAX_SHIFT := .055
const MIN_DT := .00001
const SIDES := ["Left", "Right"]

class Foot:
	var hip := -1
	var knee := -1
	var ankle := -1
	var toe := -1
	var heel_local := Vector3.ZERO
	var ball_local := Vector3.ZERO
	var anchor := Vector3.ZERO
	var applied := Vector3.ZERO
	var has_previous := false
	var locked := false
	var ball := false
	var confidence := 0.0
	var last_heel := Vector3.ZERO
	var last_ball := Vector3.ZERO
	var heel_velocity := Vector3.ZERO
	var ball_velocity := Vector3.ZERO

var feet: Array[Foot] = []
var prior_origin := Vector3.ZERO
var initialized := false
var filtered_turn := 0.0

func configure(sk: Skeleton3D) -> void:
	feet.clear()
	for side in SIDES:
		var f := Foot.new()
		f.hip = sk.find_bone(side + "UpperLeg")
		f.knee = sk.find_bone(side + "LowerLeg")
		f.ankle = sk.find_bone(side + "Foot")
		f.toe = sk.find_bone(side + "Toes")
		if mini(mini(f.hip, f.knee), mini(f.ankle, f.toe)) >= 0:
			var a := sk.get_bone_global_rest(f.ankle)
			var b := sk.get_bone_global_rest(f.toe)
			var along := b.origin - a.origin
			along.y = 0.0
			along = along.normalized()
			# Define two markers on the natural sole in the native standing pose.
			# They roll with their measured bone rather than assuming a flat ankle.
			var heel := a.origin - along * .035
			var ball := b.origin
			heel.y = .008
			ball.y = .008
			f.heel_local = a.affine_inverse() * heel
			f.ball_local = b.affine_inverse() * ball
		feet.append(f)
	reset()

func reset() -> void:
	initialized = false
	filtered_turn = 0.0
	for f in feet:
		f.has_previous = false
		f.locked = false
		f.confidence = 0.0
		f.applied = Vector3.ZERO
		f.heel_velocity = Vector3.ZERO
		f.ball_velocity = Vector3.ZERO

func contacts() -> Array[float]:
	var result: Array[float] = [0.0, 0.0]
	for i in feet.size(): result[i] = feet[i].confidence
	return result

func _horizontal(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _aim_segment(sk: Skeleton3D, id: int, from: Vector3, to: Vector3) -> void:
	if from.length_squared() < .000001 or to.length_squared() < .000001: return
	var world_q := sk.get_bone_global_pose(id).basis.orthonormalized().get_rotation_quaternion()
	var parent_q := sk.get_bone_global_pose(sk.get_bone_parent(id)).basis.orthonormalized().get_rotation_quaternion()
	var swing := Quaternion(from.normalized(), to.normalized())
	sk.set_bone_pose_rotation(id, (parent_q.inverse() * swing * world_q).normalized())

# Geometric knee solve in the *existing* pose's bend plane. Reject corrections
# near full extension where a horizontal displacement would create knee pops.
func _solve(sk: Skeleton3D, f: Foot, local_delta: Vector3) -> void:
	if local_delta.length_squared() < .00000016: return
	var a := sk.get_bone_global_pose(f.hip).origin
	var b := sk.get_bone_global_pose(f.knee).origin
	var old_ankle := sk.get_bone_global_pose(f.ankle)
	var c := old_ankle.origin
	var u := a.distance_to(b)
	var v := b.distance_to(c)
	var reach := c-a
	var old_axis := reach.normalized()
	var pole := (b-a) - old_axis*(b-a).dot(old_axis)
	# Straight knees have an ill-conditioned bend plane. Fade before that
	# singularity instead of suddenly switching the whole correction off.
	local_delta *= smoothstep(.005, .045, pole.length())
	if local_delta.length_squared() < .00000016: return
	var target := c+local_delta
	var limit := maxf(reach.length(), u+v-.0008)
	if target.distance_squared_to(a) > limit*limit:
		# Clip along the HORIZONTAL correction vector to the leg's reachable
		# sphere. Clamping radial length instead would also move the foot in Y.
		var sq := local_delta.length_squared()
		var dot := reach.dot(local_delta)
		var frac := (-dot+sqrt(maxf(0.,dot*dot-sq*(reach.length_squared()-limit*limit))))/sq
		target = c+local_delta*clampf(frac,0.,1.)
	var axis := a.direction_to(target)
	var d := a.distance_to(target)
	pole -= axis*pole.dot(axis)
	if pole.length_squared() < .000025 or d < absf(u-v)+.003: return
	var proj := (u*u-v*v+d*d)/(2.0*d)
	var height := sqrt(maxf(0.0, u*u-proj*proj))
	var knee_target := a + axis*proj + pole.normalized()*height
	_aim_segment(sk, f.hip, b-a, knee_target-a)
	b = sk.get_bone_global_pose(f.knee).origin
	c = sk.get_bone_global_pose(f.ankle).origin
	_aim_segment(sk, f.knee, c-b, target-b)
	# Keep toe-off articulation and original shoe heading/pitch.
	var parent_q := sk.get_bone_global_pose(f.knee).basis.orthonormalized().get_rotation_quaternion()
	var original_q := old_ankle.basis.orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(f.ankle, (parent_q.inverse()*original_q).normalized())

func apply(sk: Skeleton3D, dt: float, speed: float, turn_rate: float, allowed: bool) -> void:
	if not allowed or dt <= MIN_DT or dt > .085 or not sk.is_inside_tree():
		if initialized: reset()
		return
	var xf := sk.global_transform
	if initialized and xf.origin.distance_to(prior_origin) > .62: reset()
	prior_origin = xf.origin
	initialized = true
	var inv := xf.basis.inverse()
	filtered_turn = lerpf(filtered_turn,turn_rate,1.0-exp(-20.0*dt))
	# Never acquire during a fast pivot. Keep a previously applied offset
	# only for bounded release, so the shoe cannot snap by 55 mm at once.
	var turn_envelope := 1.0-smoothstep(2.4,3.8,maxf(absf(turn_rate),absf(filtered_turn)))
	for f in feet:
		if mini(mini(f.hip, f.knee), mini(f.ankle, f.toe)) < 0: continue
		var heel := xf * (sk.get_bone_global_pose(f.ankle) * f.heel_local)
		var ball := xf * (sk.get_bone_global_pose(f.toe) * f.ball_local)
		var use_ball := ball.y + .008 < heel.y if not f.locked else f.ball
		var mark := ball if use_ball else heel
		# Physics may update the root at 60 Hz while the gait is drawn at
		# 120 Hz. Low-pass signed marker velocity (before taking magnitude)
		# so alternating forward/back samples do not repeatedly unlock it.
		if f.has_previous:
			var response := 1.0-exp(-24.0*dt)
			f.heel_velocity = f.heel_velocity.lerp((heel-f.last_heel)/dt,response)
			f.ball_velocity = f.ball_velocity.lerp((ball-f.last_ball)/dt,response)
		var observed := f.ball_velocity if use_ball else f.heel_velocity
		var planar_speed := _horizontal(observed).length()
		var lifting := observed.y
		var altitude := minf(heel.y, ball.y) - xf.origin.y
		var start_speed := clampf(.43 + speed*.22, .43, 1.35)
		var goal := Vector3.ZERO
		if f.has_previous:
			if not f.locked and turn_envelope>.99 and altitude < .046 and lifting < .34 and planar_speed < start_speed:
				f.locked = true
				f.ball = use_ball
				f.anchor = mark + f.applied
			if f.locked:
				var drift := _horizontal(f.anchor - mark)
				if turn_envelope<.01 or altitude > .085 or lifting > .78 or planar_speed > start_speed*2.15 or drift.length() > MAX_SHIFT*1.35:
					f.locked = false
				else:
					goal = drift.limit_length(MAX_SHIFT)
		f.confidence = move_toward(f.confidence, 1.0 if f.locked else 0.0, dt * (19.0 if f.locked else 13.0))
		if f.locked:
			var target := goal * smoothstep(0.0, 1.0, f.confidence) * turn_envelope
			f.applied = f.applied.move_toward(target,4.0*dt if turn_envelope>.99 else .85*dt)
		else:
			f.applied = f.applied.move_toward(Vector3.ZERO, .85*dt)
		_solve(sk, f, inv * f.applied)
		f.has_previous = true
		f.last_heel = heel
		f.last_ball = ball
