extends RefCounted
## Grounded protective reach. Share the display grip's anatomy and skin
## probes, but never its parkour requests, anchors or contact state.
var weight: Array[float] = [0., 0.]
var _pose: Array = [[], []]
var _query := PhysicsRayQueryParameters3D.new()
var _delay := 0.

func reset() -> void:
	weight.fill(0.)
	_pose[0].clear()
	_pose[1].clear()
	_delay = 0.

func _hit(space: PhysicsDirectSpaceState3D, origin: Vector3, ray: Vector3) -> Dictionary:
	_query.from = origin
	_query.to = origin + ray
	var hit := space.intersect_ray(_query)
	if hit.is_empty() or absf(hit.normal.y) > .20 or ray.normalized().dot(hit.normal) > -.72:
		return {}
	if hit.collider.is_in_group("push_door_leaf"):
		return {}
	return hit

func apply(guard, dt: float) -> void:
	var actor = guard.player
	if not guard.ready or actor._aim or actor.weapon_mode != 0 or actor._door_camera_left > 0. or guard.driver._state_key != "ground" or actor.action not in ["free","idle"]:
		reset()
		return
	_delay -= dt
	if _delay > 0.:
		return
	_query.collision_mask = 1 | 8
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var forward: Vector3 = -actor.global_basis.z
	var base: Vector3 = actor.global_position
	for side in 2:
		var out: Vector3 = actor.global_basis.x * (-1. if side == 0 else 1.)
		var origin := base + out*.235 + Vector3.UP*1.28
		var hit := _hit(space, origin, forward*.69)
		if hit.is_empty():
			origin.y -= .47
			hit = _hit(space, origin, forward*.59)
			if not hit.is_empty():
				# Verify a real top on this same object under the fingers.
				_query.from = hit.position + forward*.06 + Vector3.UP*.52
				_query.to = hit.position + forward*.06 - Vector3.UP*.02
				var cap := space.intersect_ray(_query)
				if cap.is_empty() or cap.collider != hit.collider or cap.normal.y < .98:
					hit = {}
				else:
					hit["lip"] = Vector3(hit.position.x,cap.position.y,hit.position.z)
		var lateral := hit.is_empty()
		if lateral:
			origin = base + forward*.12 + Vector3.UP*1.18
			hit = _hit(space, origin, out*.51)
		var target := 0.
		if not hit.is_empty():
			var distance := origin.distance_to(hit.position)
			target = 1.-smoothstep(.38 if lateral else .46, .51 if lateral else .69, distance)
			if distance < .23:
				target = 0.
		_update_arm(guard, side, hit, target, out, forward, lateral, dt)
	# Empty space needs no per-render-frame polling at walking speeds.
	if weight[0] == 0. and weight[1] == 0.:
		_delay = .05 if actor.velocity.length_squared() < 4. else .02

func _update_arm(guard, side: int, hit: Dictionary, target: float, out: Vector3, forward: Vector3, lateral: bool, dt: float) -> void:
	var grip = guard.dst
	var sk: Skeleton3D = grip.sk
	var c: Dictionary = grip.chains[side]
	weight[side] = move_toward(weight[side], target, dt*(6.5 if target > weight[side] else 5.))
	if weight[side] <= 0.:
		_pose[side].clear()
		return
	var joints := [c.UpperArm, c.LowerArm, c.Hand]
	var original: Array[Quaternion] = []
	for id in joints:
		original.append(sk.get_bone_pose_rotation(id))
	var mix := smoothstep(0.,1.,weight[side])
	for finger in c.fingers:
		var rest := sk.get_bone_rest(finger).basis.get_rotation_quaternion()
		sk.set_bone_pose_rotation(finger,sk.get_bone_pose_rotation(finger).slerp(rest,.93*mix))
	if target > 0.:
		var n: Vector3 = hit.normal
		var pole := -forward if lateral else out
		var goal: Vector3 = hit.lip+n*.109+Vector3.UP*.032 if hit.has("lip") else hit.position+n*.027
		_solve(grip,c,side,goal,n,pole,hit.has("lip"))
		for j in 3:
			var q := sk.get_bone_pose_rotation(joints[j])
			if _pose[side].size() <= j:
				_pose[side].append(q)
			else:
				_pose[side][j] = _pose[side][j].slerp(q,1.-exp(-dt*24.))
	for j in 3:
		sk.set_bone_pose_rotation(joints[j], original[j].slerp(_pose[side][j],mix))
	if target > 0.:
		var front: Vector3 = hit.get("lip",hit.position + Vector3.UP*.32)
		# Open the thumb out of the palm before testing the skin envelope.
		var prefix := "Left" if side==0 else "Right"
		var base := sk.find_bone(prefix+"ThumbMetacarpal")
		var tip := sk.find_bone(prefix+"ThumbDistal")
		if base>=0 and tip>=0:
			var start: Vector3 = grip._bone(base).origin
			var axis: Vector3 = grip._bone(tip).origin-start
			var plane: Vector3 = Vector3.UP if hit.has("lip") else hit.normal
			grip._orient_segment(base,tip,start+axis.slide(plane)+plane*.009,mix)
		grip._clear_hand(side,front,hit.normal)
		guard._clear_palm(side,front,hit.normal)

func _solve(grip, c: Dictionary, side: int, goal: Vector3, normal: Vector3, pole: Vector3, shelf: bool) -> void:
	var shoulder: Vector3 = grip._bone(c.UpperArm).origin
	var elbow: Vector3 = grip._bone(c.LowerArm).origin
	var hand: Transform3D = grip._bone(c.Hand)
	var a := shoulder.distance_to(elbow)
	var b := elbow.distance_to(hand.origin)
	var axis := shoulder.direction_to(goal)
	var dist := clampf(shoulder.distance_to(goal),absf(a-b)+.01,a+b-.004)
	var along := (a*a-b*b+dist*dist)/(2.*dist)
	var bend := (pole*.75+Vector3.DOWN).slide(axis).normalized()
	var joint := shoulder + axis*along + bend*sqrt(maxf(0.,a*a-along*along))
	var across: Vector3 = grip._bone(c.IndexProximal).origin-grip._bone(c.LittleProximal).origin
	var frame: Basis = grip._frame(grip._tip(side,c)-hand.origin,across)
	var thumb := Vector3.UP.cross(normal) * (1. if side == 0 else -1.)
	var dest: Basis = grip._frame(-normal+Vector3.DOWN*.19 if shelf else Vector3.UP.slide(normal),thumb)
	grip._orient_segment(c.UpperArm,c.LowerArm,joint,1.)
	grip._orient_segment(c.LowerArm,c.Hand,shoulder+axis*dist,1.)
	grip._set_world(c.Hand,(dest*frame.transposed()*hand.basis.orthonormalized()).get_rotation_quaternion())
