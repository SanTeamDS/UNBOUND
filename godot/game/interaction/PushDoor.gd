extends AnimatableBody3D
## A two-way hinged leaf. The body (not a decorative proxy) rotates about
## its authored hinge. Local +X points from hinge to latch; local +Y is up.
## Only actual CharacterBody3D slide contact can wake a closed leaf.
## The frame is separate static geometry; no player's transform is written.
signal state_changed(state: String)
signal obstruction_changed(blocked: bool)

const BLOCKER_MASK := 1 | 2 | 8 | 16
# Angular sweep buckets, in degrees. Each query hull encloses every actual
# box corner's circular arc from the CURRENT angle to the given signed angle.
# Buckets are one-sided, so a body touching the back of a separating leaf
# is not covered by an unnecessarily symmetric broad-phase envelope.
const SWEEP_DEGREES := [0.125, 0.25, 0.5, 1.0, 2.0, 4.0]
const MAX_SWEEP_DEGREES := 4.0
const MIN_STEP := 0.0007
const CLOSED_EPS := 0.004
const BLOCKED_RETRY := 0.14
const BLOCKED_HOLD := 0.65
const REOPEN_ANGLE := 0.20
@export_range(0.35, 1.6) var leaf_width := 0.90
@export_range(1.0, 3.0) var leaf_height := 2.04
@export_range(0.02, 0.16) var leaf_thickness := 0.048
@export_range(0.005, 0.08) var bottom_gap := 0.015
@export_range(45.0, 95.0) var max_open_degrees := 85.0
@export_range(0.35, 5.0) var close_delay := 1.0
@export_range(60.0, 180.0) var max_push_speed_degrees := 145.0
@export_range(25.0, 105.0) var max_return_speed_degrees := 67.0

var _leaf: CollisionShape3D
var _leaf_box: BoxShape3D
var _closed_local: Transform3D
var _query := PhysicsShapeQueryParameters3D.new()
var _positive_hulls: Array[ConvexPolygonShape3D] = []
var _negative_hulls: Array[ConvexPolygonShape3D] = []
var _ready_for_push := false
var _angle := 0.0
var _omega := 0.0
var _hold_left := 0.0
var _retry_left := 0.0
var _blocked_direction := 0.0
var _reopen_target := 0.0
var _reopening := false
var _blocked := false
var _state := "closed"
var _push_frame := -100
var _push_acceleration := 0.0
var _push_by_actor: Dictionary = {}
var _last_used_push_frame := -100
var _accepted_contacts := 0
var _sweep_checks := 0
var _blocked_checks := 0
var _last_blocker_id := 0
var _active_ticks := 0
var _last_tick_checks := 0

func _ready() -> void:
	# Actual collision layer is world; cameras, players, props and cars keep
	# existing masks. Parkour's separate group check never treats a leaf as
	# landscape or a supported hand ledge.
	add_to_group("push_door_leaf")
	add_to_group("door_leaf")
	collision_layer = 1
	collision_mask = BLOCKER_MASK
	sync_to_physics = true
	process_physics_priority = 20 # actual player slide comes first
	_leaf = get_node_or_null("LeafCollision") as CollisionShape3D
	if _leaf == null:
		# Programmatic fixtures may omit the child. Authored boxes, if present,
		# are authoritative, including their dimensions/offsets.
		_leaf = CollisionShape3D.new()
		_leaf.name = "LeafCollision"
		var box := BoxShape3D.new()
		box.size = Vector3(leaf_width, leaf_height, leaf_thickness)
		_leaf.shape = box
		_leaf.position = Vector3(leaf_width * .5, bottom_gap + leaf_height * .5, 0.)
		add_child(_leaf)
	_leaf_box = _leaf.shape as BoxShape3D
	if _leaf_box == null or _leaf.disabled:
		push_error("PushDoor requires one enabled BoxShape3D LeafCollision")
		set_physics_process(false)
		return
	# A nonuniformly scaled collider would invalidate rigid hinge sweeps.
	# Geometry must instead be authored by changing BoxShape3D.size.
	if not _leaf.transform.basis.get_scale().is_equal_approx(Vector3.ONE) or not global_basis.get_scale().is_equal_approx(Vector3.ONE):
		push_error("PushDoor hinge and leaf collider must have unit scale")
		set_physics_process(false)
		return
	_closed_local = transform
	_query.collision_mask = BLOCKER_MASK
	_query.exclude = [get_rid()] # never ignore the pusher or neighbouring leaf
	_query.collide_with_bodies = true
	_query.collide_with_areas = false
	_query.margin = 0.0005
	_build_sweep_hulls()
	_ready_for_push = true
	set_physics_process(false) # no per-frame processing on closed doors

func _build_sweep_hulls() -> void:
	# For a rotational arc of a corner, the triangle formed by its two
	# endpoints and intersection of their tangents bounds the entire arc.
	# Convex hull of these triangles for all 8 actual box corners therefore
	# encloses every intermediate orientation, not merely sampled endpoints.
	# Hulls are small and built ONCE; no shape allocations on active frames.
	var corners := PackedVector3Array()
	for ix: float in [-1., 1.]:
		for iy: float in [-1., 1.]:
			for iz: float in [-1., 1.]:
				corners.append(_leaf.transform * (_leaf_box.size * .5 * Vector3(ix, iy, iz)))
	for direction: float in [1., -1.]:
		for degrees: float in SWEEP_DEGREES:
			var step := deg_to_rad(degrees) * direction
			var points := PackedVector3Array()
			var inverse_cos := 1.0 / cos(step * .5)
			for p in corners:
				var tangent := p.rotated(Vector3.UP, step * .5)
				tangent.x *= inverse_cos
				tangent.z *= inverse_cos
				points.append(p)
				points.append(tangent)
				points.append(p.rotated(Vector3.UP, step))
			var hull := ConvexPolygonShape3D.new()
			hull.margin = 0.001
			hull.points = points
			if direction > 0.:
				_positive_hulls.append(hull)
			else:
				_negative_hulls.append(hull)

func _pose_at(angle: float) -> Transform3D:
	return _closed_local * Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)

func _world_pose_at(angle: float) -> Transform3D:
	var placed := _pose_at(angle)
	var parent := get_parent_node_3d()
	return parent.global_transform * placed if parent != null and not top_level else placed

## The caller supplies real slide contact and deliberate grounded pressure or
## genuine airborne incoming momentum. Verify that same slide contact here;
## a proximity event or arbitrary method call cannot open a closed door.
func receive_player_push(actor: CharacterBody3D, at: Vector3, desired_velocity: Vector3, contact_normal: Vector3, delta: float) -> bool:
	if not _ready_for_push or not is_instance_valid(actor) or actor.get_world_3d() != get_world_3d() or not (actor.collision_layer & 2) or delta <= 0. or not at.is_finite() or not desired_velocity.is_finite() or not contact_normal.is_finite():
		return false
	var witnessed := false
	for i in actor.get_slide_collision_count():
		var hit := actor.get_slide_collision(i)
		for j in hit.get_collision_count():
			if hit.get_collider(j) == self and hit.get_position(j).distance_squared_to(at) <= .0025 and hit.get_normal(j).dot(contact_normal) > .85:
				witnessed = true
				break
		if witnessed:
			break
	if not witnessed or absf(contact_normal.y) > .55:
		return false
	var pose := _world_pose_at(_angle)
	var axis := pose.basis.y.normalized()
	var normal := contact_normal.slide(axis).normalized()
	if normal.length_squared() < .9:
		return false
	var inward := -normal
	var lever := (at - pose.origin).slide(axis)
	# Signed hinge moment arm. A push through the hinge or down on the
	# top is not an opening impulse. Use measured collision geometry.
	var moment_arm := lever.cross(inward).dot(axis)
	if absf(moment_arm) < .045:
		return false
	var relative := desired_velocity.slide(axis) - axis.cross(lever) * _omega
	var closing := relative.dot(inward)
	if closing <= 0.12:
		return false
	# A light, damped door has finite inertia. Pressure is proportional to
	# real inward speed and signed torque arm, capped before integration.
	# Sustained walking contact can open it, but a sprint cannot slam it.
	var lever_fraction := clampf(absf(moment_arm) / maxf(.2, _leaf_box.size.x), 0., 1.0)
	var acceleration := signf(moment_arm) * minf(32., (8.5 + closing * 11.) * lever_fraction)
	var frame := Engine.get_physics_frames()
	if frame != _push_frame:
		_push_frame = frame
		_push_acceleration = 0.
		_push_by_actor.clear()
		_accepted_contacts += 1
	# Keep one strongest contact PER actor. A player with several Jolt
	# contact points cannot multiply the force; genuinely different actors
	# on opposite sides exert opposing signed moments on the same hinge.
	var actor_id := actor.get_instance_id()
	var previous := float(_push_by_actor.get(actor_id, 0.))
	if absf(acceleration) > absf(previous):
		_push_by_actor[actor_id] = acceleration
		_push_acceleration += acceleration - previous
	_hold_left = close_delay
	if not _blocked:
		_retry_left = 0.
	_reopening = false
	set_physics_process(true)
	return true

func _bucket(step: float) -> int:
	var degrees := rad_to_deg(absf(step))
	for i in SWEEP_DEGREES.size():
		if degrees <= float(SWEEP_DEGREES[i]) + .00001:
			return i
	return SWEEP_DEGREES.size() - 1

func _sweep_clear(step: float) -> bool:
	if absf(step) < .000001:
		return true
	var bucket := _bucket(step)
	_query.shape = _positive_hulls[bucket] if step > 0. else _negative_hulls[bucket]
	_query.transform = _world_pose_at(_angle)
	_sweep_checks += 1
	_last_tick_checks += 1
	var hits := get_world_3d().direct_space_state.intersect_shape(_query, 1)
	if hits.is_empty():
		return true
	_blocked_checks += 1
	_last_blocker_id = int(hits[0].get("collider_id", 0))
	return false

# Safe, conservative partial motion. If the full bucket is obstructed, try
# progressively smaller buckets before stopping. Maximum six queries per
# moving tick. An existing collision is never bypassed by disabling a mask.
func _safe_step(wanted: float) -> float:
	var step := wanted
	for _attempt in 6:
		if absf(step) < MIN_STEP:
			break
		if _sweep_clear(step):
			return step
		step *= 0.5
	return 0.0

func _physics_process(delta: float) -> void:
	_active_ticks += 1
	_last_tick_checks = 0
	var frame := Engine.get_physics_frames()
	# A just-awakened node may first run the next physics tick. Consume each
	# verified contact request at most once, never replay a stale impulse.
	var pushing := _push_frame > _last_used_push_frame and frame - _push_frame <= 1
	_retry_left = maxf(0., _retry_left - delta)
	if pushing:
		_last_used_push_frame = _push_frame
		_hold_left = close_delay
		_reopening = false
		var net := clampf(_push_acceleration, -32., 32.)
		if _blocked and ((signf(net) == _blocked_direction and _retry_left > 0.) or absf(net) < .01):
			return # still stopped; no identical obstruction query per tick
		_retry_left = 0.
		_omega += (net - 2.6 * _omega) * delta
		_omega = clampf(_omega, -deg_to_rad(max_push_speed_degrees), deg_to_rad(max_push_speed_degrees))
	else:
		if _retry_left > 0.:
			return # blocked: no repeated collision queries at rest
		if _reopening:
			var diff := _reopen_target - _angle
			if absf(diff) < CLOSED_EPS:
				_reopening = false
				_hold_left = BLOCKED_HOLD
				_omega = 0.
			else:
				_omega = move_toward(_omega, signf(diff) * 1.10, delta * 8.)
		elif _hold_left > 0.:
			_hold_left = maxf(0., _hold_left - delta)
			_omega *= exp(-3.3 * delta)
		else:
			# Critically damped return towards the authored zero. Bounded
			# angular speed, no oscillation through the closed position.
			_omega += (-7.0 * _angle - 5.5 * _omega) * delta
			_omega = clampf(_omega, -deg_to_rad(max_return_speed_degrees), deg_to_rad(max_return_speed_degrees))
	var limit := deg_to_rad(max_open_degrees)
	var next := clampf(_angle + clampf(_omega * delta, -deg_to_rad(MAX_SWEEP_DEGREES), deg_to_rad(MAX_SWEEP_DEGREES)), -limit, limit)
	var returning := not pushing and not _reopening and _hold_left <= 0.
	if returning and (_angle * next < 0. or (absf(_angle) < CLOSED_EPS and absf(_omega) < .04)):
		next = 0.
	if _reopening and (_reopen_target - _angle) * (_reopen_target - next) < 0.:
		next = _reopen_target
	var wanted := next - _angle
	# Tiny final closure must still be checked, not snapped through a prop.
	var safe := _safe_step(wanted) if absf(wanted) >= MIN_STEP else (wanted if _sweep_clear(wanted) else 0.)
	var incomplete := absf(wanted - safe) > .000001
	if absf(safe) > .000001:
		_angle += safe
		if absf(_angle) < .000001:
			_angle = 0.
		transform = _pose_at(_angle)
	if incomplete:
		_omega = 0.
		_blocked_direction = signf(wanted)
		_set_blocked(true)
		_set_state("blocked")
		_retry_left = BLOCKED_RETRY
		if returning and absf(_angle) > CLOSED_EPS:
			# Retreated closure stopped before its obstacle. Reopen slightly,
			# but ONLY through the same actual swept-collision checks.
			_reopen_target = signf(_angle) * minf(limit, absf(_angle) + REOPEN_ANGLE)
			_reopening = absf(_reopen_target - _angle) > CLOSED_EPS
		elif _reopening:
			# Two-sided obstruction: hold still and retry only after delay.
			_reopening = false
			_hold_left = BLOCKED_HOLD
		return
	_set_blocked(false)
	if absf(_angle) >= limit - .000001 and signf(_omega) == signf(_angle):
		_omega = 0.
	if returning and _angle == 0.:
		_omega = 0.
		_set_state("closed")
		set_physics_process(false)
	elif _reopening:
		_set_state("reopening")
	elif absf(safe) < .0005:
		_set_state("holding")
	elif signf(safe) == signf(_angle):
		_set_state("opening")
	else:
		_set_state("closing")

func _set_state(value: String) -> void:
	if _state != value:
		_state = value
		state_changed.emit(value)

func _set_blocked(value: bool) -> void:
	if _blocked != value:
		_blocked = value
		obstruction_changed.emit(value)

func get_open_angle_degrees() -> float:
	return rad_to_deg(_angle)

func is_closed() -> bool:
	return _angle == 0. and _omega == 0. and _state == "closed"

func is_blocked() -> bool:
	return _blocked

func get_motion_state() -> String:
	return _state

func get_debug_state() -> Dictionary:
	return {
		"angle_degrees": get_open_angle_degrees(), "angular_velocity": _omega,
		"state": _state, "blocked": _blocked, "last_blocker_id": _last_blocker_id,
		"contacts": _accepted_contacts, "sweep_checks": _sweep_checks,
		"blocked_checks": _blocked_checks, "active_ticks": _active_ticks,
		"last_tick_checks": _last_tick_checks, "sleeping": not is_physics_processing(),
		"hold_left": _hold_left, "retry_left": _retry_left,
	}
