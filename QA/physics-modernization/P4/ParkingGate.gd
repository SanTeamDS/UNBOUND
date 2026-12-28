extends RefCounted
## QA ONLY. For a registered, immutable horizontal box fixture with a complete
## list of potential movers. Never enable on an arbitrary/streamed city tile.
const ENTER_DIST := 45.0
const LEAVE_DIST := 32.0
const DWELL_TICKS := 180
var settled := 0
var armed := false
var sleeps := 0
var wakes := 0

func wake(body: RigidBody3D) -> void:
	settled = 0
	if armed:
		wakes += 1
		body.sleeping = false
		body.can_sleep = false
		armed = false

func step(body: RigidBody3D, adapter: Node, focus: Vector3,
		registered_movers: Array, slab: StaticBody3D, floor_shape: CollisionShape3D,
		expected_pose: Transform3D, expected_size: Vector3, tick: float) -> void:
	# Fail closed on missing support, replacing the shape or moving support. The
	# fixture is *only* this known immobile box. Production needs invalidation
	# for cell streaming, support RID/shape generation and dynamic road changes.
	if not is_instance_valid(slab) or not slab.is_inside_tree() or not is_instance_valid(floor_shape) or floor_shape.get_parent() != slab or floor_shape.disabled or not floor_shape.shape is BoxShape3D or floor_shape.shape.size != expected_size or floor_shape.global_transform != expected_pose or (slab.collision_layer & 32) == 0 or slab.constant_linear_velocity != Vector3.ZERO or slab.constant_angular_velocity != Vector3.ZERO:
		wake(body)
		return
	if adapter.is_occupied() or not adapter._parking or body.pending_reset != null or body.road_wetness != 0.0 or body.water_map != null or not focus.is_finite() or not adapter.can_transition() or body.linear_velocity.length() > 0.025 or body.angular_velocity.length() > 0.015 or body.global_basis.y.dot(Vector3.UP) < 0.999:
		wake(body)
		return
	if body.global_position.distance_squared_to(focus) <= pow(LEAVE_DIST if armed else ENTER_DIST, 2):
		wake(body)
		return
	# Dynamic closure of the fixture is known. A newly registered/teleported
	# mover must wake affected sleepers before the next physics step.
	for mover in registered_movers:
		if not is_instance_valid(mover) or not mover.is_inside_tree():
			wake(body)
			return
		if mover == body:
			continue
		var distance := body.global_position.distance_to(mover.global_position)
		var velocity: Vector3 = mover.linear_velocity
		if distance <= 4.5 or (velocity.length() >= 0.05 and distance <= 12.0 + velocity.length() * maxf(0.25, 2.0 * tick)):
			wake(body)
			return
	if armed and not body.sleeping: # Jolt woke on a collision/external impulse.
		wake(body)
		return
	var plane_y := expected_pose.origin.y + 0.5 * expected_size.y
	for w in body.wheels:
		# Do not suspend a car with tire heat/rotation to dissipate or wet tires.
		var local_point := expected_pose.affine_inverse() * Vector3(w.contact_point)
		if not w.grounded or w.load_n <= 0.0 or w.surface != "dry" or w.normal.y < 0.999 or absf(w.omega) > 0.12 or absf(w.condition.temperature_c - 20.0) > 0.05 or absf(w.contact_point.y - plane_y) > 0.002 or absf(local_point.x) > expected_size.x * 0.5 - 1.0 or absf(local_point.z) > expected_size.z * 0.5 - 1.0:
			wake(body)
			return
	if not armed:
		settled += 1
		if settled >= DWELL_TICKS:
			body.can_sleep = true
			body.sleeping = true
			armed = true
			sleeps += 1
