extends RefCounted

const SURFACES := {
	"dry": Vector2(1, 1), "wet": Vector2(0.72, 1.1),
	"gravel": Vector2(0.58, 2.3), "grass": Vector2(0.48, 3), "ice": Vector2(0.15, 0.6)
}

var node: Node3D
var rest: Vector3
var ray := PhysicsRayQueryParameters3D.new()
var offset := Vector3.ZERO
var contact_point: Vector3 = Vector3.ZERO
var cornering_stiffness := 8.0
var side_response := 0.0
var tread_offset_m := 0.0
const TREAD_TRAVEL_M := 0.045
var normal := Vector3.UP
var velocity := Vector3.ZERO
var forward := Vector3.FORWARD
var right := Vector3.RIGHT
var compression := 0.0
var load_n := 0.0
var limit_n := 0.0
var force := Vector2.ZERO # contact patch, longitudinal and lateral (N)
var axle_torque_nm := 0.0
var brake_request_nm := 0.0
var surface := "air"
var profile := Vector2.ONE
var road_wetness := 0.0
var depth_mm := 0.0
var hydro := 0.0
var water_drag := Vector3.ZERO
var paved := false
var grounded := false
var angle := 0.0
var spin := 0.0
var omega := 0.0
var slip := 0.0
var slip_angle := 0.0
var abs_active := false
var longitudinal := 0.0
var lateral := 0.0

func _init(target: Node3D, center: Vector3, car: RID, mask: int) -> void:
	node = target
	rest = center
	ray.exclude = [car]
	ray.collision_mask = mask
	animate(0)

func animate(dt: float) -> void:
	spin = wrapf(spin - omega * dt, -PI, PI)
	node.position = rest + Vector3.UP * compression
	node.basis = Basis(Vector3.UP, -angle) * Basis(Vector3.RIGHT, spin)

# Sample both ends of the rolling arc. Only refine at a discontinuity,
# so a flat road needs three rays per wheel and no shape allocations.
func _support(space: PhysicsDirectSpaceState3D, zero: Vector3, up: Vector3, travel: float) -> Dictionary:
	var origin := zero + up * (rest.y + travel)
	var end := zero - up * travel
	ray.from = origin
	ray.to = end
	var best := space.intersect_ray(ray)
	var height := -travel
	if not best.is_empty():
		if best.normal.y < 0.35 or up.dot(best.normal) <= 0.55:
			best = {}
		else:
			height = up.dot(best.position - zero)
	var center_height := height
	var center_normal: Vector3 = up if best.is_empty() else best.normal
	var radius := rest.y
	for side in 2:
		var axis := forward if side == 0 else -forward
		var far := radius * 0.76
		ray.from = origin + axis * far
		ray.to = end + axis * far
		var edge := space.intersect_ray(ray)
		if edge.is_empty() or edge.normal.y < 0.35 or up.dot(edge.normal) <= 0.55:
			continue
		var rise := up.dot(edge.position - zero)
		# Ignore continuous slopes, seams and tall obstacles above the axle.
		if center_normal.dot(edge.position - zero - up * center_height) < 0.006 or rise > travel + 0.18:
			continue
		var near := 0.0
		for i in 4:
			var mid := (near + far) * 0.5
			ray.from = origin + axis * mid
			ray.to = end + axis * mid
			var sample := space.intersect_ray(ray)
			if not sample.is_empty() and sample.normal.y >= 0.35 and up.dot(sample.normal) > 0.55 and absf(edge.normal.dot(sample.position - edge.position)) < 0.005:
				far = mid
				edge = sample
			else:
				near = mid
		# On a rising ramp the tread can touch beyond the seam, where
		# the rolling circle is tangent to the new plane. Confirm that
		# the plane still exists there before using its surface/normal.
		var slope := -axis.dot(edge.normal) / up.dot(edge.normal)
		var tangent := radius * slope / sqrt(1.0 + slope * slope)
		if tangent > far and tangent < radius * 0.76:
			ray.from = origin + axis * tangent
			ray.to = end + axis * tangent
			var patch := space.intersect_ray(ray)
			if not patch.is_empty() and patch.normal.y >= 0.35 and up.dot(patch.normal) > 0.55 and absf(edge.normal.dot(patch.position - edge.position)) < 0.005:
				edge = patch
				far = tangent
		var stroke := up.dot(edge.position - zero) + sqrt(radius * radius - far * far) - radius
		if stroke > height:
			height = stroke
			best = edge
	compression = height
	return best

func probe(state: PhysicsDirectBodyState3D, travel: float, weight_mass: float, freq: float, damping: float) -> void:
	var pose := state.transform
	var up := pose.basis.y
	var zero := pose * Vector3(rest.x, 0, rest.z)
	forward = (-pose.basis.z).rotated(up, -angle)
	var hit := _support(state.get_space_state(), zero, up, travel)
	grounded = not hit.is_empty()
	load_n = 0
	surface = "air"
	if not grounded:
		contact_point = Vector3.ZERO
		velocity = Vector3.ZERO
		normal = up
		profile = Vector2.ONE
		return
	contact_point = hit.position
	var body: Object = hit.collider
	var source := body
	if body is CollisionObject3D:
		var owner: Object = body.shape_owner_get_owner(body.shape_find_owner(hit.shape))
		if owner != null and owner.has_meta("surface"):
			source = owner
	surface = str(source.get_meta("surface", "unknown"))
	paved = surface == "dry"
	profile = SURFACES.get(surface, Vector2.ONE)
	# Only ordinary pavement changes. Dedicated wet, gravel and ice pads keep their calibration.
	if surface == "dry" and road_wetness > 0.0:
		profile = profile.lerp(SURFACES.wet, road_wetness)
		surface = "wet"
	normal = hit.normal
	offset = hit.position - pose.origin
	velocity = state.linear_velocity + state.angular_velocity.cross(offset - state.center_of_mass)
	if body is RigidBody3D:
		velocity -= body.linear_velocity + body.angular_velocity.cross(hit.position - body.to_global(body.center_of_mass))
	elif body is StaticBody3D:
		velocity -= body.constant_linear_velocity + body.constant_angular_velocity.cross(hit.position - body.global_position)
	var stroke := compression
	compression = minf(stroke, travel)
	var rate := -velocity.dot(normal) / up.dot(normal)
	var w := TAU * freq
	# Softer low-speed compression allows load transfer, firmer rebound
	# dissipates the stored spring energy. Open the high-speed circuit
	# on landing, limiting the force per corner even on deep impacts.
	var impact := smoothstep(0.9, 3.8, rate)
	var deep := smoothstep(0.35, 1.0, stroke / travel)
	var valving := lerpf(0.76, 1.42, impact) if rate > 0 else 0.94 + deep * 0.18
	var damper := 2.0 * damping * w * rate * valving
	# Scale the bump stop with available stroke. Limit the extra load
	# over sharp steps, while retaining bottom-out support on landings.
	var bump := clampf(stroke / travel - 0.7, 0.0, 0.5)
	var support := 9.81 + w*w*compression + damper + lerpf(19.0, 40.0, impact)*bump*bump
	load_n = weight_mass * clampf(support, 0.0, 65.0 + 55.0 * impact)

func water_contact(dt: float, depth: float, tread: float, pressure: float) -> void:
	depth_mm = depth if grounded and load_n > 0 else 0.0
	water_drag = Vector3.ZERO
	if not grounded or load_n <= 0 or road_wetness == 0:
		hydro = 0.0
		return
	var flow := velocity.slide(normal)
	var speed := flow.length()
	# Calibrated game model, not a road-safety threshold. Drainage limits lift.
	var flooded := smoothstep(0.5, 6.0 + tread, depth_mm)
	var critical := 23.0 * sqrt(pressure/230.0) * pow(clampf(load_n/3500.0,0.4,1.8),0.12)
	var lift := flooded * smoothstep(0.58,1.32,speed/critical)
	hydro = lerpf(hydro, lift, 1.0-exp(-dt*(18.0 if lift > hydro else 9.0)))
	# Drag of the displaced water opposes motion independently of tread friction.
	water_drag = (-flow * speed * (0.5 * 1000 * 0.245 * depth_mm * 0.001 * 0.43)).limit_length(load_n*0.36)

# Compute lateral deformation before torque allocation. The time bound also
# lets a stopped/reversing tire relax. An unloaded patch has no memory.
func prepare_contact(dt: float, capacity: float, relaxation_length: float) -> void:
	limit_n = capacity
	forward = forward.slide(normal).normalized()
	right = forward.cross(normal)
	longitudinal = forward.dot(velocity)
	lateral = right.dot(velocity)
	abs_active = false
	if limit_n <= 0.0:
		force = Vector2.ZERO
		slip_angle = 0.0
		side_response = 0.0
		tread_offset_m = 0.0
		slip = 0.0
		return
	var denom := maxf(absf(longitudinal), 2.5)
	slip_angle = atan2(lateral, denom)
	var rate := maxf(18.0, denom / maxf(relaxation_length, 0.01))
	var rolling := lerpf(side_response, -slip_angle * cornering_stiffness, 1.0 - exp(-dt * rate))
	# At rest a displaced tread can support a cross slope even at zero
	# velocity. Rolling or wheelspin replaces the rubber in the patch.
	var sweep := maxf(absf(longitudinal), absf(omega * rest.y))
	var adhesion := 1.0 - smoothstep(0.15, 2.5, maxf(sweep, absf(lateral)))
	if adhesion > 0.0:
		var renewal := sweep / maxf(0.01, relaxation_length)
		tread_offset_m = clampf((tread_offset_m - lateral * dt) / (1.0 + renewal * dt), -TREAD_TRAVEL_M, TREAD_TRAVEL_M)
		var elastic := tread_offset_m / TREAD_TRAVEL_M - 1.65 * lateral
		side_response = lerpf(rolling, elastic, adhesion)
	else:
		tread_offset_m = 0.0
		side_response = rolling

# Linear elastic region, quadratic shoulder with zero slope at peak, then
# a gradual fall to sliding friction. Both components use the same scale.
const PEAK := 1.38
const LINEAR := 2.0 - PEAK

static func traction_scale(demand: float) -> float:
	if demand <= LINEAR:
		return 1.0
	if demand < PEAK:
		var extension := demand - LINEAR
		return 1.0 - extension * extension / (2.0 * (PEAK - LINEAR) * demand)
	var excess := demand - PEAK
	return (0.82 + 0.18 / (1.0 + excess * excess * 0.42)) / demand

# Only the wheel inertia needs substeps. Return the mean force for one
# application at the contact by Jolt, never a sum of the substep forces.
func tire(dt: float, drive: float, brake: float, inertia: float, use_abs: bool) -> Vector2:
	axle_torque_nm = drive
	brake_request_nm = brake
	if limit_n <= 0:
		omega = move_toward(omega + drive * dt / inertia, 0, brake * dt / inertia)
		return Vector2.ZERO
	var denom := maxf(absf(longitudinal), 2.5)
	var total := Vector2.ZERO
	const STEPS := 12
	var step := dt / (STEPS * inertia)
	# Don't reverse slip in one substep when the contact load spikes.
	var stiffness := minf(10.0, denom / (limit_n * rest.y * rest.y * step))
	var regulate := use_abs and brake > 0.0 and absf(longitudinal) > 1.5
	var direction := signf(longitudinal)
	# Leave more lateral authority under trail braking. Release only brake
	# torque, never add angular momentum to a locked or airborne wheel.
	var target_slip := 0.125 * sqrt(maxf(0.25, 1.0 - side_response * side_response / (PEAK * PEAK)))
	var min_omega := (absf(longitudinal) - target_slip * denom) / rest.y
	for j in STEPS:
		var ratio := (omega * rest.y - longitudinal) / denom
		var demand := Vector2(ratio * stiffness, side_response)
		var patch := demand * (limit_n * traction_scale(demand.length()))
		omega += (drive - patch.x * rest.y) * step
		var reduction := brake * step
		if regulate and direction * omega - reduction < min_omega:
			reduction = maxf(0.0, direction * omega - min_omega)
			abs_active = true
		omega = move_toward(omega, 0, reduction)
		total += patch
	slip = (omega * rest.y - longitudinal) / denom
	return total / STEPS

func report() -> Dictionary:
	return {"contact": grounded, "contact_point": contact_point, "load_n": load_n, "compression": compression, "omega": omega,
		"slip_angle": slip_angle, "slip": slip, "surface": surface, "unknown_surface": grounded and not SURFACES.has(surface),
		"limit_n": limit_n, "longitudinal_n": force.x, "lateral_n": force.y,
		"axle_torque_nm": axle_torque_nm, "brake_request_nm": brake_request_nm,
		"depth_mm": depth_mm, "hydro": hydro, "water_drag_n": water_drag.length(),
		"abs": abs_active, "steering": angle}
