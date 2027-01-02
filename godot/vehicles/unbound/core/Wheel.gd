extends RefCounted

const Suspension := preload("SuspensionV2.gd")
const TireModel := preload("TireModel.gd")
const SURFACES := {
	"dry": Vector2(1, 1), "wet": Vector2(0.72, 1.1),
	"gravel": Vector2(0.58, 2.3), "grass": Vector2(0.48, 3), "ice": Vector2(0.15, 0.6)
}

var node: Node3D
var rest: Vector3
var ray := PhysicsRayQueryParameters3D.new()
# Sample just inside the rounded shoulders of the 245 mm tire.
const TREAD_HALF_M := 0.108
var offset := Vector3.ZERO
var contact_point: Vector3 = Vector3.ZERO
var contact_collider_id := 0
var cornering_stiffness := 8.0
var slide_falloff := 1.0
var tire_kind := 0
var flex := preload("TireFlex.gd").new()
var condition := preload("TireCondition.gd").new()
var reference_n := 0.0
var camber_rad := 0.0
var link_camber := 0.0
var hub := preload("Unsprung.gd").new()
const ContactPatch := preload("ContactPatch.gd")
var contact := ContactPatch.new()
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
var diff_nm := 0.0
var driver_brake_nm := 0.0
var tcs_brake_nm := 0.0
var esc_brake_nm := 0.0
var brake_request_nm := 0.0
var surface := "air"
var profile := Vector2.ONE
var road_wetness := 0.0
var depth_mm := 0.0
var hydro := 0.0
var hydro_critical_speed_mps := 0.0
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
	node.basis = Basis(Vector3.UP, -angle) * Basis(Vector3.BACK, -link_camber) * Basis(Vector3.RIGHT, spin)

# Three longitudinal strips share the same ray query. A plane takes nine
# rays, with refinement only for a raised edge or a missing center.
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
	compression = height
	best = _arc(space, zero, up, travel, center_height, center_normal, best)
	var center_support := compression
	var across := forward.cross(up) * TREAD_HALF_M
	for side in 2:
		var shift := across if side == 0 else -across
		var shoulder := zero + shift
		ray.from = origin + shift
		ray.to = end + shift
		var hit := space.intersect_ray(ray)
		var previous := compression
		if not hit.is_empty() and hit.normal.y >= 0.35 and up.dot(hit.normal) > 0.55:
			var rise := up.dot(hit.position - zero)
			if rise > compression and rise <= travel + 0.18 and center_normal.dot(hit.position - zero - up * center_height) >= 0.006:
				compression = rise
			else:
				hit.clear()
		elif not hit.is_empty():
			hit.clear()
		# Compare to the original center plane even on a bank.
		var plane := center_height - center_normal.dot(shift) / up.dot(center_normal)
		hit = _arc(space, shoulder, up, travel, plane, center_normal, hit)
		if compression <= previous:
			continue
		# Find the inner edge of the raised patch. Blend its contribution
		# by overlap, keeping the actual collider, surface and contact point.
		var near := 0.0
		var far := 1.0
		var along := forward * forward.dot(hit.position - shoulder)
		for i in 4:
			var mid := (near + far) * 0.5
			var delta := along + shift * mid
			ray.from = origin + delta
			ray.to = end + delta
			var sample := space.intersect_ray(ray)
			if not sample.is_empty() and sample.normal.y >= 0.35 and up.dot(sample.normal) > 0.55 and absf(hit.normal.dot(sample.position - hit.position)) < 0.005:
				far = mid
				hit = sample
			else:
				near = mid
		var blended := lerpf(center_support, compression, 1.0 - smoothstep(0.0, 1.0, near))
		compression = maxf(previous, blended)
		if blended > previous:
			best = hit
	return best

func _arc(space: PhysicsDirectSpaceState3D, zero: Vector3, up: Vector3, travel: float,
		center_height: float, center_normal: Vector3, best: Dictionary) -> Dictionary:
	var origin := zero + up * (rest.y + travel)
	var end := zero - up * travel
	var height := compression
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
		if rise <= height and absf(axis.dot(edge.normal)) < 0.0001:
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

func probe(state: PhysicsDirectBodyState3D, travel: float, weight_mass: float, freq: float, damping: float,
		bump_scale := 1.0, rebound_scale := 1.0, bump_stop_scale := 1.0) -> void:
	var pose := state.transform
	var up := pose.basis.y
	var zero := pose * Vector3(rest.x, 0, rest.z)
	forward = (-pose.basis.z).rotated(up, -angle)
	var hit := _support(state.get_space_state(), zero, up, travel)
	grounded = not hit.is_empty()
	contact_collider_id = hit.collider_id if grounded else 0
	load_n = 0
	surface = "air"
	if not grounded:
		hub.reset()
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
		# Rain film leaves tread contact. Standing water removes grip
		# separately in water_contact, according to depth and wheel speed.
		profile = profile.lerp(Vector2(0.83, 1.1), road_wetness)
		surface = "wet"
	normal = hit.normal
	offset = hit.position - pose.origin
	velocity = state.linear_velocity + state.angular_velocity.cross(offset - state.center_of_mass)
	if body is RigidBody3D:
		velocity -= body.linear_velocity + body.angular_velocity.cross(hit.position - body.to_global(body.center_of_mass))
	elif body is StaticBody3D:
		velocity -= body.constant_linear_velocity + body.constant_angular_velocity.cross(hit.position - body.global_position)
	var rate := -velocity.dot(normal) / up.dot(normal)
	var stroke := hub.update(state.step, compression, rate, tire_kind)
	compression = clampf(stroke, -travel, travel)
	load_n = weight_mass * Suspension.support(stroke, travel, rate, freq, damping, tire_kind, rest.z < 0,
		bump_scale, rebound_scale, bump_stop_scale)

func water_contact(dt: float, depth: float, tread: float, pressure: float) -> void:
	depth_mm = depth if grounded and load_n > 0 else 0.0
	water_drag = Vector3.ZERO
	if not grounded or load_n <= 0 or road_wetness == 0:
		hydro = 0.0
		hydro_critical_speed_mps = 0.0
		depth_mm = 0.0
		return
	var flow := velocity.slide(normal)
	var speed := flow.length()
	# Calibrated game model, not a road-safety threshold. Drainage limits lift.
	var critical := 23.0 * sqrt(pressure/230.0) * pow(clampf(load_n/3500.0,0.4,1.8),0.12) * sqrt(clampf(tread/8.0,0.125,1.5))
	hydro_critical_speed_mps = critical
	var lift := TireModel.aquaplaning_fraction(speed, depth_mm, pressure, load_n, tread)
	hydro = lerpf(hydro, lift, 1.0-exp(-dt*(18.0 if lift > hydro else 9.0)))
	# Drag of the displaced water opposes motion independently of tread friction.
	water_drag = (-flow.normalized() * TireModel.water_drag(speed, depth_mm)).limit_length(load_n*0.36) if speed > 0.01 else Vector3.ZERO

# Compute lateral deformation before torque allocation. The time bound also
# lets a stopped/reversing tire relax. An unloaded patch has no memory.
func prepare_contact(dt: float, capacity: float, relaxation_length: float) -> void:
	limit_n = capacity * condition.grip_factor
	forward = forward.slide(normal).normalized()
	right = forward.cross(normal)
	longitudinal = forward.dot(velocity)
	lateral = right.dot(velocity)
	abs_active = false
	if limit_n <= 0.0:
		contact.available = 1.0
		flex.reset()
		force = Vector2.ZERO
		slip_angle = 0.0
		side_response = 0.0
		tread_offset_m = 0.0
		slip = 0.0
		return
	var denom := maxf(absf(longitudinal), 2.5)
	slip_angle = atan2(lateral, denom)
	var lock_slip := 1.0 - absf(omega * rest.y) / denom
	var sliding := smoothstep(0.45, 0.95, lock_slip) * smoothstep(2.5, 5.0, absf(longitudinal))
	var rolling := flex.update(dt, slip_angle, longitudinal, cornering_stiffness, relaxation_length,
			load_n if reference_n > 0 else capacity, reference_n, camber_rad, sliding)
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

const CURVES := ContactPatch.CURVES
const PEAK := ContactPatch.PEAK
const LINEAR := ContactPatch.LINEAR

static func traction_scale(demand: float) -> float:
	return ContactPatch.traction_scale(demand)

# Per-tick constants shared by the independent and coupled hub solvers.
var _denom := 0.0
var _stiffness := 0.0
var _curve := Vector4.ZERO
var _recovery := 0.0
var _min_omega := 0.0
var _regulate := false
var _brake_reduction := 0.0
var _longitudinal_sign := 0.0
var _rolling_radius := 0.0
var _street_compound := false
var _dissipation := 0.0
var _total := Vector2.ZERO

func begin_tire(dt: float, drive: float, brake: float, inertia: float, use_abs: bool, count: int) -> void:
	axle_torque_nm = drive
	brake_request_nm = brake
	_total = Vector2.ZERO
	_dissipation = 0.0
	_denom = maxf(absf(longitudinal), 2.5)
	var step := dt / (count * inertia)
	# These inputs stay fixed while the independent or coupled hub solver substeps.
	_rolling_radius = rest.y
	_brake_reduction = brake * step
	_longitudinal_sign = signf(longitudinal)
	_street_compound = condition.street_compound
	_stiffness = minf(10.0, _denom / (limit_n * _rolling_radius * _rolling_radius * step))
	_curve = CURVES[tire_kind]
	# Gross wheelspin renews the patch much faster than the road moves.
	# A locked brake (slip = -1) and normal launch slip keep the base curve.
	var overspeed := (absf(omega * _rolling_radius) - absf(longitudinal)) / _denom
	_curve.y *= 1.0 - 0.24 * smoothstep(1.5, 4.0, overspeed)
	_curve.z *= slide_falloff
	_recovery = 1.0 - exp(-dt / (count * _curve.w))
	_regulate = use_abs and brake > 0.0 and absf(longitudinal) > 1.5
	if _regulate:
		var target := 0.125 * sqrt(maxf(0.25, 1.0 - side_response * side_response / (_curve.x * _curve.x)))
		_min_omega = (absf(longitudinal) - target * _denom) / _rolling_radius

func net_torque() -> float:
	var ratio := (omega * _rolling_radius - longitudinal) / _denom
	var patch := contact.solve(ratio, side_response, _stiffness, limit_n, _curve, _recovery,
			_street_compound and ratio * longitudinal > 0.0)
	_dissipation += maxf(0.0, patch.x * ratio * _denom - patch.y * lateral)
	_total += patch
	return axle_torque_nm - patch.x * _rolling_radius

func advance_hub(delta_omega: float) -> void:
	omega += delta_omega
	var reduction := _brake_reduction
	if _regulate:
		var signed_omega := _longitudinal_sign * omega
		if signed_omega - reduction < _min_omega:
			reduction = maxf(0.0, signed_omega - _min_omega)
			abs_active = true
	omega = move_toward(omega, 0, reduction)

func end_tire(dt: float, count: int) -> Vector2:
	slip = (omega * rest.y - longitudinal) / _denom
	condition.update(dt, _dissipation / count, longitudinal, maxf(road_wetness, hydro))
	return _total / count

# Resolve the elastic slope at walking speed instead of softening the tire
# when one hub step would overshoot rolling speed. Bound work under impacts.
func tire_steps(dt: float, inertia: float) -> int:
	var elastic := 10.0 * dt * limit_n * rest.y * rest.y / (inertia * maxf(absf(longitudinal), 2.5))
	var budget := clampi(roundi(dt * 2880.0), 1, 96)
	return clampi(maxi(roundi(dt * 720.0), ceili(elastic)), 1, budget)

func tire(dt: float, drive: float, brake: float, inertia: float, use_abs: bool) -> Vector2:
	if limit_n <= 0:
		axle_torque_nm = drive
		brake_request_nm = brake
		contact.available = 1.0
		condition.update(dt, 0, longitudinal, 0)
		var losses := 0.8 + 0.035 * absf(omega)
		omega = move_toward(omega + drive * dt / inertia, 0, (brake + losses) * dt / inertia)
		return Vector2.ZERO
	var count := tire_steps(dt, inertia)
	var step := dt / (count * inertia)
	begin_tire(dt, drive, brake, inertia, use_abs, count)
	for j in count:
		advance_hub(net_torque() * step)
	return end_tire(dt, count)

func report() -> Dictionary:
	return {"temperature_c": condition.temperature_c, "pressure_bar": condition.pressure_bar,
		"wear": condition.wear, "aligning_nm": flex.aligning_nm, "camber_rad": camber_rad,
		"contact": grounded, "contact_point": contact_point, "load_n": load_n, "compression": compression, "omega": omega,
		"slip_angle": slip_angle, "slip": slip, "surface": surface, "unknown_surface": grounded and not SURFACES.has(surface),
		"limit_n": limit_n, "longitudinal_n": force.x, "lateral_n": force.y,
		"axle_torque_nm": axle_torque_nm, "brake_request_nm": brake_request_nm,
		"depth_mm": depth_mm, "hydro": hydro, "water_drag_n": water_drag.length(),
		"aquaplaning": hydro > 0.35, "aquaplaning_speed_mps": hydro_critical_speed_mps,
		"abs": abs_active, "steering": angle}
