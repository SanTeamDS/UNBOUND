extends RefCounted

const Suspension := preload("../core/SuspensionV2.gd")
const TireModel := preload("../core/TireModel.gd")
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
# Calibration measured at nominal static axle load; payload fade is separate
# from the existing transient per-tire load sensitivity.
var front_elastic_load_scale := 1.0
var slide_falloff := 1.0
var tire_kind := 0
var flex := preload("TireFlex.gd").new()
var condition := preload("../core/TireCondition.gd").new()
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
# Surface profile is an area-weighted estimate of the *lateral* footprint.
# Contact geometry, solver limits, selected collider and water ownership remain separate.
var _mixed_profile := Vector2.ONE
var _mix_valid := false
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
	_mix_valid = false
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
	# Keep only the original central sample for material integration.
	var center_sample := best.duplicate()
	var shoulder_samples:Array[Dictionary] = [{}, {}]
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
		if _same_material_plane(center_sample, hit) and not _same_shape(center_sample, hit):
			shoulder_samples[side] = hit.duplicate()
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
	# Geometry first: a raised shoulder or longitudinal arc still owns its
	# complete original material. Blend only the unaltered coplanar center.
	if not center_sample.is_empty() and _same_shape(center_sample, best) and Vector3(best.position).distance_squared_to(center_sample.position) < 0.000001:
		_mix_profile(space, origin, end, across, center_sample, shoulder_samples)
	return best

func _same_shape(a:Dictionary,b:Dictionary) -> bool:
	return not a.is_empty() and not b.is_empty() and a.collider == b.collider and a.shape == b.shape

func _same_material_plane(a:Dictionary,b:Dictionary) -> bool:
	if a.is_empty() or b.is_empty():return false
	var body_a := a.collider as StaticBody3D
	var body_b := b.collider as StaticBody3D
	if body_a == null or body_b == null:return false
	if body_a != body_b and (body_a.constant_linear_velocity != body_b.constant_linear_velocity or body_a.constant_angular_velocity != Vector3.ZERO or body_b.constant_angular_velocity != Vector3.ZERO):return false
	var n:Vector3 = a.normal
	return n.dot(b.normal) >= 0.999 and absf(n.dot(Vector3(b.position)-Vector3(a.position))) <= 0.002

func _surface_label(hit:Dictionary) -> String:
	var body:Object = hit.collider
	if body is CollisionObject3D:
		var owner:Object = body.shape_owner_get_owner(body.shape_find_owner(hit.shape))
		if owner != null and owner.has_meta("surface"):
			return str(owner.get_meta("surface"))
	return str(body.get_meta("surface", "unknown"))

func _label_profile(label:String) -> Vector2:
	var result:Vector2 = SURFACES.get(label, Vector2.ONE)
	return result.lerp(SURFACES.wet, road_wetness) if label=="dry" and road_wetness>0.0 else result

func _mix_profile(space:PhysicsDirectSpaceState3D, origin:Vector3, end:Vector3,
		across:Vector3, center:Dictionary, shoulders:Array[Dictionary]) -> void:
	if shoulders[0].is_empty() and shoulders[1].is_empty():return
	var label := _surface_label(center)
	if not SURFACES.has(label):return
	var center_profile := _label_profile(label)
	var result := center_profile
	for side in 2:
		var shoulder:Dictionary = shoulders[side]
		if shoulder.is_empty():continue
		var other := _surface_label(shoulder)
		if other == label or not SURFACES.has(other):continue
		# The two valid level hits straddle a material boundary. Estimate
		# the occupied width only here (4 refinements = 6.75mm at 108mm half-width).
		var shift := across if side == 0 else -across
		var lo := 0.0
		var hi := 1.0
		var valid := true
		for i in 4:
			var mid := 0.5 * (lo + hi)
			ray.from = origin + shift * mid
			ray.to = end + shift * mid
			var sample := space.intersect_ray(ray)
			if not _same_material_plane(center, sample):
				valid = false
				break
			var material := _surface_label(sample)
			if material == label:
				lo = mid
			elif material == other:
				hi = mid
			else:
				valid = false
				break
		if valid:
			var occupied := 0.5 * (1.0 - 0.5 * (lo + hi))
			result += (_label_profile(other) - center_profile) * occupied
			_mix_valid = true
	_mixed_profile = result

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
		var reach := far
		# When a genuinely unsupported hub reaches a lower patch, its
		# wheel may also touch the exit lip in the .76R..R front quadrant.
		# Preserve the regular nine-ray path and its original valid hits.
		if hub.free and (not best.is_empty() or not edge.is_empty()):
			var extend: bool = edge.is_empty() or edge.normal.y < 0.35 or up.dot(edge.normal) <= 0.55
			if not extend:
				var previous_rise := up.dot(edge.position - zero)
				extend = center_normal.dot(edge.position - zero - up * center_height) < 0.006 or previous_rise > travel + 0.18 or (previous_rise <= height and absf(axis.dot(edge.normal)) < 0.0001)
			if extend:
				reach = radius
				far = reach
				ray.from = origin + axis * far
				ray.to = end + axis * far
				edge = space.intersect_ray(ray)
		if edge.is_empty() or edge.normal.y < 0.35 or up.dot(edge.normal) <= 0.55:
			continue
		var rise := up.dot(edge.position - zero)
		# Ignore continuous slopes, seams and tall obstacles above the axle.
		if center_normal.dot(edge.position - zero - up * center_height) < 0.006 or rise > travel + 0.18:
			continue
		if rise <= height and absf(axis.dot(edge.normal)) < 0.0001:
			continue
		var near := 0.0
		for i in (6 if reach == radius else 4):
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
		if tangent > far and tangent < reach:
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
	var last_stroke := compression
	var hit := _support(state.get_space_state(), zero, up, travel)
	grounded = not hit.is_empty()
	if not grounded or hub.free:
		var extension:float=hub.release(state.step,last_stroke,travel,weight_mass,freq,tire_kind)
		# A lower patch inside the ray's total travel is not a contact until
		# the finite-mass hub actually reaches it. No preload or tire force in air.
		if not grounded or compression < extension-0.001:
			grounded=false
			compression=extension
		else:
			hub.free=false
	load_n = 0
	surface = "air"
	contact_collider_id = hit.collider_id if grounded else 0
	if not grounded:
		hub.release_contact()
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
	if _mix_valid:
		profile = _mixed_profile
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
	hub.sample_supported(compression,state.step)
	load_n = weight_mass * Suspension.support(stroke, travel, rate, freq, damping, tire_kind, rest.z < 0,
		bump_scale, rebound_scale, bump_stop_scale)

func water_contact(dt: float, depth: float, tread: float, pressure: float) -> void:
	depth_mm = depth if grounded and load_n > 0 else 0.0
	water_drag = Vector3.ZERO
	if not grounded or load_n <= 0 or road_wetness == 0:
		hydro = 0.0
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

# Front carcass response on ordinary supported road: increase only the
# initial elastic gradient, preserving the original peak and sliding demand.
# The shared friction curve, available grip and hub torque are unchanged.
# Fade on loose/low-mu surfaces, hydroplaning, parking and at the slip peak.
const FRONT_ELASTIC_GAIN := [0.10, 0.14, 0.12] # Sport / Hatch / Offroad
static func road_front_stiffness(nominal:float, angle:float, speed:float,
		surface_grip:float, kind:int) -> float:
	var slip_alpha := absf(angle)
	var peak_ratio := slip_alpha * nominal / maxf(ContactPatch.CURVES[kind].x, 0.001)
	var elastic := 1.0 - smoothstep(0.50, 1.0, peak_ratio)
	var road := smoothstep(0.42, 0.84, surface_grip)
	var rolling := smoothstep(1.0, 3.8, absf(speed))
	var steering_slip := smoothstep(0.003, 0.015, slip_alpha)
	return nominal * (1.0 + FRONT_ELASTIC_GAIN[kind] * elastic * road * rolling * steering_slip)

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
	var effective_stiffness := cornering_stiffness
	if rest.z < 0.0:
		var tuned := road_front_stiffness(cornering_stiffness, slip_angle, longitudinal,
			profile.x * (1.0 - 0.92 * hydro), tire_kind)
		effective_stiffness = lerpf(cornering_stiffness, tuned, front_elastic_load_scale)
	var rolling := flex.update(dt, slip_angle, longitudinal, effective_stiffness, relaxation_length,
			load_n if reference_n > 0 else capacity, reference_n, camber_rad)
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
	flex.set_work_capacity(limit_n, relaxation_length, effective_stiffness, TREAD_TRAVEL_M)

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
var _dissipation := 0.0
var _total := Vector2.ZERO

func begin_tire(dt: float, drive: float, brake: float, inertia: float, use_abs: bool, count: int) -> void:
	axle_torque_nm = drive
	brake_request_nm = brake
	_total = Vector2.ZERO
	_dissipation = 0.0
	_denom = maxf(absf(longitudinal), 2.5)
	var step := dt / (count * inertia)
	_stiffness = minf(10.0, _denom / (limit_n * rest.y * rest.y * step))
	_curve = CURVES[tire_kind]
	_curve.z *= slide_falloff
	_recovery = 1.0 - exp(-dt / (count * _curve.w))
	_regulate = use_abs and brake > 0.0 and absf(longitudinal) > 1.5
	if _regulate:
		var target := 0.125 * sqrt(maxf(0.25, 1.0 - side_response * side_response / (_curve.x * _curve.x)))
		_min_omega = (absf(longitudinal) - target * _denom) / rest.y

func net_torque() -> float:
	var ratio := (omega * rest.y - longitudinal) / _denom
	var patch := contact.solve(ratio, side_response, _stiffness, limit_n, _curve, _recovery,
			condition.street_compound and ratio * longitudinal > 0.0)
	_dissipation += maxf(0.0, patch.x * ratio * _denom)
	_total += patch
	return axle_torque_nm - patch.x * rest.y

func advance_hub(delta_omega: float, step: float) -> void:
	omega += delta_omega
	var reduction := brake_request_nm * step
	if _regulate and signf(longitudinal) * omega - reduction < _min_omega:
		reduction = maxf(0.0, signf(longitudinal) * omega - _min_omega)
		abs_active = true
	omega = move_toward(omega, 0, reduction)

func end_tire(dt: float, count: int) -> Vector2:
	slip = (omega * rest.y - longitudinal) / _denom
	# Body velocity and lateral demand are constant over the hub substeps;
	# the rigid body receives the average force. Account for the actual
	# applied work once, independent of the number of hub integrations.
	var averaged := _total / count
	averaged.y = flex.limit_returned_work(averaged.y, lateral, dt)
	condition.update(dt, _dissipation / count + flex.lateral_heat_w, longitudinal, maxf(road_wetness, hydro))
	return averaged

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
		advance_hub(net_torque() * step, step)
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
