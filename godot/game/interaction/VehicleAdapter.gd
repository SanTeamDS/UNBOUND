extends Node3D
## Integration facade around the unchanged lab RigidBody3D controller.
## The adapter is an identity child of the physical body; it must not move,
## freeze, or drive the chassis itself. All forces remain in VehicleController.
signal driver_owner_changed(owner: Node)
signal parked_changed(parked: bool)
const VEHICLE_LAYER := 16
const STATIC_LAYER := 1
const PLAYER_LAYER := 2
const PROP_LAYER := 8
const SUPPORT_LAYER := 32
const STOP_LINEAR := 0.24
const STOP_ANGULAR := 0.35
const RELEASE_ZONE := 0.08
var body: RigidBody3D
var view: Node
var _driver_owner: Node
var _pose_profile: RefCounted
var _modal := false
var _released := false
var _door := 0.0
var _parking := true
var _rest_time:=0.0
var _managed_sleep:=false
# Unattended moving departure: no synthetic brake, throttle or body reset.
var _exit_coast:=false
var _unattended_coast:=false
const PARK_SLEEP_DELAY:=0.85


## Called before the body is added to the tree. The baseline _ready builds wheel
## rays with road_mask, so the support mask must already be configured at that point.
static func configure_body(vehicle: RigidBody3D) -> void:
	vehicle.collision_layer = VEHICLE_LAYER
	vehicle.collision_mask = STATIC_LAYER | PLAYER_LAYER | PROP_LAYER | VEHICLE_LAYER
	vehicle.set("road_mask", SUPPORT_LAYER)
	# Gameplay contact records allow an anchored street lamp to respond only to a real impact.
	vehicle.max_contacts_reported = maxi(vehicle.max_contacts_reported, 8)

func bind(vehicle: RigidBody3D, profile: RefCounted = null, visual: Node = null) -> void:
	assert(vehicle == get_parent(), "VehicleAdapter must be attached to its physical body")
	transform = Transform3D.IDENTITY
	body = vehicle
	view = visual
	_pose_profile = null
	if profile != null and profile.has_method("bind") and profile.bind(body):
		_pose_profile = profile
	_door = 0.0
	_apply_park()

## Profile can be installed after a successful separate geometry/door preparation.
## Never expose the interaction prompt for a closed, unvalidated cabin.
func install_profile(profile: RefCounted) -> bool:
	if profile == null or is_occupied() or not can_transition():
		return false
	if not profile.has_method("bind") or not profile.bind(body):
		return false
	_pose_profile = profile
	return has_seat()

func has_seat() -> bool:
	return is_instance_valid(body) and _pose_profile != null and _pose_profile.has_method("is_ready") and _pose_profile.is_ready()

func uses_static_transfer() -> bool:
	return has_seat() and _pose_profile.has_method("transfer_only") and _pose_profile.transfer_only()

func access_sides() -> Array[int]:
	if uses_static_transfer(): return _pose_profile.access_sides()
	return [-1]

func access_point(side: int) -> Vector3:
	if not has_seat():return Vector3.INF
	return body.to_global(_pose_profile.approach_for(side)) if uses_static_transfer() else get_anchor("approach_left").origin

func set_access_side(side:int)->void:
	if uses_static_transfer():_pose_profile.set_access_side(side)

func get_anchor(key: StringName) -> Transform3D:
	if not has_seat():
		return Transform3D(Basis.IDENTITY, Vector3.INF)
	return body.global_transform * _pose_profile.get_anchor(key)

func approach_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	if has_seat():
		for point: Vector3 in _pose_profile.approach_points():
			points.append(body.to_global(point))
	return points

func get_door_sweep() -> Dictionary:
	if not has_seat():
		return {}
	return _pose_profile.get_door_sweep()

func get_door_ratio() -> float:
	return _door

func set_door_ratio(value: float) -> void:
	if not has_seat():
		return
	_door = clampf(value, 0.0, 1.0)
	_pose_profile.set_door_ratio(_door)

func contact_transform() -> Transform3D:
	return body.global_transform

func get_real_velocity() -> Vector3:
	return body.linear_velocity if is_instance_valid(body) else Vector3.ZERO

func get_rid() -> RID:
	return body.get_rid() if is_instance_valid(body) else RID()

## Signed longitudinal speed for old HUD; full planar km/h + gear are available
## from the new controller's telemetry. No direct writes to linear velocity here.
func get_speed_mps() -> float:
	if not is_instance_valid(body):
		return 0.0
	return -body.linear_velocity.dot(body.global_basis.z)

func get_steering_angle() -> float:
	return float(body.get("steering")) if is_instance_valid(body) else 0.0

func get_telemetry() -> Dictionary:
	return body.get_telemetry() if is_instance_valid(body) else {}

func can_transition() -> bool:
	if not is_instance_valid(body):
		return false
	return body.linear_velocity.length() <= STOP_LINEAR and body.angular_velocity.length() <= STOP_ANGULAR and body.global_basis.y.normalized().dot(Vector3.UP) >= cos(deg_to_rad(20.0))

func get_driver_owner() -> Node:
	return _driver_owner if is_instance_valid(_driver_owner) else null

func is_occupied() -> bool:
	return get_driver_owner() != null

## A driver must own the command channel. One claimant at a time; commands from
## Walking HUD / another DriverInput / stale seat transition are rejected.
## Interaction itself is gated by profile validation in VehicleSession.
func claim_driver(owner: Node) -> bool:
	if not is_instance_valid(owner) or not can_transition() or _modal:
		return false
	if is_occupied() and _driver_owner != owner:
		return false
	_driver_owner = owner
	_exit_coast=false;_unattended_coast=false
	_wake()
	_released = false # require neutral release after every owner transfer/focus pause
	_apply_park()
	driver_owner_changed.emit(owner)
	return true

func release_driver(owner: Node) -> bool:
	if get_driver_owner() != owner or not is_instance_valid(owner):
		return false
	_driver_owner = null
	_exit_coast=false;_unattended_coast=false
	_rest_time=0.
	_released = false
	_apply_park()
	driver_owner_changed.emit(null)
	return true

# Keep the owner during the concealed fade; a blocked moving departure can
# return to driving without claiming an already moving chassis.
func begin_exit_coast(owner:Node)->bool:
	if get_driver_owner()!=owner or _modal:return false
	_exit_coast=true
	body.set_command(0.,0.,0.,0.,false)
	_set_parking(false)
	return true

func cancel_exit_coast(owner:Node)->void:
	if get_driver_owner()!=owner:return
	_exit_coast=false
	_released=false
	_apply_park()

func release_driver_coast(owner:Node)->bool:
	if get_driver_owner()!=owner or not _exit_coast:return false
	_driver_owner=null
	_exit_coast=false;_unattended_coast=true
	_rest_time=0.;_released=false
	body.set_command(0.,0.,0.,0.,false)
	_set_parking(false)
	driver_owner_changed.emit(null)
	return true

func clear_drive() -> void:
	_released = false
	if _exit_coast or _unattended_coast:
		body.set_command(0.,0.,0.,0.,false)
		return
	_apply_park()

func set_modal(open: bool) -> void:
	_modal = open
	clear_drive()
	# The scene coordinator may pause SceneTree. We must not disable
	# _physics_process on RigidBody3D or mutate freeze; Jolt owns movement.

func submit_drive_command(owner: Node, steer: float, throttle: float, brake: float, handbrake: float = 0.0, allow_direction_change:=true) -> bool:
	if not is_instance_valid(body) or _modal or not is_instance_valid(owner) or owner != get_driver_owner() or _exit_coast:
		return false
	if not is_finite(steer) or not is_finite(throttle) or not is_finite(brake) or not is_finite(handbrake):
		clear_drive()
		return false
	var s := clampf(steer, -1.0, 1.0)
	var g := clampf(throttle, 0.0, 1.0)
	var b := clampf(brake, 0.0, 1.0)
	var h := clampf(handbrake, 0.0, 1.0)
	if not _released:
		if maxf(absf(s), maxf(g, maxf(b,h))) >= RELEASE_ZONE:
			_apply_park()
			return false
		_released = true
	# Preserve native reverse behavior: fresh brake press after stop selects
	# reverse, a hold does not. No alternative direction logic is added.
	# In contradictory auto-forward/reverse pedal commands choose service brake;
	# manual always prioritizes brake rather than applying motor torque.
	var conflict := g > RELEASE_ZONE and b > RELEASE_ZONE
	if conflict:
		if not bool(body.get("manual")) and int(body.get("gear")) < 0:
			b = 0.0
		else:
			g = 0.0
	body.set_command(s,g,b,h,not conflict and allow_direction_change)
	_set_parking(false)
	return true

func _set_parking(value: bool) -> void:
	if _parking == value:
		return
	_parking = value
	parked_changed.emit(value)

## Park physically, not by setting position/velocity. Brake & handbrake
## hold on slopes and keep native reverse logic from interpreting parking
## as a new reverse request. The reverse pedal mapping is base-native.
func _apply_park() -> void:
	if not is_instance_valid(body):
		return
	var reverse := not bool(body.get("manual")) and int(body.get("gear")) < 0
	body.set_command(0.0, 1.0 if reverse else 0.0, 0.0 if reverse else 1.0, 1.0)
	_set_parking(true)

func reset_at(where: Transform3D) -> void:
	if not is_instance_valid(body):
		return
	set_door_ratio(0.0)
	_wake()
	_driver_owner = null
	_exit_coast=false;_unattended_coast=false
	_released = false
	body.reset_vehicle(where)
	_apply_park()
	driver_owner_changed.emit(null)

# Only an unoccupied car with four real, settled supports can sleep.
# The RigidBody remains in Jolt; contacts/impulses or a seat claim wake it.
func _wake()->void:
	if not is_instance_valid(body):return
	_managed_sleep=false;_rest_time=0.
	body.can_sleep=false;body.sleeping=false

func _settled()->bool:
	if not body.has_method("get_telemetry") or not "wheels" in body:return false
	if body.linear_velocity.length()>.025 or body.angular_velocity.length()>.025:return false
	if body.global_basis.y.dot(Vector3.UP)<.985 or body.wheels.size()!=4:return false
	var load:=0.
	for wheel in body.wheels:
		if not wheel.grounded or wheel.load_n<=0. or absf(wheel.omega)>.15:return false
		load+=wheel.load_n
	return absf(load-body.mass*9.81)<body.mass*9.81*.12

func _physics_process(dt: float) -> void:
	if not is_instance_valid(body):
		return
	if _exit_coast:
		body.set_command(0.,0.,0.,0.,false)
		return
	if _unattended_coast:
		# Let Jolt/tire/engine drag dissipate motion. Only engage parking
		# once nearly at rest, level enough and supported; never stop by
		# overwriting velocity or freeze an airborne/tipping car.
		var support_count:=0
		for wheel in body.wheels:
			if wheel.grounded and wheel.load_n>0.:support_count+=1
		if not can_transition() or support_count<3:
			body.set_command(0.,0.,0.,0.,false)
			return
		_unattended_coast=false
	if get_driver_owner() == null or _modal or not _released:
		_apply_park()
	if is_occupied():
		if _managed_sleep or body.sleeping:_wake()
		return
	if _managed_sleep:
		if body.sleeping:return
		# Jolt woke the parked chassis on a genuine contact; resume its
		# full wheel solver before it can settle again.
		_wake()
	if not _settled():
		_rest_time=0.;return
	_rest_time+=dt
	if _rest_time>=PARK_SLEEP_DELAY:
		_managed_sleep=true
		body.can_sleep=true
		body.sleeping=true

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED]:
		clear_drive()
