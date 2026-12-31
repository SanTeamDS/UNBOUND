extends RefCounted
## Additive Denim response after the authored pose and before wall IK.
## Support direction is in world space so turning does not swap the stance.
var sk: Skeleton3D
var actor: CharacterBody3D
var rig: Node3D
var spine: int
var chest: int
var neck: int
var head: int
var forearms := PackedInt32Array()
var hands := PackedInt32Array()
var torso_rest: Array[Basis] = []
var arms := PackedInt32Array()
var probe := PhysicsRayQueryParameters3D.new()
var support := Vector3.ZERO
var _target := Vector3.ZERO
var _delay := 0.
var _unstable_time := 0.
var _stance := Vector3.ZERO
var _spread := 0.
var _strength := 0.
var compression := 0.0
var _last_position := Vector3.INF

func configure(display, player, driver) -> void:
	sk = display.skeleton
	actor = player
	rig = driver
	spine = sk.find_bone("Spine")
	chest = sk.find_bone("Chest")
	neck = sk.find_bone("Neck")
	head = sk.find_bone("Head")
	torso_rest.clear()
	for id in [spine,chest,neck,head]:
		torso_rest.append(sk.get_bone_global_rest(id).basis.orthonormalized())
	forearms = PackedInt32Array([sk.find_bone("LeftLowerArm"),sk.find_bone("RightLowerArm")])
	hands = PackedInt32Array([sk.find_bone("LeftHand"),sk.find_bone("RightHand")])
	arms = PackedInt32Array([sk.find_bone("LeftUpperArm"),sk.find_bone("RightUpperArm")])
	probe.collision_mask = 1 | 8 | 16

func reset() -> void:
	support = Vector3.ZERO
	_target = Vector3.ZERO
	_delay = 0.
	_unstable_time = 0.
	_stance = Vector3.ZERO
	_spread = 0.
	compression = 0.
	_strength = 0.

func _rotate(id: int, axis: Vector3, radians: float) -> void:
	var parent := sk.global_basis * sk.get_bone_global_pose(sk.get_bone_parent(id)).basis
	var local := (parent.inverse()*axis).normalized()
	sk.set_bone_pose_rotation(id,(Quaternion(local,radians)*sk.get_bone_pose_rotation(id)).normalized())

func _floor(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	probe.from = at + Vector3.UP*.15
	probe.to = at - Vector3.UP*.24
	var hit := space.intersect_ray(probe)
	return not hit.is_empty() and hit.normal.y > .65

func _edge(space: PhysicsDirectSpaceState3D, ground, dt: float) -> void:
	var right := actor.global_basis.x
	var speed := actor.velocity.slide(Vector3.UP).length()
	_delay -= dt
	if _delay <= 0.:
		_delay = .065 if speed < 2. else .033
		_target = Vector3.ZERO
		if actor.get_floor_normal().y > .98:
			var at := actor.global_position
			var left := _floor(space,at-right*.195)
			var other := _floor(space,at+right*.195)
			if left != other:
				_target = right if other else -right
	# A foot already stepping to safety is stronger evidence than the
	# symmetric probes, especially at a diagonal edge.
	var transfer: Vector3 = ground.weight_shift.slide(Vector3.UP)
	if transfer.length() > .035:
		_target = transfer.normalized()
	if _target.is_zero_approx():
		_unstable_time = 0.
	else:
		_unstable_time += dt
	var attack := smoothstep(.015,.095,_unstable_time)
	var recovery := 1.-smoothstep(.19,.62,_unstable_time)
	var sustained := lerpf(.20,.75,smoothstep(.15,1.8,speed))
	var intensity := attack * lerpf(sustained,1.,recovery)
	support = support.lerp(_target*intensity,1.-exp(-dt*(18. if intensity>support.length() else 9.)))
	_spread = lerpf(_spread,support.length(),1.-exp(-dt*17.))
	# Carry the walking stance slightly inboard rather than dragging each
	# planted boot independently. Only use a verified strip beside the root.
	var stance_target := Vector3.ZERO
	var walk := smoothstep(.20,1.15,speed)*(1.-smoothstep(2.,3.8,speed))
	if walk > 0. and not _target.is_zero_approx():
		var inside := actor.global_position+_target*.12
		if _floor(space,inside) and not _floor(space,actor.global_position-_target*.12):
			stance_target = _target*.067*walk
	_stance = _stance.lerp(stance_target,1.-exp(-dt*13.))
	if _stance.length_squared()>.000001:
		var parent := sk.global_basis*sk.get_bone_global_pose(sk.get_bone_parent(ground.hips)).basis
		sk.set_bone_pose_position(ground.hips,sk.get_bone_pose_position(ground.hips)+parent.inverse()*_stance)
	if support.length_squared() < .00001 and _spread < .005:
		return
	var axis := Vector3.UP.cross(support)
	if axis.length_squared() > .00001:
		axis = axis.normalized()
		_rotate(spine,axis,deg_to_rad(7.)*support.length())
		_rotate(chest,axis,-deg_to_rad(2.)*support.length())
		_rotate(neck,axis,-deg_to_rad(3.)*support.length())
	# Leave room for the wall solver. Never reach through a nearby rail.
	for side in 2:
		var sign_x := -1. if side == 0 else 1.
		var out := right*sign_x
		var amount := _spread*deg_to_rad(37.) - support.dot(out)*deg_to_rad(11.)
		probe.from = actor.global_position+Vector3.UP*1.17
		probe.to = probe.from + out*.84
		var wall := space.intersect_ray(probe)
		if not wall.is_empty():
			amount *= smoothstep(.32,.84,probe.from.distance_to(wall.position))
		_rotate(arms[side],actor.global_basis.z,sign_x*maxf(0.,amount))

# Measure the deformed rubber perimeter, not the height of the foot bone.
# A missing floor under one foot must not pull the whole body into a drop.
func _sole_gap(ground, side: int) -> float:
	var ankle: Vector3 = sk.global_transform * sk.get_bone_global_pose(ground.chains[side][2]).origin
	probe.from = ankle + Vector3.UP*.12
	probe.to = ankle - Vector3.UP*.38
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(probe)
	if hit.is_empty() or hit.normal.y < .90 or absf(hit.position.y-actor.global_position.y)>.08:
		return 0.
	var low := INF
	for i in ground.plane_count[side]:
		var v := Vector3.ZERO
		for w in ground.skin_points[side][i]:
			v += (ground.rotations[w[0]]*w[1])*w[2]
		low = minf(low,(v-hit.position).dot(hit.normal)/hit.normal.y)
	return clampf(low-.005,-.05,.085)

# Predict the two-bone solution without writing intermediate skeleton poses.
# With a planted heel, excess forward shin travel collapses the boot cuff.
func _fit_squat(ground, offset: Vector3, gaps: Vector2) -> Vector3:
	var back := actor.global_basis.z
	# Keep room for the pelvis against a wall behind the landing.
	var hip_center := sk.global_transform * sk.get_bone_global_pose(ground.hips).origin
	probe.from = hip_center+Vector3.UP*.1
	probe.to = probe.from+back*.52
	var wall := actor.get_world_3d().direct_space_state.intersect_ray(probe)
	var room := .29 if wall.is_empty() else clampf(probe.from.distance_to(wall.position)-.18,0.,.29)
	var correction := back*minf(1.,room/.29)+Vector3.UP*lerpf(1.48,1.25,room/.29)
	var required := 0.
	var limit := .29
	for side in 2:
		var chain: Array = ground.chains[side]
		var hip := sk.global_transform * sk.get_bone_global_pose(chain[0]).origin
		var knee := sk.global_transform * sk.get_bone_global_pose(chain[1]).origin
		var foot := sk.global_transform * sk.get_bone_global_pose(chain[2]).origin
		var pole := (knee-hip).slide(hip.direction_to(foot))
		var a := hip.distance_to(knee)
		var b := knee.distance_to(foot)
		var target := foot-Vector3.UP*gaps[side]
		var low := 0.
		var high := .29
		for i in 10:
			var trial := 0. if i==0 else (low+high)*.5
			var from := hip-offset+correction*trial
			var d := from.distance_to(target)
			if d >= a+b-.004:
				limit = minf(limit,trial)
				high = trial
				continue
			var axis := from.direction_to(target)
			var along := (a*a-b*b+d*d)/(2.*d)
			var joint := from+axis*along+pole.slide(axis).normalized()*sqrt(maxf(0.,a*a-along*along))
			if (joint-target).y < b*cos(deg_to_rad(35.)):
				low = trial
			elif i==0:
				high = 0.
				break
			else:
				high = trial
		required = maxf(required,high)
	return correction*minf(limit,required)

func _pose_world(id: int, rotation: Basis, weight: float) -> void:
	var parent := sk.global_basis * sk.get_bone_global_pose(sk.get_bone_parent(id)).basis
	var target := (parent.inverse()*rotation).orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(id,sk.get_bone_pose_rotation(id).slerp(target,weight).normalized())

func _swing(id: int, child: int, direction: Vector3, weight: float) -> void:
	var pose := sk.global_transform * sk.get_bone_global_pose(id)
	var end := sk.global_transform * sk.get_bone_global_pose(child).origin
	var swing := Quaternion(pose.origin.direction_to(end),direction.normalized())
	_pose_world(id,Basis(swing)*pose.basis,weight)

func _landing_posture(t: float) -> void:
	var right := actor.global_basis.x
	var forward := -actor.global_basis.z
	var up := Vector3.UP
	var low := smoothstep(.015,.155,t)*(1.-smoothstep(.20,.505,t))
	var blend := smoothstep(0.,.12,t)*(1.-smoothstep(.32,.54,t))
	blend *= 1.-smoothstep(.5,3.8,actor.velocity.slide(up).length())
	if blend<=.001:
		return
	# Rebuild the upper chain in model rest space. Let the hip hinge carry
	# the bend, keep a continuous back line, and look past the landing.
	var pitch := lerpf(10.,28.+5.*_strength,low)
	var model := sk.global_basis.orthonormalized()
	var joints := [spine,chest,neck,head]
	var angles := [pitch*.88,pitch+3.,pitch*.61,pitch*.32]
	for i in 4:
		var frame := Basis(right,-deg_to_rad(angles[i]))*model*torso_rest[i]
		_pose_world(joints[i],frame,blend)
	# Counterbalance the pelvis with a forward, slightly asymmetric reach.
	for side in 2:
		var out := right*(-1. if side==0 else 1.)
		var drive := low*(.85 if side==0 else 1.)
		var upper := forward*(.12+.5*drive)+out*.46-up*(1.-.34*drive)
		var lower := forward+up*(-.73+.78*drive)-out*.28
		# Fold the arms beside the ribs when there is no room in front.
		probe.from = actor.global_position+out*.245+up*.97
		probe.to = probe.from+forward*.78
		var wall := actor.get_world_3d().direct_space_state.intersect_ray(probe)
		if not wall.is_empty():
			var close := 1.-smoothstep(.42,.78,probe.from.distance_to(wall.position))
			upper = upper.lerp(-forward*.55+out*.38-up,close)
			lower = lower.lerp(forward*.35+up+out*.12,close)
		_swing(arms[side],forearms[side],upper,blend)
		_swing(forearms[side],hands[side],lower,blend)

func _land(ground) -> void:
	var t: float = rig._jump_selector._land_elapsed
	if t <= .035:
		_strength = smoothstep(2.,7.8,-actor._jump_impact)
	# Compress rapidly after actual contact and recover over the existing
	# clip. Inverse leg correction keeps the animated sole trajectories.
	var pulse := smoothstep(0.,.105,t)*(1.-smoothstep(.105,.395,t))
	compression = .052*_strength*pulse
	var gaps := Vector2.ZERO
	var plant := smoothstep(0.,.05,t)*(1.-smoothstep(.44,.55,t))
	plant *= 1.-smoothstep(.35,1.8,actor.velocity.slide(Vector3.UP).length())
	if plant > 0.:
		for i in ground.bones.size():
			ground.rotations[i] = sk.global_transform*sk.get_bone_global_pose(ground.bones[i])
		gaps = Vector2(_sole_gap(ground,0),_sole_gap(ground,1))*plant
	if t<=0.:
		return
	var parent := sk.global_basis*sk.get_bone_global_pose(sk.get_bone_parent(ground.hips)).basis
	var offset := Vector3.UP*(compression+minf(gaps.x,gaps.y))
	offset -= _fit_squat(ground,offset,gaps)*smoothstep(0.,.042,t)*(1.-smoothstep(.41,.55,t))
	sk.set_bone_pose_position(ground.hips,sk.get_bone_pose_position(ground.hips)-parent.inverse()*offset)
	for side in 2:
		var toe_line := -actor.global_basis.z+actor.global_basis.x*(-.17 if side==0 else .17)
		var hint := toe_line.normalized()*.88*plant
		ground._offset_ankle(ground.chains[side],offset-Vector3.UP*gaps[side],hint)
	_landing_posture(t)

func apply(ground,dt: float) -> void:
	if not ground.active or not actor.is_on_floor() or actor._aim or actor.weapon_mode!=0 or actor._door_camera_left>0.:
		reset()
		return
	if actor.global_position.distance_squared_to(_last_position)>.64:
		reset()
	_last_position = actor.global_position
	if rig._landing_visual and actor._landing_variant=="normal":
		_land(ground)
	elif rig._state_key=="ground" and actor.action in ["idle","free"]:
		_edge(actor.get_world_3d().direct_space_state,ground,dt)
	else:
		reset()
