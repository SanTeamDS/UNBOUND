extends CharacterBody3D
## Original mobile prototype player. Coordinates: feet origin, Y up, forward -Z.
## The three equipment props are fictional game-assessment placeholders; their
## button interaction emits an abstract target marker rather than ballistics.
signal action_changed(action: String)
signal weapon_changed(mode: int)
signal attack_started(mode: int)
signal test_hit(mode: int, target: Node)
signal parkour_rejected(reason: String)

const TERRAIN_PRESENTATION=preload("res://game/player/terrain_presentation.gd")
const EQUIPMENT_PRESENTATION=preload("res://game/player/equipment/fx/EquipmentPresentation.gd")
const WORLD_MASK := 1 # Static geometry for parkour/terrain sensing.
const BODY_BLOCKERS := WORLD_MASK | 8 | 16 # Dynamic props + vehicles obstruct feet and camera.
const TARGET_MASK := 4
const RADIUS := 0.32
const HEIGHT := 1.8
const CENTER := Vector3(0, 0.9, 0)
const WALK_SPEED := 3.2
const RUN_SPEED := 6.2
const GRAVITY := 15.0
const JUMP_SPEED := 5.35
const RUN_JUMP_SPEED := 5.95
const MAX_LEDGE := 2.65
const MEDIUM_LEDGE := 1.62
const LOW_LEDGE := 0.92
const PARKOUR_STEP := 0.035
const CONTEXT_REACH := 1.30
const WALK_COMPONENT := 3.2 # preserved name for old benchmark scripts
const WALK_PACE := 1.52
const WALK_BAND_END := 0.53
var _walking_latched := false
var _fall_apex := -INF
var _landing_variant := "normal"
var _last_drop := 0.0
var _roll_elapsed := -1.0
var _roll_heading := Vector3.ZERO
# Physical heavy-impact recovery clock, shared with the display selector.
# Negative elapsed means ordinary locomotion (the last variant stays historical).
var _impact_elapsed := -1.0
var _impact_duration := 0.0
var _impact_heading := Vector3.ZERO
var _impact_entry_speed := 0.0
var _brace_room_shape := BoxShape3D.new()
var _brace_room_query := PhysicsShapeQueryParameters3D.new()
var _roll_room_shape := BoxShape3D.new()
var _roll_room_query := PhysicsShapeQueryParameters3D.new()
const STEP_HEIGHT := 0.30
const AIR_GRIP_SENSOR:=preload("res://game/player/air_grip_sensor.gd")
# Per-frame last candidate, not an input buffer or forecast.
var _grip_sensor:=AIR_GRIP_SENSOR.new()
var _air_grip:Dictionary={}
var _air_hanging:=false
var _air_wall_pose:Dictionary={}
var _release_face:Dictionary={}
var _hang_release_delay:=0.0
var _hang_retry_queued:=false
var _grip_retry_delay:=0.0
# Source-derived root alignment profiles, measured on the actual Kevin target
# using the unedited native KinemIQ clip at 60 Hz. Vector3(time, offset before
# lip, vertical whole-model offset). No new anatomical animation.
const NATIVE_VAULT_ANCHOR = [Vector3(0.000000,1.140000,0.000000), Vector3(0.130000,1.140000,0.000000), Vector3(0.160000,1.140000,-0.130000), Vector3(0.190000,1.140000,-0.120000), Vector3(0.205000,1.140000,0.000000), Vector3(0.390000,1.140000,0.000000), Vector3(0.425000,1.140000,-0.130000), Vector3(0.460000,1.140000,-0.090000), Vector3(0.490000,1.140000,0.000000), Vector3(0.733000,1.140000,0.000000)]
const NATIVE_MANTLE_ANCHOR = [Vector3(0.000000,0.820000,0.000000), Vector3(0.100000,0.820000,0.000000), Vector3(0.130000,0.820000,-0.170000), Vector3(0.155000,0.840000,-0.130000), Vector3(0.180000,0.880000,0.000000), Vector3(0.240000,0.960000,0.000000), Vector3(0.276000,1.035000,-0.080000), Vector3(0.293000,1.080000,-0.200000), Vector3(0.325000,1.080000,-0.200000), Vector3(0.350000,1.100000,-0.130000), Vector3(0.360000,1.100000,-0.060000), Vector3(0.375000,1.060000,-0.040000), Vector3(0.440000,0.950000,-0.040000), Vector3(0.550000,0.820000,-0.050000), Vector3(0.667000,0.820000,-0.076000)]
const NATIVE_CLIMB_ANCHOR = [Vector3(0.000000,0.920000,0.000000), Vector3(0.200000,0.920000,0.000000), Vector3(0.300000,0.750000,0.000000), Vector3(0.367000,0.505000,0.010000), Vector3(0.400000,0.530000,-0.010000), Vector3(0.433000,0.605000,-0.010000), Vector3(0.467000,0.605000,-0.010000), Vector3(0.500000,0.655000,-0.010000), Vector3(0.533000,0.655000,-0.050000), Vector3(0.567000,0.755000,-0.110000), Vector3(0.600000,0.880000,-0.230000), Vector3(0.633000,0.880000,-0.230000), Vector3(0.667000,0.880000,-0.170000), Vector3(0.700000,0.905000,-0.190000), Vector3(0.733000,0.905000,-0.190000), Vector3(0.817000,0.920000,-0.100000), Vector3(0.900000,0.920000,-0.040000), Vector3(0.967000,0.920000,-0.100000), Vector3(1.050000,0.920000,-0.120000), Vector3(1.133000,0.920000,-0.100000), Vector3(1.217000,0.920000,-0.100000), Vector3(1.300000,0.920000,-0.153000)]

var rig: Node3D
const CAMERA_HEIGHT := 1.48
var _equipment_presentation: Node3D
var camera: Camera3D
var camera_base_fov := 65.0
var camera_control_enabled := true
var body_shape: CapsuleShape3D
var camera_shape: SphereShape3D
var _camera_query: PhysicsShapeQueryParameters3D
var _body_query: PhysicsShapeQueryParameters3D
var yaw := 0.0
var pitch := 0.28
var _target_yaw := 0.0
var _target_pitch := 0.28
var _camera_distance := 4.3
var _camera_offset := 4.3
var _camera_shoulder := 0.26
var _camera_pivot_y := 0.0
var _camera_initialized := false
# Door-local camera anticipation, armed only by a real accepted leaf push.
var _door_camera_root: Node3D
var _door_camera_leaf: Node3D
var _door_camera_left := 0.0
var _terrain_presentation=TERRAIN_PRESENTATION.new()
var _visual_velocity := Vector3.ZERO
# Actual slide-contact episodes. Values are physics-frame last contact and
# last impulse; no per-frame force or proximity trigger.
var _foot_prop_contacts: Dictionary = {}
var _foot_approach_hit := KinematicCollision3D.new()
var _foot_sweep_hit: KinematicCollision3D
var _foot_sweep_at := Vector3.ZERO
var _move := Vector2.ZERO
var _look_delta := Vector2.ZERO
var _sprint := false
var _aim := false
# The upper-body action is longer than its button pulse. Let the avatar
# turn into the screen-facing presentation, also when the stick is held sideways.
# This timer does not select objects or change locomotion speed.
var _view_action_time := 0.0
var _jump_pending := false
var _jump_held := false
var _parkour_pending := false
var _attack_pending := false
var _wanted_weapon := 0
var weapon_mode := 0
var action := "idle"
var grounded := false
var attack_phase := 0.0
var _attack_remaining := 0.0
var _attack_duration := 0.4
var _land_remaining := 0.0
var _coyote := 0.0
var _jump_buffer := 0.0
var _parkour_points: Array[Vector3] = []
var _parkour_kind := ""
var _parkour_duration := 0.0
var _parkour_times: Array[float] = []
var _parkour_smooth := false
var _parkour_contact_world := Vector3.ZERO
var _parkour_height := 0.0
var parkour_progress := 0.0
var _post_parkour_grace := 0.0
var _jump_context := "JUMP"
var _context_delay := 0.0
var _parkour_elapsed := 0.0
var _parkour_start_tangent := Vector3.ZERO
var _parkour_end_tangent := Vector3.ZERO
var _parkour_airborne := false
var _native_anchor_kind:=""
var _native_anchor_edge:=Vector3.ZERO
# Cached plane from already-performed context probes; visual guard only.
var _visual_wall_point:=Vector3.ZERO
var _visual_wall_into:=Vector3.ZERO
var _visual_wall_ttl:=0.0

var _native_anchor_floor:=0.0
var _native_entry_phase:=0.0
var _native_entry_setback:=0.0
# For height-adapted native climbs, only the whole source origin moves.
# The accepted nominal 2 m clip remains unmodified.
var _native_entry_floor_offset:=0.0
var _native_floor_blend_from:=0.0
var _native_floor_blend_to:=1.0
# Alternate safe deck centre; applied to the whole visual root only after hand release.
var _native_exit_shift:=Vector3.ZERO
# Grounded contextual plant plan only; never used by the airborne catch sensor.
var _ground_plant:Dictionary={}

var _parkour_entry_speed := 0.0
var _parkour_depth := 0.0
var _jump_kind := "stand"
var _jump_elapsed := 0.0
var _jump_flight := 2.0*JUMP_SPEED/GRAVITY
var _jump_takeoff_speed := 0.0
var _jump_impact := 0.0
var _jump_active := false
var _parkour_facing := Vector3.FORWARD
var _last_path_position := Vector3.ZERO
var last_parkour_reason := ""
var _native_height_adapted:=false
var _step_up_count := 0
var _step_down_count := 0
var _step_recent := 0.0
var _step_hold_y := -INF
var _step_hold_inward := Vector3.ZERO
var _last_ground_step_delta := 0.0
var _terrain_step_near := false
var _terrain_slope_hold := 0.0
var _terrain_probe_delay := 0.0
var _terrain_visual_lead := 0.0
var _terrain_near_hold := 0.0
var _terrain_speed_mix := 0.0
var _terrain_grade := 0.0
var _sampled_terrain_grade := 0.0

var _probe_ray := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	_probe_ray.exclude = [get_rid()]
	collision_layer = 2
	collision_mask = BODY_BLOCKERS
	floor_snap_length = STEP_HEIGHT + 0.03
	floor_max_angle = deg_to_rad(46.0)
	floor_stop_on_slope = true
	safe_margin = 0.004
	body_shape = CapsuleShape3D.new()
	body_shape.radius = RADIUS
	body_shape.height = HEIGHT
	var collision := CollisionShape3D.new()
	collision.name = "BodyCapsule"
	collision.shape = body_shape
	collision.position = CENTER
	add_child(collision)
	_body_query = PhysicsShapeQueryParameters3D.new()
	_body_query.shape = body_shape
	_body_query.exclude = [get_rid()]
	_body_query.collision_mask = BODY_BLOCKERS
	_body_query.margin = 0.002
	camera_shape = SphereShape3D.new()
	camera_shape.radius = 0.18
	_camera_query = PhysicsShapeQueryParameters3D.new()
	_camera_query.shape = camera_shape
	_camera_query.collision_mask = BODY_BLOCKERS
	_camera_query.exclude = [get_rid()]
	_camera_query.margin = 0.015
	# World supplies its persistent gameplay camera. Keep the module standalone.
	if not camera:
		camera = Camera3D.new()
		camera.name = "ThirdPersonCamera"
		camera.fov = camera_base_fov
		camera.near = 0.06
		camera.far = 100.0
		add_child(camera)
		camera.top_level = true
		camera.current = true
	_update_camera(1.0 / 60.0, true)

func setup(rig_node: Node3D) -> void:
	rig = rig_node
	if not is_instance_valid(rig):
		return
	if rig.get_parent() == null:
		add_child(rig)
	elif rig.get_parent() != self:
		rig.reparent(self, false)
	rig.position = Vector3.ZERO
	rig.rotation = Vector3.ZERO
	# Render-rate skeletal animation remains immediate in local coordinates;
	# interpolation applies only to its physics-driven parent transforms.
	if "body" in rig and is_instance_valid(rig.body):rig.body.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	rig.reset_physics_interpolation()
	# Pure presentation consumer. Existing accepted action signal is the
	# sole event source; no new gameplay handling or target logic.
	if not is_instance_valid(_equipment_presentation):
		_equipment_presentation=EQUIPMENT_PRESENTATION.new()
		_equipment_presentation.name="EquipmentPresentation"
		add_child(_equipment_presentation)
	_equipment_presentation.call("bind",self,rig)

## Root sends these once each render frame. Pressed booleans are edge events;
## a render frame without a physics step cannot lose the pending jump/action.
func set_controls(move: Vector2, look_delta: Vector2, sprint: bool, jump_pressed: bool, parkour_pressed: bool, aim: bool, attack_pressed: bool, selected_weapon: int, jump_held: bool = false) -> void:
	_move = move.limit_length(1.0)
	_jump_held = jump_held
	_look_delta += look_delta
	_sprint = sprint
	_aim = aim
	_jump_pending = _jump_pending or jump_pressed
	_parkour_pending = _parkour_pending or parkour_pressed
	_attack_pending = _attack_pending or attack_pressed
	_wanted_weapon = clampi(selected_weapon, 0, 3)

## Useful on mobile pause/resume and respawn.
func clear_controls() -> void:
	if is_instance_valid(_equipment_presentation):_equipment_presentation.call("cancel")
	_view_action_time = 0.0
	_move = Vector2.ZERO
	_look_delta = Vector2.ZERO
	_sprint = false
	_aim = false
	_jump_pending = false
	_jump_held = false
	_hang_retry_queued = false
	_parkour_pending = false
	_attack_pending = false
	_jump_buffer = 0.0

func set_camera_angles(heading: float, elevation: float) -> void:
	yaw = heading
	pitch = clampf(elevation, -0.22, 1.03)
	_target_yaw = yaw
	_target_pitch = pitch
	if is_instance_valid(camera):
		_update_camera(1.0 / 60.0, true)

func get_camera() -> Camera3D:
	return camera

func _set_action(new_action: String) -> void:
	if action != new_action:
		action = new_action
		action_changed.emit(action)

# Transfer a modest amount of a moving pedestrian's real approach momentum
# to an explicitly light, movable prop at a genuine side collision.
func _foot_pushable(prop: RigidBody3D) -> bool:
	return is_instance_valid(prop) and prop.collision_layer == 8 and not prop.freeze and prop.mass <= 40.0 and prop.is_in_group("foot_pushable")

# Large compound objects (bicycles, bins and loaded pallets) retain
# the accepted physical interaction. Their long off-centre contact arms
# can generate solver recovery if approach timing is changed.
func _foot_smoothable(prop: RigidBody3D) -> bool:
	return _foot_pushable(prop) and prop.mass <= 10.0

# A pedestrian sees the prop during the last part of a run-up. Brake only
# the approach speed (never steer the player), on a real capsule sweep against a
# pushable prop, instead of an instantaneous full-speed kinematic stop.
func _foot_approach_velocity(target: Vector3) -> Vector3:
	const CONTACT_SPEED := 2.2
	const BRAKING := 14.0
	var speed := target.length()
	if speed <= CONTACT_SPEED:
		return target
	var direction := target / speed
	var distance := (speed * speed - CONTACT_SPEED * CONTACT_SPEED) / (2.0 * BRAKING) + .12
	var hit := _foot_approach_hit
	if not test_move(global_transform, direction * distance, hit, .003, false):
		return target
	var prop := hit.get_collider() as RigidBody3D
	if not _foot_smoothable(prop):
		return target
	var normal := hit.get_normal()
	if absf(normal.y) > .55 or hit.get_position().y - global_position.y > 1.0 or hit.get_position().y - global_position.y < -.15:
		return target
	var inward := -Vector3(normal.x, 0.0, normal.z).normalized()
	var contact_speed := lerpf(3.2, 2.2, clampf((prop.mass - 7.8) / 7.2, 0.0, 1.0))
	if speed <= contact_speed or direction.dot(inward) < .35:
		return target
	var gap := maxf(0.0, hit.get_travel().dot(direction) - .015)
	var closing_limit := sqrt(contact_speed * contact_speed + 2.0 * BRAKING * gap)
	var prop_speed := maxf(0.0, prop.linear_velocity.dot(direction))
	return target * minf(1.0, (closing_limit + prop_speed) / speed)

func _foot_push_light_props(incoming: Vector3, allowed: bool) -> void:
	var frame := Engine.get_physics_frames()
	if frame % 60 == 0 and not _foot_prop_contacts.is_empty():
		for id in _foot_prop_contacts.keys():
			var old: Vector3i = _foot_prop_contacts[id]
			if frame - old.x > 120:
				_foot_prop_contacts.erase(id)
	if not allowed or incoming.length_squared() < 0.09:
		return
	var budget := 30.0
	# Existing step sweep can witness a real collision that move_and_slide
	# classifies only as recovery. Use it only within this tick's actual
	# displacement and only when the capsule reached its swept stop.
	var count := get_slide_collision_count()
	var sweep := _foot_sweep_hit
	var has_sweep := false
	if sweep != null and _move.length() > WALK_BAND_END and not _aim:
		var separation := global_position - (_foot_sweep_at + sweep.get_travel())
		var sweep_normal := sweep.get_normal()
		var planar_normal := Vector3(sweep_normal.x, 0.0, sweep_normal.z).normalized()
		has_sweep = separation.length() <= .045 and absf(separation.dot(planar_normal)) <= .012
		# Jolt may stop short of the swept side by its recovery margin,
		# without reporting the prop in slide collisions. Until actual
		# contact, retain only the player's bounded normal move request;
		# no impulse yet, and no movement outside the collision solver.
		var ahead_gap := separation.dot(planar_normal)
		var inward := -planar_normal
		var incoming_normal := incoming.dot(inward)
		var current_normal := velocity.dot(inward)
		if not has_sweep and absf(sweep_normal.y) <= .55 and separation.length() <= .055 and ahead_gap > .012 and incoming_normal > .3 and incoming_normal - current_normal > .3:
			var reported := false
			for c in count:
				if get_slide_collision(c).get_collider() == sweep.get_collider():
					reported = true
					break
			if not reported:
				velocity += inward * maxf(0.0, minf(incoming_normal, 3.2) - current_normal)
	for i in range(count + int(has_sweep)):
		var hit := get_slide_collision(i) if i < count else sweep
		var prop := hit.get_collider() as RigidBody3D
		if not _foot_pushable(prop):
			continue
		if i >= count:
			var reported := false
			for c in count:
				if get_slide_collision(c).get_collider() == prop:
					reported = true
					break
			if reported:
				continue
		var point := hit.get_position()
		var normal := hit.get_normal()
		# Never kick a floor/landing contact or a high torso/head contact.
		if absf(normal.y) > 0.55 or point.y - global_position.y > 1.0 or point.y - global_position.y < -0.15:
			continue
		var id := prop.get_instance_id()
		# Record contact separately from actual momentum transfer: sliding
		# tangentially into a prop must not eat the later qualifying push.
		var old: Vector3i = _foot_prop_contacts.get(id, Vector3i(-1000000, -1000000, 0))
		var spent := 0 if frame - old.x > 1 else old.z
		_foot_prop_contacts[id] = Vector3i(frame, old.y, spent)
		# One pulse per distinct physical contact episode, with a cooldown
		# against contact chatter. Sustained contact does not pump momentum.
		if spent != 0 or frame - old.y < ceili(0.24 * Engine.physics_ticks_per_second) or budget <= 0.01:
			continue
		var push_dir := -Vector3(normal.x, 0.0, normal.z).normalized()
		var offset := point - prop.global_position
		var contact_velocity := prop.linear_velocity
		var prop_state := PhysicsServer3D.body_get_direct_state(prop.get_rid())
		if prop_state:
			contact_velocity += prop_state.angular_velocity.cross(offset - prop_state.center_of_mass)
		var closing := (incoming - contact_velocity).dot(push_dir)
		if closing <= 0.15:
			continue
		var effective_mass := prop.mass * 72.0 / (prop.mass + 72.0)
		var impulse := minf(budget, minf(prop.mass * 2.6, effective_mass * closing * 0.85))
		# The impulse is strictly horizontal, applied once at the real contact.
		prop.sleeping = false
		prop.apply_impulse(push_dir * impulse, offset)
		# Retain a modest part of the momentum available while following
		# the moving prop. Only the next requested velocity changes: the
		# capsule must still sweep/collide normally on its next move.
		if _move.length() > WALK_BAND_END and not _aim and _foot_smoothable(prop):
			var follow := clampf(.65 * maxf(0.0, contact_velocity.dot(push_dir)) + .35 * impulse / prop.mass, 0.0, maxf(0.0, incoming.dot(push_dir)))
			var current := velocity.dot(push_dir)
			if current < follow:
				velocity += push_dir * (follow - current)
		_foot_prop_contacts[id] = Vector3i(frame, frame, 1)
		budget -= impulse

# A moving door leaf remains a real collision blocker (including camera and
# hand-path sweeps), but is never a static parkour ledge or wall pose.
func _is_push_door_leaf(collider: Variant) -> bool:
	return collider is Node and is_instance_valid(collider) and collider.is_in_group("push_door_leaf")

# Static door frames/lintels are physical architecture, but not a contextual
# jump target in the doorway. Adjacent walls retain their normal ledges.
func _is_door_parkour_surface(collider: Variant) -> bool:
	return _is_push_door_leaf(collider) or (collider is Node and is_instance_valid(collider) and collider.is_in_group("door_parkour_excluded"))

# Receive only an actual, side-facing slide contact from the normal walking/
# running/jumping move. A door moves about its own hinge, not the player.
# Floor/roof/tangent contacts and zero incoming momentum cannot generate a
# push. Enumerate actual sub-contacts: a floor and a leaf can share a motion
# record. The leaf retains the strongest genuine contact once per tick.
# No additional physics casts or accumulated impulses.
func _push_doors(incoming: Vector3, intent_velocity: Vector3, delta: float) -> void:
	if incoming.length_squared() < .0001:
		return
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		for j in hit.get_collision_count():
			var leaf: Variant = hit.get_collider(j)
			if not _is_push_door_leaf(leaf) or not leaf.has_method("receive_player_push"):
				continue
			var normal := hit.get_normal(j)
			if absf(normal.y) > .55:
				continue
			var inward := -Vector3(normal.x, 0.0, normal.z).normalized()
			var closing := incoming.dot(inward)
			if closing <= .015:
				continue
			# A held locomotion command is pressure at contact, not a series
			# of artificial impacts. Preserve the actual incoming movement;
			# add only its normal intentional component into the same leaf.
			# Releasing/steering away cannot create extra force. Airborne
			# motion remains limited by its genuine carried momentary velocity.
			var request := incoming
			if grounded:
				request += inward * maxf(0.0, intent_velocity.dot(inward) - closing)
			if bool(leaf.call("receive_player_push", self, hit.get_position(j), request, normal, delta)):
				var door_root: Node3D = leaf.get_parent_node_3d()
				if is_instance_valid(door_root) and door_root.has_meta("opening_width"):
					_door_camera_root = door_root
					_door_camera_leaf = leaf
					_door_camera_left = 1.10

func _physics_process(delta: float) -> void:
	_door_camera_left=maxf(0.0,_door_camera_left-delta)
	_visual_wall_ttl=maxf(0.0,_visual_wall_ttl-delta)
	_target_yaw = wrapf(_target_yaw - _look_delta.x * 0.0045, -PI, PI)
	_target_pitch = clampf(_target_pitch + _look_delta.y * 0.0038, -0.22, 1.03)
	_look_delta = Vector2.ZERO
	var smoothing := 1.0 - exp(-18.0 * delta)
	yaw = lerp_angle(yaw, _target_yaw, smoothing)
	pitch = lerpf(pitch, _target_pitch, smoothing)
	_view_action_time = maxf(0.0, _view_action_time - delta)
	if _wanted_weapon != weapon_mode:
		_view_action_time = 0.0
		weapon_mode = _wanted_weapon
		_attack_remaining = 0.0
		attack_phase = 0.0
		weapon_changed.emit(weapon_mode)
	if _attack_remaining > 0.0:
		_attack_remaining = maxf(0.0, _attack_remaining - delta)
		attack_phase = clampf(1.0 - _attack_remaining / _attack_duration, 0.01, 1.0) if _attack_remaining > 0.0 else 0.0
	if _jump_pending:
		_jump_buffer = 0.16
	else:
		_jump_buffer = maxf(0.0, _jump_buffer - delta)
	_jump_pending = false
	if _parkour_pending:
		_jump_buffer = 0.16  # legacy parkour button, now same contextual input
	_parkour_pending = false
	var try_attack := _attack_pending
	_attack_pending = false
	if not _parkour_points.is_empty():
		_jump_context = "JUMP"
		_jump_buffer = 0.0
		_advance_parkour(delta)
		_update_camera(delta)
		return

	var was_grounded := is_on_floor() or (grounded and _step_recent > 0.0)
	_step_recent = maxf(0.0,_step_recent-delta)
	_post_parkour_grace = maxf(0.0, _post_parkour_grace - delta)
	grounded = was_grounded
	if _impact_elapsed >= 0.0:
		if not was_grounded:
			_finish_impact(true)
		else:
			_impact_elapsed += delta
			if _impact_elapsed >= _impact_duration:
				_finish_impact(false)
			elif _landing_variant == "roll":
				_roll_elapsed = _impact_elapsed
	if _impact_elapsed >= 0.0 and _jump_buffer > 0.0:
		var release := .88 if _landing_variant == "roll" else .76
		if _impact_elapsed < _impact_duration * release:
			_jump_buffer = 0.0
		else:
			_finish_impact(true)
	if was_grounded:
		_coyote = 0.11
	else:
		_coyote = maxf(0.0, _coyote - delta)
	var move_world: Vector3 = Basis(Vector3.UP, yaw) * Vector3(_move.x, 0.0, _move.y)
	var input_strength := clampf(move_world.length(), 0.0, 1.0)
	var direction := move_world.normalized() if input_strength > 0.01 else Vector3.ZERO
	# Body orientation follows intended movement (or camera when aiming). A bounded,
	# speed-dependent angular velocity eliminates instant flips while remaining responsive.
	if grounded and try_attack and _attack_remaining<=0.0 and weapon_mode in [1,2]:
		_view_action_time = 0.80
	var face_view := _aim or (_view_action_time>0.0 and weapon_mode in [1,2])
	var face_dir := -Basis(Vector3.UP, yaw).z if face_view else direction
	if _impact_elapsed >= 0.0:
		var p := _impact_elapsed / maxf(_impact_duration, .001)
		if _landing_variant in ["brace", "settle"] and p < .74:
			# The actual body must not yaw beneath a planted hand or feet.
			face_dir = _impact_heading
		elif _landing_variant == "roll" and p < .88:
			face_dir = _impact_heading
		elif _landing_variant == "moving" and p < .58:
			face_dir = _impact_heading
	if face_dir.length_squared() > 0.001:
		var turn_rate := deg_to_rad(900.0 if face_view else lerpf(700.0, 480.0, clampf(Vector2(velocity.x,velocity.z).length() / RUN_SPEED, 0.0, 1.0)))
		rotation.y = rotate_toward(rotation.y, atan2(-face_dir.x, -face_dir.z), turn_rate * delta)
	# Context jump: prefer a safely reachable obstacle, otherwise the normal jump.
	# Ray/shape checks run on the buffered press only, not every rendered frame.
	var parkour_dir := direction if input_strength > 0.12 else -Basis(Vector3.UP,yaw).z
	_grip_retry_delay=maxf(0.,_grip_retry_delay-delta)
	if _air_hanging:
		_tick_air_hang(delta,direction)
		_update_camera(delta)
		return
	if was_grounded and not _air_grip.is_empty():_air_grip.clear()
	# Airborne detection is not armed by the jump button. It also works
	# while dropping from an unrelated platform, during descent or after
	# steering toward a new wall after takeoff.
	if not was_grounded and _grip_retry_delay<=0.:
		var air_dir:=parkour_dir if input_strength>.12 else Vector3(velocity.x,0,velocity.z)
		if air_dir.length_squared()<.04:air_dir=-global_basis.z
		if _begin_air_catch(air_dir):
			_jump_buffer=0.
			if not _air_hanging:_advance_parkour(delta)
			_update_camera(delta)
			return
	if _jump_buffer > 0.0 and was_grounded:
		_air_wall_pose=_ground_wall_reach(parkour_dir)
		# Close to a tall wall, start a normal jump and raise the arms;
		# this never picks an animation that will climb the wall later.
		# Low rails and distant authored standing mantles stay contextual.
		# A nearby shoulder-height face need not force a jump at an actually
		# reachable standing ledge. Tall/unreachable faces keep the real jump.
		if _begin_parkour(parkour_dir,not _air_wall_pose.is_empty()):
			_jump_buffer = 0.0
			_advance_parkour(delta)
			_update_camera(delta)
			return
	if input_strength >= .035: _walking_latched=true
	elif input_strength < .012: _walking_latched=false
	var desired_speed := _analog_speed(input_strength) if _walking_latched else 0.0
	if _sprint and input_strength > 0.60 and not _aim:
		desired_speed = maxf(desired_speed, RUN_SPEED * input_strength)
	if _aim:
		# Slower and physically directional locomotion while facing the camera aim.
		desired_speed = 3.0 * input_strength
		var forward := -Basis(Vector3.UP, yaw).z
		var forward_alignment := direction.dot(forward)
		desired_speed *= lerpf(0.70, 1.0, clampf((forward_alignment+1.0)*0.5, 0.0, 1.0))
	# Retain the joystick's continuous walk/run/sprint range on real
	# treads and sloping terrain. Only longitudinal grade moderates speed:
	# uphill costs momentum, downhill remains relatively fast. A low-pass
	# grade prevents oscillation on adjacent step edges.
	var wanted_grade:=_sampled_terrain_grade if (_terrain_step_near or _step_recent>0.0) else 0.0
	if was_grounded and is_on_floor():
		var normal:=get_floor_normal()
		if normal.y>.60 and normal.y<.995 and direction.length_squared()>.01:
			wanted_grade=clampf(-normal.dot(direction)/normal.y,-.85,.85)
	_terrain_grade=lerpf(_terrain_grade,wanted_grade if was_grounded else 0.0,1.0-exp(-8.0*delta))
	if was_grounded:
		var grade_multiplier:=1.0-clampf(_terrain_grade*.38,0.,.26)-clampf(-_terrain_grade*.075,0.,.065)
		desired_speed*=grade_multiplier
	var target_vel := direction * desired_speed
	var horiz := Vector3(velocity.x, 0, velocity.z)
	var response := 17.0 if was_grounded else 3.6
	# A jump carries launch momentum; air steering is a light correction,
	# not a second ground joystick. Releasing input no longer brakes
	# a running character to a near stop while still airborne.
	if not was_grounded and input_strength<.02:
		target_vel=horiz*maxf(0.0,1.0-.17*delta)
		response=1.0
	if was_grounded:
		if input_strength < 0.02:
			response = 23.0
		elif horiz.length_squared() > 0.05 and direction.dot(horiz.normalized()) < 0.15:
			response = 25.0
	if _impact_elapsed >= 0.0:
		var p := clampf(_impact_elapsed / maxf(_impact_duration, .001), 0.0, 1.0)
		match _landing_variant:
			"brace", "settle":
				# Keep the collision body planted until the palm/soles unload.
				# Normal solver floor contact remains authoritative (no teleport).
				target_vel *= smoothstep(.74, 1.0, p)
				if p < .74:
					horiz = Vector3.ZERO
			"moving":
				# Retain a measured fraction of approach momentum over the
				# crouched recovery steps; never generate motion from rest.
				var carry := _moving_entry_speed(_impact_entry_speed) * lerpf(1.0, .42, smoothstep(0.0, .68, p))
				target_vel = (_impact_heading * carry).lerp(target_vel, smoothstep(.55, 1.0, p))
			"roll":
				# Stay on the actual impact trajectory until the body untucks.
				var carry := _rolling_entry_speed(_impact_entry_speed) * lerpf(1.0, .22, smoothstep(.15, .80, p))
				target_vel = (_impact_heading * carry).lerp(target_vel, smoothstep(.88, 1.0, p))
	var launching:=_jump_buffer>0.0 and _coyote>0.0
	if was_grounded and input_strength > WALK_BAND_END and not _aim and not launching and not _jump_active and _land_remaining <= 0.0 and _impact_elapsed < 0.0 and _roll_elapsed < 0.0 and _post_parkour_grace <= 0.0:
		target_vel = _foot_approach_velocity(target_vel)
	var actual_planar:=Vector3(_visual_velocity.x,0,_visual_velocity.z)
	if launching and was_grounded and actual_planar.length_squared()>.05:
		horiz=actual_planar
	elif not (launching and horiz.length_squared()>.05 and input_strength<.02):
		horiz = horiz.move_toward(target_vel, response * delta)
	velocity.x = horiz.x
	velocity.z = horiz.z
	if _jump_buffer > 0.0 and _coyote > 0.0:
		# Preserve actual takeoff momentum. Select a slightly higher and
		# longer running jump only for a real moving/intended approach.
		_jump_kind = "run" if horiz.length()>1.25 else "stand"
		_jump_takeoff_speed=horiz.length()
		var launch_speed:=RUN_JUMP_SPEED if _jump_kind=="run" else JUMP_SPEED
		velocity.y = launch_speed
		_jump_flight=2.0*launch_speed/GRAVITY
		_jump_elapsed=0.0
		_jump_impact=0.0
		_jump_active=true
		_coyote = 0.0
		_jump_buffer = 0.0
		_land_remaining = 0.0
	elif not was_grounded:
		velocity.y = maxf(-20.0, velocity.y - GRAVITY * delta)
	else:
		velocity.y = -0.5
	# A normal jump's authored hand/foot reach is wider than the
	# walking capsule. Stop the actual horizontal advance at a taller
	# vertical face before the skin enters it; do not brake vertical
	# jump momentum or clip over low obstacles.
	if not _release_face.is_empty():
		# Grip retry ends before a normal-height drop finishes. Visual wall
		# support is independent, and only lives while its real owner is
		# still at the character; a thin unsupported shelf is not a wall.
		var e:Vector3=_release_face.point
		var forward:Vector3=_release_face.into
		_release_face.ttl=float(_release_face.get("ttl",.9))-delta
		var horizontal:=Vector3(e.x,global_position.y,e.z)-global_position
		var q:=e-Vector3.UP*.045
		if _grip_retry_delay<=0.:
			q=global_position+forward*horizontal.dot(forward)
			q.y=minf(e.y-.045,global_position.y+1.05)
		var hit:=_ray(q-forward*.065,q+forward*.07) if _release_face.ttl>0. and horizontal.length_squared()<1.21 else {}
		if hit.is_empty() or hit.collider!=_release_face.owner or hit.normal.dot(forward)>-.7 or absf((hit.position-q).dot(forward))>.035:
			_release_face={};_visual_wall_ttl=0.
		else:
			_remember_visual_wall(hit,e.y,true)
	if _native_ready() and (_jump_active or _land_remaining>0.0):_limit_native_air_wall_motion(delta)
	if not _air_wall_pose.is_empty() and _jump_active:
		var n:Vector3=_air_wall_pose.out
		var rel:=global_position-Vector3(_air_wall_pose.point)
		var dist:=rel.dot(n)
		var side:=Vector3(-n.z,0,n.x)
		if dist>1.10 or dist<-.08 or absf(rel.dot(side))>.85 or not is_instance_valid(_air_wall_pose.owner):
			_air_wall_pose.clear()
	var before_y := velocity.y
	var before_pos := global_position
	_last_ground_step_delta=0.0
	var did_step := false
	_foot_sweep_hit = null
	if was_grounded and before_y <= 0.0 and horiz.length_squared() > 0.01:
		did_step = _try_step_up(horiz * delta)
	if did_step or global_position.distance_to(before_pos) > .005:
		_foot_sweep_hit = null
	var holding_step:=before_y<=0.0 and _step_hold_valid(horiz)
	if holding_step:
		# During a swept step-up the capsule's rounded sole can momentarily
		# be above the old lower tread while its leading edge is over the
		# new one. Do not snap backwards to the lower tread.
		floor_snap_length=0.0
		velocity.y=0.0
	else:
		_step_hold_y=-INF
		floor_snap_length=STEP_HEIGHT+.03
	move_and_slide()
	# Only the normal locomotion path reaches this call. During an ordinary
	# jump the pre-slide horizontal momentum is used without changing its
	# ballistic vertical velocity. Existing prop, landing and seat paths
	# keep their original commands and state.
	if _impact_elapsed < 0.0 and _land_remaining <= 0.0 and _roll_elapsed < 0.0 and _post_parkour_grace <= 0.0:
		_push_doors(horiz, target_vel if was_grounded and before_y <= 0.0 else horiz, delta)
	# A real validated walking tread also supports the feet while the
	# rounded capsule briefly loses is_on_floor during a curb transition.
	_foot_push_light_props(horiz, was_grounded and (is_on_floor() or holding_step) and before_y <= 0.0 and input_strength > 0.05 and not _jump_active and _land_remaining <= 0.0 and _roll_elapsed < 0.0 and _post_parkour_grace <= 0.0)
	# On narrow real treads a capsule may lose its horizontal velocity
	# to numerical floor/edge recovery on the same tick as a validated
	# step. Complete only the unspent, independently swept motion.
	if did_step or holding_step:
		var actual:=global_position-before_pos
		actual.y=0.0
		var requested:=horiz*delta
		var remaining:=requested-actual
		if remaining.dot(requested)>.00001 and actual.dot(requested)<requested.length_squared()*.65:
			remaining=remaining.limit_length(requested.length())
			if not test_move(global_transform,remaining,null,.002,false):
				move_and_collide(remaining,false,.002,false)
				velocity.x=horiz.x
				velocity.z=horiz.z
	grounded = is_on_floor()
	if holding_step and not grounded:
		grounded=true
		_step_recent=.10
	# Follow downward treads immediately, not a ballistic fall between each
	# riser. Do not apply to a jump or a ledge/drop beyond the step budget.
	if was_grounded and before_y <= 0.0 and not grounded:
		apply_floor_snap()
		grounded = is_on_floor()
	if not grounded and was_grounded and before_y <= 0.0:
		# Rounded capsule contacts along a convex tread edge may not be
		# classified as a floor by CharacterBody, although a flat tread is
		# physically within one step below the feet. Follow that tread
		# with a downward sweep rather than entering the airborne state.
		if _follow_step_support(horiz):
			grounded=true
			_step_recent=.10
	if did_step and not grounded:
		grounded=true
		_step_recent=.10
	if grounded:
		_air_wall_pose.clear()
		if before_pos.y-global_position.y>.10:
			_step_down_count+=1
			_step_recent=.10
	_visual_velocity = (global_position - before_pos) / maxf(delta, 0.0001)
	if grounded:
		# A single geometric stair rise isn't a jump animation.
		_visual_velocity.y = 0.0
		if was_grounded and absf(global_position.y-before_pos.y)>.025:
			_last_ground_step_delta=global_position.y-before_pos.y
	if not grounded and was_grounded and not _jump_active and _post_parkour_grace<=0.0:
		_jump_kind="stand"
		_jump_takeoff_speed=Vector2(velocity.x,velocity.z).length()
		_jump_impact=0.0
	if not grounded:
		if was_grounded or _fall_apex == -INF: _fall_apex=maxf(before_pos.y,global_position.y)
		else: _fall_apex=maxf(_fall_apex,global_position.y)
	if _jump_active and not grounded:
		_jump_elapsed+=delta
	if grounded and not was_grounded and before_y < -1.5:
		_jump_impact=before_y
		_last_drop=maxf(0.0,_fall_apex-global_position.y)
		_finish_impact(true)
		# Keep ordinary same-level jump and small-drop contact exactly as before.
		_land_remaining=clampf(.17+maxf(0.0,absf(before_y)-4.5)*.045+(.035 if _jump_kind=="run" else 0.0),.18,.28)
		if _last_drop >= 1.55 and before_y <= -6.25:
			_begin_heavy_impact(before_y)
		_jump_active=false
	elif grounded:
		_jump_active=false
	if grounded: _fall_apex=-INF
	if grounded and _impact_elapsed >= 0.0 and _landing_variant in ["moving", "roll"] and _impact_elapsed < _impact_duration * .78:
		# A dynamic obstacle may enter the previously checked corridor.
		# Never force a roll/step through it. Recover on two feet instead.
		for i in get_slide_collision_count():
			var n := get_slide_collision(i).get_normal()
			if absf(n.y) < .55 and n.dot(_impact_heading) < -.62 and Vector3(velocity.x, 0.0, velocity.z).dot(_impact_heading) < .5:
				_start_impact("settle", .65, -global_basis.z, 0.0)
				velocity.x = 0.0
				velocity.z = 0.0
				break
	_land_remaining = maxf(0.0, _land_remaining - delta)
	if not grounded:
		if _post_parkour_grace > 0.0 and velocity.y > -1.5:
			_set_action("land")
		else:
			_set_action("jump" if velocity.y > 0.12 else "fall")
	elif _land_remaining > 0.0:
		_set_action("land")
	else:
		_set_action("free" if Vector2(velocity.x, velocity.z).length() > 0.12 else "idle")
	# Gate optional shoe support probes near actual tiered surfaces only.
	# This runs in physics, at most 10Hz, and never during parkour.
	_terrain_probe_delay-=delta
	_terrain_near_hold=maxf(0.0,_terrain_near_hold-delta)
	_terrain_visual_lead=maxf(0.0,_terrain_visual_lead-delta)
	_terrain_slope_hold=maxf(0.0,_terrain_slope_hold-delta)
	if not grounded:
		_terrain_step_near=false
		_terrain_near_hold=0.0
		_terrain_visual_lead=0.0
		_terrain_slope_hold=0.0
	else:
		if _terrain_probe_delay<=0.0:
			_terrain_probe_delay=.10
			if _near_tread_change():_terrain_near_hold=.23
			elif _terrain_near_hold<=0.0:
				# At sprint pace the toes can advance beyond the ordinary
				# grade probe during the next 100ms sample interval. Anticipate
				# the actual raised tread only for visual foot placement; do
				# not alter physics, cadence grade or camera presentation.
				var stride_velocity:=Vector3(velocity.x,0.,velocity.z)
				if stride_velocity.length_squared()>16.0:
					var visual_ahead:=global_position+stride_velocity.normalized()*(.80+.10*stride_velocity.length())
					var support:=_ray(visual_ahead+Vector3.UP*.38,visual_ahead-Vector3.UP*.07)
					if not support.is_empty() and support.normal.y>.94 and support.position.y-global_position.y>.065 and support.position.y-global_position.y<=STEP_HEIGHT+.015:
						_terrain_visual_lead=.20
		# Hysteresis preserves cadence and shoe clearance across a missed
		# probe at a convex edge or a two-tread height transition.
		_terrain_step_near=_terrain_near_hold>0.0
	_context_delay -= delta
	if grounded and _context_delay <= 0.0:
		# The cheap hint must not be stale for over a metre at sprint
		# speed; still no expensive swept planning until button press.
		var planar_speed:=Vector2(velocity.x,velocity.z).length()
		_context_delay = .065 if planar_speed>4.0 else (.10 if planar_speed>2.5 else .17)
		_jump_context = _peek_jump_context(parkour_dir)
	elif not grounded and _context_delay <= 0.0:
		_context_delay=.17
		_jump_context="GRAB" if not _air_grip.is_empty() else "JUMP"
	_update_camera(delta)
	if try_attack and _attack_remaining <= 0.0:
		_start_mock_action()

func _process(delta: float) -> void:
	if is_instance_valid(rig) and rig.has_method("update_pose"):
		var local_velocity := global_basis.inverse() * _visual_velocity
		if rig.has_method("set_air_wall_reach"):
			if not _air_wall_pose.is_empty() and _jump_active:
				rig.call("set_air_wall_reach",_air_wall_pose.out,1.,_air_wall_pose.point)
			else:rig.call("set_air_wall_reach",Vector3.ZERO,0.,Vector3.INF)
		if rig.has_method("set_ledge_contact_world"):
			if not _air_grip.is_empty():
				rig.call("set_ledge_contact_world",_air_grip.left,_air_grip.right,-Vector3(_air_grip.into),_air_grip.weight,_air_grip.caught,_air_grip.point)
			else:
				var plant_weight:=_ground_plant_weight()
				if plant_weight>.0001:
					# Visual planned fingers only. Never set caught or publish an air grip.
					rig.call("set_ledge_contact_world",_ground_plant.left,_ground_plant.right,-Vector3(_ground_plant.into),plant_weight,false,_ground_plant.point)
				else:rig.call("set_ledge_contact_world",Vector3.ZERO,Vector3.ZERO,Vector3.UP,0.,false)
		if rig.has_method("set_action_context"):
			var active := _air_hanging or not _parkour_points.is_empty()
			var contact_local := rig.to_local(_parkour_contact_world) if active else Vector3.ZERO
			rig.call("set_action_context", parkour_progress if active else 0.0, contact_local, _parkour_height if active else 0.0, active)
			if active and not _native_anchor_kind.is_empty() and rig.has_method("set_native_parkour_anchor"):
				rig.call("set_native_parkour_anchor",rig.to_local(_native_anchor_world(parkour_progress)),1.0)
		if rig.has_method("set_ground_context"):
			rig.call("set_ground_context",_last_ground_step_delta if grounded else 0.0,get_terrain_foot_support())
		if rig.has_method("set_jump_context"):
			var jump_phase:=clampf(_jump_elapsed/maxf(_jump_flight,.001),0.0,1.0) if _jump_active else (1.0 if action=="land" else 0.0)
			rig.call("set_jump_context",_jump_kind,jump_phase,_jump_impact if action=="land" and grounded else velocity.y,_jump_takeoff_speed,grounded)
		if rig.has_method("set_parkour_geometry"):
			var traversing:=_air_hanging or not _parkour_points.is_empty()
			rig.call("set_parkour_geometry",_parkour_depth if traversing else 0.,_parkour_entry_speed if traversing else 0.,_parkour_airborne and traversing)
		rig.call("update_pose", delta, local_velocity, grounded, action, weapon_mode, attack_phase)
		if is_instance_valid(_equipment_presentation):
			_equipment_presentation.call("after_pose",delta,weapon_mode,attack_phase,action)

func _ray(a: Vector3, b: Vector3, mask: int = WORLD_MASK) -> Dictionary:
	_probe_ray.from = a
	_probe_ray.to = b
	_probe_ray.collision_mask = mask
	_probe_ray.collide_with_areas = (mask & TARGET_MASK) != 0
	return get_world_3d().direct_space_state.intersect_ray(_probe_ray)

## Monotonic stair geometry: a blocked horizontal sweep, actual raised
## clearance, and real flat tread contact are all required. The capsule
## moves using the same collision engine as ordinary locomotion.
func _try_step_up(horizontal:Vector3)->bool:
	var start := global_position
	var hit := KinematicCollision3D.new()
	var dir := horizontal.normalized()
	# The leading point of a round sole is not in the movement direction
	# on an oblique approach: it is on the contacted riser's normal. At
	# 45° a centre-line ray misses the tread even while the capsule hits it.
	# Use the actual swept contact; the small skin bridges Jolt's margin.
	var inside:=Vector3.ZERO
	var support_xz:=Vector3.ZERO
	var blocked:=test_move(global_transform,horizontal+dir*.018,hit,.003,false)
	if blocked:
		if _is_door_parkour_surface(hit.get_collider()):
			return false # leaf is a hinge obstacle, not a stair riser
		var pushed_prop := hit.get_collider() as RigidBody3D
		if _move.length() > WALK_BAND_END and not _aim and _foot_smoothable(pushed_prop) and hit.get_travel().dot(dir) <= horizontal.length() + .001:
			_foot_sweep_hit = hit
			_foot_sweep_at = start
		var n:=hit.get_normal()
		inside=Vector3(-n.x,0.,-n.z).normalized()
		if n.y>-.20 and n.y<.85 and inside.dot(dir)>.035:
			var contact:=hit.get_position()
			support_xz=Vector3(contact.x,start.y,contact.z)+inside*.025
		else:
			blocked=false
	if not blocked:
		var face_from:=start+Vector3.UP*.11
		var face:=_ray(face_from,face_from+dir*(RADIUS+horizontal.length()+.018))
		if face.is_empty() or _is_door_parkour_surface(face.get("collider")) or absf(face.normal.y)>.42 or face.normal.dot(dir)>-.08:
			return false
		inside=Vector3(-face.normal.x,0.,-face.normal.z).normalized()
		support_xz=Vector3(face.position.x,start.y,face.position.z)+inside*.025
	# A square approach already works in the control build. Retain its
	# contact timing and support location so the accepted stair clips,
	# floor easing and running takeoff have the same phase.
	if inside.dot(dir)>.985:
		var old_hit:=KinematicCollision3D.new()
		if not test_move(global_transform,horizontal,old_hit,.002,false) or old_hit.get_normal().y>.65:
			var face_origin:=start+Vector3.UP*.11
			var square_face:=_ray(face_origin,face_origin+dir*(RADIUS+horizontal.length()+.018))
			if square_face.is_empty() or absf(square_face.normal.y)>.42 or square_face.normal.dot(dir)>-.42:
				return false
		support_xz=start+dir*(RADIUS+horizontal.length()+.055)
		inside=dir
	var tread:=_ray(support_xz+Vector3.UP*(STEP_HEIGHT+.07),support_xz+Vector3.DOWN*.06)
	if tread.is_empty() or _is_door_parkour_surface(tread.get("collider")) or tread.normal.y<.94:
		return false
	var rise:float=tread.position.y-start.y
	if rise < 0.035 or rise > STEP_HEIGHT:
		return false
	var up := Vector3.UP*(rise+0.016)
	if test_move(global_transform,up,null,0.002,false):
		return false
	var raised := Transform3D(global_basis,start+up)
	if test_move(raised,horizontal,null,0.002,false):
		return false
	# Check the actual upward collision-aware movement before proceeding.
	if move_and_collide(up,false,0.002,false) != null:
		return false
	_step_up_count+=1
	_step_recent=.10
	_step_hold_y=tread.position.y
	_step_hold_inward=inside
	return true

## Real flat tread changes within shoe reach. A smooth slope won't
## qualify; regular flat-ground animation therefore adds no per-foot rays.
func _near_tread_change()->bool:
	var d := Vector3(velocity.x,0,velocity.z).normalized()
	if d.length_squared()<.1:d=-global_basis.z
	var side:=Vector3(-d.z,0,d.x)
	var highest:=-INF
	var lowest:=INF
	var front_pos:=0.0
	var back_pos:=0.0
	var front_y:=global_position.y
	var back_y:=global_position.y
	# Longitudinal look-ahead lets a sprint slow before the first
	# riser; shorter rear sample preserves cadence until both feet have
	# cleared the last tread. Side samples cover diagonal routes.
	for offset in [Vector3.ZERO,d*.95,d*.44,-d*.65,-d*.42,side*.30,-side*.30]:
		var probe:Vector3=global_position+offset
		var hit:=_ray(probe+Vector3.UP*.46,probe+Vector3.DOWN*.46)
		if hit.is_empty():
			continue
		if hit.normal.y<.985:
			# Same seven rays detect ramps in shoe reach, independent of tier speed.
			if hit.normal.y>.65:_terrain_slope_hold=.23
			continue
		highest=maxf(highest,hit.position.y)
		lowest=minf(lowest,hit.position.y)
		var along:float=offset.dot(d)
		if along>front_pos:front_pos=along;front_y=hit.position.y
		if along<back_pos:back_pos=along;back_y=hit.position.y
	var tiered:=is_finite(highest) and is_finite(lowest) and highest-lowest>.065
	_sampled_terrain_grade=clampf((front_y-back_y)/maxf(front_pos-back_pos,.30),-.85,.85) if tiered else 0.0
	return tiered

func _step_hold_valid(horizontal:Vector3)->bool:
	# A left-right steering change on the same uphill tread should not snap
	# us back down the riser. Release only if no longer entering its face.
	if not is_finite(_step_hold_y) or horizontal.length_squared()<.005 or horizontal.normalized().dot(_step_hold_inward)<.025:
		return false
	var current:=global_position
	if absf(current.y-_step_hold_y)>.045:
		return false
	var central:=_ray(current+Vector3.UP*.04,current+Vector3.DOWN*.06)
	if not central.is_empty() and central.normal.y>.72 and absf(central.position.y-_step_hold_y)<.035:
		return false
	var lead:=current+_step_hold_inward*(RADIUS+.075)
	var tread:=_ray(lead+Vector3.UP*.055,lead+Vector3.DOWN*.065)
	return not tread.is_empty() and tread.normal.y>.72 and absf(tread.position.y-_step_hold_y)<.035

func _follow_step_support(horizontal:Vector3)->bool:
	var start:=global_position
	var d:=horizontal.normalized() if horizontal.length_squared()>.001 else -global_basis.z
	var side:=Vector3(-d.z,0,d.x)
	# A central/ahead tread is preferred. Side samples allow diagonal
	# travel but never keep a body hovering after leaving a tall ledge.
	for offset in [Vector3.ZERO,d*.17,side*.14,-side*.14]:
		var probe:Vector3=start+offset
		var floor_hit:=_ray(probe+Vector3.UP*.045,probe+Vector3.DOWN*(STEP_HEIGHT+.035))
		if floor_hit.is_empty() or floor_hit.normal.y<.72:
			continue
		var drop:float=start.y-floor_hit.position.y
		if drop < -.035 or drop>STEP_HEIGHT+.02:
			continue
		var collision:=KinematicCollision3D.new()
		var motion:=Vector3.DOWN*(maxf(drop,0.0)+.025)
		# Never snap into thin air: the same capsule must actually encounter
		# geometry in the short downward sweep.
		if not test_move(global_transform,motion,collision,.002,false):
			continue
		if collision.get_normal().y<.05:
			continue
		move_and_collide(motion,false,.002,false)
		velocity.y=0.0
		return true
	return false

static func is_analog_sprint(magnitude:float)->bool:
	var m:=clampf(magnitude,0.0,1.0)
	return _free_gait_speed(m)>4.25

## Optional gait blending input: unclamped analog intent, while cycle
## rate must still use actual measured displacement.
func get_terrain_foot_support()->bool:
	return grounded and (_terrain_visual_lead>0.0 or _terrain_step_near or _step_recent>0.0 or _terrain_slope_hold>0.0 or (is_on_floor() and get_floor_normal().y<.985))

func get_locomotion_intent_speed()->float:
	var m:=_move.length()
	if _aim:return 3.0*m
	return maxf(_analog_speed(m),RUN_SPEED*m) if _sprint and m>.60 else _analog_speed(m)

func get_terrain_grade()->float:
	return _terrain_grade

func _analog_speed(magnitude: float) -> float:
	var m := clampf(magnitude, 0.0, 1.0)
	return _free_gait_speed(m)

static func _free_gait_speed(m:float)->float:
	if m<.012:return 0.0
	if m<=WALK_BAND_END:return WALK_PACE
	return lerpf(WALK_PACE,RUN_SPEED,smoothstep(WALK_BAND_END,1.0,m))

# Predict clearance once at actual ground contact. Actual movement still
# goes through move_and_slide, including all dynamic and static blockers.
func _landing_corridor_clear(axis:Vector3, distance:float, min_floor:float, tolerance:float)->bool:
	if not is_on_floor() or get_floor_normal().y < min_floor: return false
	var origin := global_position
	var floor := get_floor_normal()
	var test := global_transform
	test.origin += Vector3.UP * .04
	# Sweep along the measured support plane, not horizontally into an
	# uphill ramp. The sampled floor below validates the same path.
	var travel := axis * distance
	travel.y -= floor.dot(travel) / maxf(floor.y, .001)
	if test_move(test, travel, null, .003): return false
	for fraction in [.18, .38, .60, .82, 1.0]:
		var place := origin + axis * (distance * float(fraction))
		# A real continuous gentle slope is not a step or unsupported drop.
		place.y -= floor.dot(place-origin) / maxf(floor.y,.001)
		var floor_hit := _ray(place + Vector3.UP * .25, place - Vector3.UP * .25)
		if floor_hit.is_empty() or Vector3(floor_hit.normal).y < min_floor or absf(Vector3(floor_hit.position).y - place.y) > tolerance:
			return false
	return true

func _roll_corridor_clear(axis:Vector3, distance:float=2.35)->bool:
	if not _landing_corridor_clear(axis, distance, .93, .13):return false
	# The actual Denim tucked shoulder/leg envelope is wider than the
	# .32m upright capsule (measured lateral extrema ~.55m in the tuck).
	# Reject a narrow side-wall corridor and unsupported shoulder path
	# before selecting a roll. The player still uses its original capsule.
	var n := get_floor_normal()
	var tangent := axis.slide(n).normalized()
	var right := tangent.cross(n).normalized()
	_roll_room_shape.size = Vector3(1.30, 1.35, 1.0)
	_roll_room_query.shape = _roll_room_shape
	_roll_room_query.collision_mask = BODY_BLOCKERS
	_roll_room_query.exclude = [get_rid()]
	_roll_room_query.margin = .001
	_roll_room_query.transform = Transform3D(Basis(right, n, -tangent), global_position + n * .695)
	var space := get_world_3d().direct_space_state
	_roll_room_query.motion = Vector3.ZERO
	if not space.intersect_shape(_roll_room_query, 1).is_empty():return false
	_roll_room_query.motion = tangent * (distance / maxf(.001, Vector2(tangent.x,tangent.z).length()))
	var fractions := space.cast_motion(_roll_room_query)
	if fractions.size() == 2 and fractions[0] < .999:return false
	# Both sides of the actual shoulder track need floor, not merely a
	# centre-line ray on a narrow lip.
	for fraction in [.20, .50, .80]:
		for side in [-.48, .48]:
			var p := global_position + tangent * (distance * float(fraction)) + right * float(side)
			var floor_hit := _ray(p + Vector3.UP * .25, p - Vector3.UP * .25)
			if floor_hit.is_empty() or Vector3(floor_hit.normal).y < .93 or absf(Vector3(floor_hit.position).y-p.y) > .13:return false
	return true

func _brace_room_clear()->bool:
	if not is_on_floor() or get_floor_normal().y < .88:return false
	var n := get_floor_normal()
	var forward := (-global_basis.z).slide(n).normalized()
	if forward.length_squared() < .9:return false
	var right := forward.cross(n).normalized()
	var anchor := global_position + right * .28 + forward * .49
	var hit := _ray(anchor + Vector3.UP * .25, anchor - Vector3.UP * .32)
	if hit.is_empty() or Vector3(hit.normal).y < .88 or absf((Vector3(hit.position) - anchor).dot(n)) > .10:
		return false
	# Cover the actual support palm/finger envelope, not a fictional wall
	# plane. This is a one-off clearance check on the real surface.
	_brace_room_shape.size = Vector3(.34, .235, .43)
	_brace_room_query.shape = _brace_room_shape
	_brace_room_query.collision_mask = BODY_BLOCKERS
	_brace_room_query.exclude = [get_rid()]
	_brace_room_query.margin = .001
	_brace_room_query.transform = Transform3D(Basis(right, n, -forward), Vector3(hit.position) + n * .135)
	return get_world_3d().direct_space_state.intersect_shape(_brace_room_query, 1).is_empty()

func _moving_entry_speed(s:float)->float:
	return minf(s * .78, 4.0)

func _rolling_entry_speed(s:float)->float:
	return minf(s * .76, 4.2)

func _finish_impact(aborted:bool)->void:
	_impact_elapsed = -1.0
	_impact_duration = 0.0
	_roll_elapsed = -1.0
	if aborted:
		_landing_variant = "normal"
		_land_remaining = 0.0

func _start_impact(variant:String, duration:float, heading:Vector3, entry_speed:float)->void:
	_landing_variant = variant
	_impact_elapsed = 0.0
	_impact_duration = duration
	_impact_heading = Vector3(heading.x, 0.0, heading.z).normalized()
	_impact_entry_speed = maxf(0.0,entry_speed)
	_land_remaining = duration
	_roll_elapsed = 0.0 if variant == "roll" else -1.0
	_roll_heading = _impact_heading

func _begin_heavy_impact(vy:float)->void:
	# Use the actual post-contact velocity, not stick deflection or a
	# synthetic roll kick. Walls and floor solver may have removed momentum.
	var planar := Vector3(velocity.x, 0.0, velocity.z)
	var speed := planar.length()
	var axis := planar / speed if speed > .001 else -global_basis.z
	var front := -global_basis.z
	var forward_motion := axis.dot(front) > .72
	var strength := smoothstep(6.25, 10.5, absf(vy))
	var moving_duration := lerpf(.68, .80, strength)
	var roll_duration := 1.08
	var roll_room := maxf(2.35, .64 * roll_duration * _rolling_entry_speed(speed) + .75)
	var moving_room := maxf(.72, .72 * moving_duration * _moving_entry_speed(speed) + .35)
	if _last_drop >= 3.65 and vy <= -10.0 and speed >= 3.0 and axis.dot(front) > .85 and not _aim and _roll_corridor_clear(axis, roll_room):
		_start_impact("roll", roll_duration, axis, speed)
		var begin := axis * _rolling_entry_speed(speed)
		velocity.x = begin.x
		velocity.z = begin.z
	elif speed >= 1.75 and forward_motion and not _aim and _landing_corridor_clear(axis, moving_room, .88, .16):
		_start_impact("moving", moving_duration, axis, speed)
		var begin := axis * _moving_entry_speed(speed)
		velocity.x = begin.x
		velocity.z = begin.z
	else:
		var brace := _brace_room_clear() and not _aim
		_start_impact("brace" if brace else "settle", lerpf(.78, .93, strength) if brace else moving_duration, front, speed)
		velocity.x = 0.0
		velocity.z = 0.0

func _free_at(feet: Vector3) -> bool:
	_body_query.transform = Transform3D(Basis.IDENTITY, feet + CENTER)
	return get_world_3d().direct_space_state.intersect_shape(_body_query, 1).is_empty()

func _path_clear(points: Array[Vector3]) -> bool:
	for i in range(1, points.size()):
		if not _free_at(points[i]):
			return false
		var from := Transform3D(global_basis, points[i - 1])
		if test_move(from, points[i] - points[i - 1], null, 0.002, false):
			return false
	return true

## Settle on the actual checked flat top with only collision margin,
## not a visible 3.5cm fall after the action ends. Keep the larger safe
## margin for irregular landing surfaces where required.
func _landing_at(point:Vector3,y:float)->Vector3:
	var low:=Vector3(point.x,y+.012,point.z)
	return low if _free_at(low) else Vector3(point.x,y+PARKOUR_STEP,point.z)

## Cached label for the single jump control; read-only and cheap from UI.
## The final authority remains the complete swept parkour plan on press.
func get_jump_context() -> String:
	return _jump_context

# No additional world queries: all callers pass a wall/top sampled by
# the existing jump hint, approach plan or airborne obstruction check.
func _remember_visual_wall(front:Dictionary,top_y:float,known_top:bool)->void:
	if front.is_empty():return
	if _is_door_parkour_surface(front.get("collider")):
		_visual_wall_ttl=0.
		return
	var into:=Vector3(-front.normal.x,0.,-front.normal.z).normalized()
	if into.length_squared()<.9:return
	var point:Vector3=front.position
	if known_top and top_y-global_position.y<.55:return # actual stair riser
	if not known_top and _visual_wall_ttl>0.0 and into.dot(_visual_wall_into)>.98 and absf((point-_visual_wall_point).dot(into))<.055:
		top_y=_visual_wall_point.y # preserve measured top through jump
	point.y=top_y
	_visual_wall_point=point;_visual_wall_into=into;_visual_wall_ttl=.35

func get_native_wall_contact()->Dictionary:
	if _visual_wall_ttl<=0.0:return {}
	var relative:=_visual_wall_point-global_position
	var distance:=relative.dot(_visual_wall_into)
	if distance<-.035 or distance>1.10:return {}
	var sideways:=relative-_visual_wall_into*distance;sideways.y=0.0
	if sideways.length_squared()>1.1:return {}
	return {"point":_visual_wall_point,"into":_visual_wall_into}

func _peek_jump_context(intent: Vector3) -> String:
	# Two short rays at a low and chest height, then a flat-top probe near the
	# front plane. Run at most ~6 Hz; no state changes or expensive curve sweeps.
	var front: Dictionary = {}
	for h in [0.34,1.08]:
		var origin := global_position + Vector3.UP*float(h)
		var sample := _ray(origin,origin+intent*CONTEXT_REACH)
		if not sample.is_empty() and absf(sample.normal.y)<0.50 and sample.normal.dot(intent)<-0.42:
			front = sample
			break
	if front.is_empty():return "JUMP"
	if _is_door_parkour_surface(front.get("collider")):
		_visual_wall_ttl=0.
		return "JUMP"
	var normal_in := Vector3(-front.normal.x,0,-front.normal.z).normalized()
	var wall: Vector3 = global_position + normal_in*(front.position-global_position).dot(normal_in)
	var top:Dictionary = {}
	for d in [0.12,0.27]:
		var s: Vector3 = wall+normal_in*float(d)
		var hit := _ray(s+Vector3.UP*(MAX_LEDGE+0.4),s+Vector3.DOWN*0.15)
		if not hit.is_empty() and not _is_door_parkour_surface(hit.get("collider")) and hit.normal.y>0.72 and _same_front_lip(wall,float(hit.position.y),normal_in):
			top=hit
			break
	if top.is_empty() or float(top.position.y)<float(front.position.y)+.04:
		# Downward ray begins inside a wall above the standing limit;
		# a low/ground hit cannot be the top of the measured front face.
		_remember_visual_wall(front,global_position.y+MAX_LEDGE+.8,false)
		return "JUMP"
	_remember_visual_wall(front,float(top.position.y),true)
	var rise:float = top.position.y-global_position.y
	if rise<STEP_HEIGHT+.025 or rise>MAX_LEDGE:return "JUMP"
	if _native_ready():
		var depth:=_measure_top_depth(Vector3(wall.x,top.position.y,wall.z),normal_in)
		var kind:=_native_kind(rise,depth)
		if kind=="vault":return "VAULT"
		if kind=="mantle":return "MANTLE"
		if kind=="climb":return "CLIMB"
		return "JUMP"
	if rise<=LOW_LEDGE:return "SLIDE"
	var dst: Vector3 = wall+normal_in*0.66
	if _footing(dst,normal_in,top.position.y) and _free_at(Vector3(dst.x,top.position.y+PARKOUR_STEP,dst.z)):
		return "CLIMB"
	return "JUMP"

func _reject(reason: String, notify: bool = true) -> bool:
	last_parkour_reason = reason
	if notify:
		parkour_rejected.emit(reason)
	return false

## Verify a usable horizontal footplate, not merely a ray on a narrow lip.
## Five samples avoid false mantles onto platforms narrower than the stance.
func _footing(center: Vector3, direction: Vector3, required_y: float) -> bool:
	var side := Vector3(-direction.z, 0.0, direction.x)
	var offsets := [Vector3.ZERO, direction * 0.22, -direction * 0.22, side * 0.22, -side * 0.22]
	for offset: Vector3 in offsets:
		var p := center + offset
		var sample := _ray(Vector3(p.x, required_y + 0.16, p.z), Vector3(p.x, required_y - 0.14, p.z))
		if sample.is_empty() or _is_door_parkour_surface(sample.get("collider")) or sample.normal.y < 0.72 or absf(sample.position.y - required_y) > 0.09:
			return false
	return true

## Curve derivative at a waypoint, measured in metres per normalized action.
## Repeated waypoints intentionally stop the climb at its grab/hang phase.
func _curve_tangent(points: Array[Vector3], times: Array[float], i: int, start_tangent:Vector3=Vector3.ZERO,end_tangent:Vector3=Vector3.ZERO) -> Vector3:
	if i <= 0:return start_tangent
	if i >= points.size()-1:return end_tangent
	if points[i].distance_squared_to(points[i-1]) < 0.000001 or points[i].distance_squared_to(points[i+1]) < 0.000001:
		return Vector3.ZERO
	var before := (points[i] - points[i-1]) / maxf(times[i]-times[i-1],0.0001)
	var after := (points[i+1] - points[i]) / maxf(times[i+1]-times[i],0.0001)
	var tangent := (points[i+1] - points[i-1]) / maxf(times[i+1]-times[i-1],0.0001) * 0.50
	# Keep each axis within its neighbouring monotonic segment. In
	# particular, the foot-height derivative at the low plant must not
	# pull the initial capsule below the floor as the subsequent rise begins.
	for axis in range(3):
		if before[axis] * after[axis] <= 0.0:
			tangent[axis] = 0.0
		else:
			var limit := 1.5 * minf(absf(before[axis]),absf(after[axis]))
			tangent[axis] = clampf(tangent[axis],-limit,limit)
	return tangent.limit_length(10.0)

func _path_position(points: Array[Vector3], times: Array[float], t: float, smooth: bool,start_tangent:Vector3=Vector3.ZERO,end_tangent:Vector3=Vector3.ZERO) -> Vector3:
	var seg := points.size()-2
	for k in range(points.size()-1):
		if t <= times[k+1]:
			seg = k
			break
	var dt := maxf(times[seg+1] - times[seg], 0.0001)
	var u := clampf((t - times[seg]) / dt, 0.0, 1.0)
	if not smooth:
		u = u*u*(3.0-2.0*u)
		return points[seg].lerp(points[seg+1],u)
	var u2 := u*u
	var u3 := u2*u
	var m0 := _curve_tangent(points,times,seg,start_tangent,end_tangent)*dt
	var m1 := _curve_tangent(points,times,seg+1,start_tangent,end_tangent)*dt
	return points[seg]*(2.0*u3-3.0*u2+1.0) + m0*(u3-2.0*u2+u) + points[seg+1]*(-2.0*u3+3.0*u2) + m1*(u3-u2)

## Verify the actual continuous curve at short intervals with a capsule sweep.
## Unsafe rounded bends fall back to the already checked straight-segment path.
func _curve_clear(points: Array[Vector3], times: Array[float],start_tangent:Vector3=Vector3.ZERO,end_tangent:Vector3=Vector3.ZERO) -> bool:
	var prev := points[0]
	for k in range(1,37):
		var t:=lerpf(times[0],times[-1],float(k)/36.0)
		var next := _path_position(points,times,t,true,start_tangent,end_tangent)
		if not _free_at(next) or test_move(Transform3D(global_basis,prev),next-prev,null,0.002,false):
			return false
		prev = next
	return true

## Entry/exit Hermite derivatives in normalized metres, constrained to
## the actual approved first/last segment. No overshoot into the wall.
func _safe_endpoint_tangent(momentum:Vector3,segment:Vector3,span:float,duration:float)->Vector3:
	var tangent:=momentum*duration
	for axis in range(3):
		var limit:=maxf(0.0,2.7*absf(segment[axis])/maxf(span,.001))
		if tangent[axis]*segment[axis]<=0.0:tangent[axis]=0.0
		else:tangent[axis]=clampf(tangent[axis],-limit,limit)
	return tangent

## The front and rear of a real flat ledge are sampled on demand during
## traversal planning. The rig receives real obstacle depth, not a fixed prop.
func _measure_top_depth(edge:Vector3,direction:Vector3)->float:
	var last:=.08
	for i in range(1,36):
		var distance:=float(i)*.10
		var probe:=edge+direction*distance
		var result:=_ray(probe+Vector3.UP*.15,probe+Vector3.DOWN*.12)
		if result.is_empty() or _is_door_parkour_surface(result.get("collider")) or result.normal.y<.72 or absf(result.position.y-edge.y)>.07:
			break
		last=distance
	return last+.05

## Context parkour: find the actual front plane, require a flat reachable top
## and usable landing footprint, verify every segment with a capsule sweep.
## Airborne grab is distinct from a standing climb. A real jump raises
## the feet first, then the short reach probe checks current hand height;
## no extra jump impulse, no position teleport, and no repeated catch.
func _ground_wall_reach(intent:Vector3)->Dictionary:
	# Presentation-only: a wall beside a grounded player's shoulders.
	# This read on button-down cannot grant hand contact or parkour.
	var d:=Vector3(intent.x,0,intent.z).normalized()
	if d.length_squared()<.9:return {}
	var o:=global_position+Vector3.UP*1.67
	var hit:=_ray(o,o+d*.88)
	if hit.is_empty() or _is_door_parkour_surface(hit.get("collider")) or absf(hit.normal.y)>.4 or hit.normal.dot(d)>-.42:return {}
	return {"point":hit.position,"out":Vector3(hit.normal.x,0,hit.normal.z).normalized(),"owner":hit.collider}

func _limit_native_air_wall_motion(_delta:float)->void:
	# Collision capsule governs physical approach; a jump never stops 78 cm
	# from a tall wall. Notify skin guard about the nearby plane only.
	var d:=Vector3(velocity.x,0,velocity.z)
	if d.length_squared()<.001:
		# A stationary wall jump / landing has no horizontal velocity.
		# Recheck the REAL wall so the visual clearance layer does not
		# expire and allow the arms or head through it on landing.
		if not _air_wall_pose.is_empty():d=-Vector3(_air_wall_pose.out)
		elif _visual_wall_ttl>0.0:d=_visual_wall_into
		else:return
	d=d.normalized()
	for h in [1.23,.62]:
		var a:=global_position+Vector3.UP*float(h)
		var span:=.88 if velocity.x*velocity.x+velocity.z*velocity.z<.001 else RADIUS+.22
		var wall:=_ray(a,a+d*span)
		if not wall.is_empty() and absf(wall.normal.y)<.45:
			_remember_visual_wall(wall,global_position.y+2.55,false)
			break

func get_air_grip_contact()->Dictionary:
	return _air_grip.duplicate()

func _find_air_ledge(raw_dir:Vector3)->Dictionary:
	var ledge := _grip_sensor.scan(self,raw_dir)
	# Defensive: no moving leaf may be retained as a physical hand anchor.
	if _is_door_parkour_surface(ledge.get("owner")) or _is_door_parkour_surface(ledge.get("face_owner")):
		return {}
	for owner in ledge.get("anchor_owners", []):
		if _is_door_parkour_surface(owner):return {}
	return ledge

func _grip_still_supported()->bool:
	if _air_grip.is_empty() or not is_instance_valid(_air_grip.get("owner")) or _is_door_parkour_surface(_air_grip.get("owner")) or _is_door_parkour_surface(_air_grip.get("face_owner")):return false
	var direction:Vector3=_air_grip.into
	for i in 2:
		var key:String=["left","right"][i]
		var a:Vector3=_air_grip[key]
		var top:=_ray(a+Vector3.UP*.075,a-Vector3.UP*.075)
		if top.is_empty() or top.collider!=_air_grip.anchor_owners[i] or top.normal.y<.74 or absf(top.position.y-a.y)>.045:return false
	var edge:Vector3=_air_grip.point
	var face:=_ray(edge-direction*.075-Vector3.UP*.04,edge+direction*.1-Vector3.UP*.04)
	return not face.is_empty() and face.collider==_air_grip.face_owner and face.normal.dot(direction)<-.7 and absf((face.position-edge).dot(direction))<.055

func _tick_air_hang(delta:float,direction:Vector3)->void:
	_hang_release_delay=maxf(0.,_hang_release_delay-delta)
	rotation.y=rotate_toward(rotation.y,atan2(-_parkour_facing.x,-_parkour_facing.z),deg_to_rad(600.)*delta)
	_jump_context="CLIMB"
	# Preserve a genuine early retry through the short grab debounce. Holding
	# Jump is not a new jump edge; forward input is only a pull-up request here.
	if _jump_buffer>0.:
		_hang_retry_queued=true;_jump_buffer=0.
	var drop:=direction.dot(_parkour_facing)<-.36 or not _grip_still_supported()
	var wants_pull:=_hang_retry_queued or _jump_held or direction.dot(_parkour_facing)>.42
	if not drop and wants_pull and _hang_release_delay<=0.:
		_hang_retry_queued=false;_hang_release_delay=.38
		var e:Vector3=_air_grip.point
		if _begin_native_path(global_position,Vector3(e.x,e.y-2.,e.z),e.y,_parkour_facing,"climb",_measure_top_depth(e,_parkour_facing),true):
			_air_hanging=false
			_advance_parkour(delta)
		else:last_parkour_reason="holding ledge: no safe top-out; move back to drop"
		return
	if drop:
		_release_face={"point":_air_grip.point,"into":_air_grip.into,"owner":_air_grip.face_owner}
		_air_hanging=false;_air_grip={};_native_anchor_kind="";parkour_progress=0.;last_parkour_reason="";_hang_retry_queued=false;_jump_buffer=0.
		_fall_apex=global_position.y;_landing_variant="normal"
		velocity=Vector3.DOWN*.35;_grip_retry_delay=.35
		_set_action("fall")

func _begin_air_catch(raw_dir:Vector3)->bool:
	var ledge:=_find_air_ledge(raw_dir)
	_air_grip=ledge
	if not ledge.is_empty():
		_remember_visual_wall({"normal":-Vector3(ledge.into),"position":ledge.point},ledge.point.y,true)
	if ledge.is_empty() or not ledge.can_grip:return false
	var start:=global_position
	var direction:Vector3=ledge.into
	var edge:Vector3=ledge.point
	var rise:float=ledge.height
	var incoming:=velocity
	if _native_ready():
		# No world-floor query, promised future apex, height class or
		# downward-speed gate. A valid grip does not imply a valid deck.
		var depth:=_measure_top_depth(edge,direction)
		_air_grip["caught"]=true;_air_grip["weight"]=1.
		if _begin_native_path(start,Vector3(edge.x,edge.y-2.,edge.z),edge.y,direction,"climb",depth,true):
			return true
		# Hands contact a lip, but the body cannot stand above it. Hold
		# outside the obstacle; press away to release, jump to retry.
		_air_hanging=true;_hang_release_delay=.18;_hang_retry_queued=false;_jump_active=false;_jump_context="CLIMB"
		_parkour_airborne=true;_parkour_contact_world=edge;_parkour_facing=direction
		_parkour_height=rise;_parkour_depth=depth;_jump_buffer=0.;_coyote=0.
		parkour_progress=.29;_native_anchor_kind="climb";_native_entry_phase=.29
		_native_anchor_edge=edge;_native_anchor_floor=edge.y-2.;_native_entry_setback=0.
		_native_entry_floor_offset=0.;_native_floor_blend_from=0.;_native_floor_blend_to=1.;_native_exit_shift=Vector3.ZERO
		velocity=Vector3.ZERO;_visual_velocity=Vector3.ZERO;grounded=false
		last_parkour_reason="holding ledge: no safe top-out; move back to drop"
		_set_action("climb")
		return true
	# Descending catches are allowed only while the hands remain physically
	# near their ledge; do not turn an unreachable falling jump into flight.

	var approach:float=clampf(ledge.distance-(RADIUS+(.10 if incoming.dot(direction)>4.5 else .185)),-.025 if ledge.distance<RADIUS+.035 else 0.0,.57)
	var near_wall:=start+direction*approach
	# Lift from the actually reached height into a controlled arm-loaded
	# hang; the horizontal clearance is the same as the standing high climb.
	var grab:=Vector3(near_wall.x,maxf(start.y,edge.y-1.57),near_wall.z)
	var pull:=Vector3(near_wall.x,edge.y-1.08,near_wall.z)
	var air_duration:=clampf(1.59+(rise-1.57)*.22,1.58,1.78)
	# Reach timing depends on the actual gap and speed, not an arbitrary
	# stopped 16%-long hang. Move toward the hand anchor promptly; the
	# following pull is the slower load-bearing part.
	var horizontal_gap:=Vector2(grab.x-start.x,grab.z-start.z).length()
	var vertical_gap:=absf(grab.y-start.y)
	var forward_speed:=maxf(0.0,incoming.dot(direction))
	var reach_time:=maxf(.13,maxf(vertical_gap/3.7,horizontal_gap/maxf(1.45,forward_speed*.68)))
	var grab_phase:=lerpf(.36,.20+clampf(reach_time/air_duration,.08,.105 if forward_speed>4.5 else .15),smoothstep(2.4,4.2,forward_speed))
	var clear_xz:=near_wall+direction*clampf(ledge.distance-approach-RADIUS-.045,0.0,.10)
	var raised:=Vector3(clear_xz.x,edge.y+.08,clear_xz.z)
	var moving_exit:=_move.length()>.20 and (Basis(Vector3.UP,yaw)*Vector3(_move.x,0,_move.y)).normalized().dot(direction)>.4
	var deck_depths:Array=[.66,.88,1.12,.49] if moving_exit else [.49,.66,.88,1.12]
	for depth in deck_depths:
		var destination:=edge+direction*float(depth)
		if not _footing(destination,direction,edge.y):
			continue
		var landing:=_landing_at(destination,edge.y)
		var above_xz:=destination-direction*minf(.20,maxf(0.0,float(depth)-.42)) if moving_exit else destination
		var above:=Vector3(above_xz.x,edge.y+.08,above_xz.z)
		var points:Array[Vector3]=[start,grab,pull,raised,above,landing]
		var times:Array[float]=[.20,grab_phase,.51,.68,.89,1.0]
		# If catching on descent, let the last fraction of real downward
		# momentum settle before reversing into the arm-loaded pull.
		if incoming.y<-.15:
			var brake:=start+direction*clampf(incoming.dot(direction)*.028,0.0,maxf(0.0,ledge.distance-RADIUS-.05))+Vector3.UP*incoming.y*.027
			points.insert(1,brake)
			times.insert(1,.235)
		if not _path_clear(points):continue
		var tangent:=_safe_endpoint_tangent(incoming,points[1]-start,times[1]-times[0],air_duration)
		var end_tangent:=_safe_endpoint_tangent(direction*clampf(_analog_speed(_move.length())*.55,.6,2.6),points[-1]-points[-2],times[-1]-times[-2],air_duration) if moving_exit else Vector3.ZERO
		var valid_curve:=false
		for weight in [1.0,.75,.50,.25]:
			if _curve_clear(points,times,tangent*float(weight),end_tangent):
				tangent*=float(weight)
				valid_curve=true
				break
		if not valid_curve:continue
		_parkour_smooth=true
		_parkour_start_tangent=tangent
		_parkour_end_tangent=end_tangent
		_parkour_points=points
		_parkour_times=times
		_parkour_kind="climb"
		_parkour_duration=air_duration
		_parkour_elapsed=_parkour_duration*.20
		_parkour_airborne=true
		_parkour_entry_speed=Vector2(incoming.x,incoming.z).length()
		_parkour_depth=_measure_top_depth(edge,direction)
		_jump_active=false
		parkour_progress=.20
		_parkour_height=rise
		_parkour_contact_world=edge
		_parkour_facing=direction
		_last_path_position=start
		# Keep the incoming velocity visible through the transition;
		# _advance_parkour immediately replaces it with actual swept motion.
		grounded=false
		_jump_buffer=0.0
		_coyote=0.0
		attack_phase=0.0
		_attack_remaining=0.0
		last_parkour_reason=""
		_set_action("climb")
		return true
	return false

## Native-source controller branch. The old generic traversal remains intact
## for legacy rigs/scenes. Exact ready clip poses run on the new aligned yard;
## these are collision proxy paths timed to the measured source action.
func _native_ready()->bool:
	return is_instance_valid(rig) and rig.has_method("set_native_parkour_anchor") and rig.has_method("has_native_clip")

func _native_kind(rise:float,depth:float)->String:
	if rise>=1.00 and rise<=1.22 and depth<.95 and bool(rig.call("has_native_clip","vault")):return "vault"
	if rise>=.84 and rise<=1.16 and depth>=.7 and bool(rig.call("has_native_clip","mantle")):return "mantle"
	if rise>=1.80 and rise<=MAX_LEDGE and depth>=.82 and bool(rig.call("has_native_clip","climb")):return "climb"
	# Clip classes no longer restrict the physical decision to exact authored
	# demonstration heights. Non-nominal grounded routes still require the
	# projected bilateral reach and all real footing/capsule checks below.
	if rise>=STEP_HEIGHT+.025 and rise<=1.30 and depth<.95 and bool(rig.call("has_native_clip","vault")):return "vault"
	if rise>=STEP_HEIGHT+.025 and rise<=1.48 and depth>=.70 and bool(rig.call("has_native_clip","mantle")):return "mantle"
	if rise>=1.25 and rise<1.80 and depth>=.55 and bool(rig.call("has_native_clip","climb")):return "climb"
	return ""

func _native_length(kind:String)->float:
	return .733333333 if kind=="vault" else (.666666667 if kind=="mantle" else 1.30)

func _native_profile(kind:String,p:float)->Vector2:
	var rows:Array=NATIVE_VAULT_ANCHOR if kind=="vault" else (NATIVE_MANTLE_ANCHOR if kind=="mantle" else NATIVE_CLIMB_ANCHOR)
	var t:=clampf(p,0.,1.)*_native_length(kind)
	for i in range(1,rows.size()):
		var a:Vector3=rows[i-1];var b:Vector3=rows[i]
		if t<=b.x:
			var f:=clampf((t-a.x)/maxf(b.x-a.x,.001),0.,1.)
			return Vector2(lerpf(a.y,b.y,f),lerpf(a.z,b.z,f))
	var end:Vector3=rows[-1]
	return Vector2(end.y,end.z)

func _native_climb_foot_y(p:float)->float:
	var rows:=[Vector2(.23,.055),Vector2(.269,.011),Vector2(.308,.076),Vector2(.346,.173),Vector2(.385,.286),Vector2(.423,.463),Vector2(.462,.617),Vector2(.50,.770),Vector2(.538,.933),Vector2(.577,1.114)]
	for i in range(1,rows.size()):
		var a:Vector2=rows[i-1];var b:Vector2=rows[i]
		if p<=b.x:return lerpf(a.y,b.y,clampf((p-a.x)/(b.x-a.x),0.0,1.0))
	return rows[-1].y

# Current Denim, sampled from the unchanged native climb at actual game pose
# after blend. Relative lowest visible sole vs source-root phase (metres).
# A lowered grounded climb enters the already-arm-loaded pose when its real
# feet match the launch floor, rather than lowering the whole body underground.
func _lower_climb_sole(p:float)->float:
	var rows:=[Vector2(.307,.014),Vector2(.327,.0582),Vector2(.357,.1256),Vector2(.376,.1873),Vector2(.406,.3152),Vector2(.426,.4068),Vector2(.455,.5279),Vector2(.485,.6464),Vector2(.504,.7293),Vector2(.534,.859)]
	for i in range(1,rows.size()):
		var a:Vector2=rows[i-1];var b:Vector2=rows[i]
		if p<=b.x:return lerpf(a.y,b.y,clampf((p-a.x)/(b.x-a.x),0.,1.))
	return rows[-1].y

func _lower_climb_entry(rise:float)->float:
	var needed:=2.-rise
	for i in range(320,501,5):
		var p:=float(i)*.001
		if _native_profile("climb",p).y+_lower_climb_sole(p)>=needed+.012:return p
	return .50

func _native_anchor_world(p:float)->Vector3:
	var v:=_native_profile(_native_anchor_kind,p)
	# Brief whole-character entry alignment keeps the preceding ready
	# gait outside the lip while it crossfades into the exact source pose.
	# No joint keys are modified; offset fades before authored support.
	var entry_time:=maxf(0.0,p-_native_entry_phase)*_native_length(_native_anchor_kind)
	var setback:=_native_entry_setback*(1.0-smoothstep(.03,.135,entry_time))
	if _native_anchor_kind=="vault":setback+=.012
	# In the newly phase-matched low grounded climb the trailing shin can
	# graze the actual front plane around .65 after the pull. A bounded
	# 25 mm source-root clearance here (not physics or limb scale) prevents
	# that measured contact without disturbing the planted grip preparation.
	if not _parkour_airborne and _native_anchor_kind=="climb" and _native_entry_phase>=.32:
		setback+=.025*smoothstep(.57,.625,p)*(1.-smoothstep(.665,.74,p))
	var floor_clear:=.035*(1.0-smoothstep(.20,.35,p)) if _native_anchor_kind=="climb" else .012*(1.0-smoothstep(.10,.30,p))
	var alignment:=1.0-smoothstep(_native_floor_blend_from,_native_floor_blend_to,p)
	var origin_y:=_native_anchor_floor+_native_entry_floor_offset*alignment
	# A lowered vault returns to its launch-height floor after clearing the
	# obstacle, not the lower virtual source floor used at the hand plant.
	if _native_anchor_kind=="vault":origin_y+=_native_entry_floor_offset*smoothstep(.65,.94,p)
	# Protect the torso while blending into a grip that was already measured.
	if _parkour_airborne and _native_entry_floor_offset<-.04:
		setback+=minf(.30,-_native_entry_floor_offset*.7)*alignment
	return Vector3(_native_anchor_edge.x,origin_y,_native_anchor_edge.z)-_parkour_facing*(v.x+setback)+Vector3.UP*(v.y+floor_clear)+_native_exit_shift*smoothstep(.70,1.0,p)

func _begin_native_path(start:Vector3,edge:Vector3,top_y:float,direction:Vector3,kind:String,depth:float,airborne:bool)->bool:
	# Preserve the exact historic primary path if it still fits real geometry.
	if _try_native_path(start,edge,top_y,direction,kind,depth,airborne):return true
	if kind=="vault":return false
	var nominal:float=1.7928-_native_profile(kind,1.).x
	var preferred:=clampf(depth-.265,.245,nominal) if airborne else nominal
	# The same centre can have a different real floor height on a slope.
	if _try_native_path(start,edge,top_y,direction,kind,depth,airborne,preferred,0.):return true
	# A hand-grip is a point on a lip, not a guarantee of a centred stance.
	# Try the same depth slightly further along the actual edge first; body
	# shifts only after the checked vertical pull has cleared the lip.
	for offset in [.18,-.18,.32,-.32,.44,-.44]:
		if _try_native_path(start,edge,top_y,direction,kind,depth,airborne,preferred,float(offset)):return true
	# The old 10 cm top-depth samples can overestimate a 50 cm slab by 5 cm.
	# These are candidate foot centres only; five actual rays and the full
	# capsule must independently pass, even on a narrow or sloping slab.
	var distances:Array=[maxf(.245,preferred-.08),maxf(.245,preferred-.16),.25,.32,.40,.49,.66,.82,1.05]
	for d in distances:
		if absf(float(d)-preferred)<.012:continue
		if _try_native_path(start,edge,top_y,direction,kind,depth,airborne,float(d)):return true
	# Bounded corner + depth alternatives; no new query on ordinary movement.
	for offset in [.24,-.24,.40,-.40]:
		for d in [.25,.40,.60]:
			if _try_native_path(start,edge,top_y,direction,kind,depth,airborne,float(d),float(offset)):return true
	return _reject("no supported, clear top-out",not airborne)

func _try_native_path(start:Vector3,edge:Vector3,top_y:float,direction:Vector3,kind:String,depth:float,airborne:bool,landing_distance:float=-1.,side_offset:float=0.)->bool:
	if not bool(rig.call("has_native_clip",kind)):return false
	var floor_y:=edge.y
	var base_height:=1.10 if kind=="vault" else (1.0 if kind=="mantle" else 2.0)
	var absolute_rise:=top_y-floor_y
	var nonnominal_ground:=not airborne and absf(absolute_rise-base_height)>.15
	var lower_climb:=not airborne and kind=="climb" and absolute_rise<1.85 and nonnominal_ground
	var height_adapted:bool=(kind=="climb" and airborne) or nonnominal_ground
	if not airborne and kind=="climb" and (absolute_rise<1.25 or absolute_rise>MAX_LEDGE):return false
	if not airborne and kind!="climb" and (absolute_rise<STEP_HEIGHT+.025 or absolute_rise>1.48):return false
	# The airborne probe authorizes only relative physical ledge reach.
	# Here no nominal source obstacle height can disable a genuine catch.
	var floor_offset:=0.0
	var floor_from:=0.0
	var floor_to:=1.0
	var dist:float=(edge-start).dot(direction)
	var ref:=_native_profile(kind,0.).x
	var dur:=_native_length(kind)
	var exit_z:=3.1123 if kind=="vault" else 1.7928
	var nominal_distance:=exit_z-_native_profile(kind,1.).x
	var final_distance:=nominal_distance
	if airborne:final_distance=clampf(depth-.265,.245,final_distance)
	var alternative:=landing_distance>0.
	if alternative:final_distance=landing_distance
	var side:=Vector3(-direction.z,0.,direction.x)
	var lip:=Vector3(edge.x,top_y,edge.z)
	var landing_xz:=lip+direction*final_distance+side*side_offset
	var land_y:=top_y
	if alternative:
		# Measure the real candidate floor, including a continuous gentle
		# slope. Never assume that the lip height equals the deck behind it.
		var floor_hit:=_ray(landing_xz+Vector3.UP*.38,landing_xz-Vector3.UP*.30)
		if floor_hit.is_empty() or _is_door_parkour_surface(floor_hit.get("collider")) or floor_hit.normal.y<.74:return false
		land_y=float(floor_hit.position.y)
		if absf(land_y-top_y)>.25:return false
		# Adjacent pieces may constitute one deck, but no gap or high step.
		var count:=maxi(2,ceili(final_distance/.15))
		var last_y:=top_y
		for i in range(1,count+1):
			var support:=lip.lerp(landing_xz,float(i)/float(count))
			var r:=_ray(support+Vector3.UP*.38,support-Vector3.UP*.30)
			if r.is_empty() or _is_door_parkour_surface(r.get("collider")) or r.normal.y<.74 or absf(float(r.position.y)-last_y)>.10:return false
			last_y=float(r.position.y)
		# Include a modest forward torso/exit clearance envelope; a tiny
		# exposed strip under a ceiling is not a safe place to pull up.
		if not _free_at(Vector3(landing_xz.x,land_y+.075,landing_xz.z)+direction*.20):return false
	if kind=="vault":
		var floor:=_ray(landing_xz+Vector3.UP*.2,landing_xz-Vector3.UP*(base_height+.45))
		if floor.is_empty() or _is_door_parkour_surface(floor.get("collider")) or floor.normal.y<.72 or absf(float(floor.position.y)-floor_y)>.16:return false
		land_y=float(floor.position.y)
	if not _footing(landing_xz,direction,land_y):return false
	var landing:=_landing_at(landing_xz,land_y)
	if not _free_at(landing):return false
	var phase:=clampf((ref-dist)/(3.12 if kind=="vault" else 1.80),0.,.20)
	if airborne:phase=clampf(.36+maxf(0.,start.y-floor_y-.16)*.22,.36,.53)
	if height_adapted and airborne:
		# Retain the actual authored reach (source t≈.31-.38), not a
		# late pose already pulling on an unseen wall. Initial virtual
		# origin is matched to the jumping body, then converges to lip.
		var nominal_floor:=top_y-base_height
		var relative_feet:=start.y-nominal_floor
		phase=.269
		if relative_feet>.076:
			phase=clampf(.308+(relative_feet-.076)*.37,.308,.50)
		floor_offset=start.y-(nominal_floor+_native_profile(kind,phase).y+_native_climb_foot_y(phase))
		floor_from=phase
		floor_to=maxf(.39,phase+.085)
		dur+=clampf(absf(floor_offset)*.60,0.,.42)
	elif lower_climb:
		phase=_lower_climb_entry(absolute_rise)
		var nominal_floor:=top_y-base_height
		floor_offset=floor_y+.015-(nominal_floor+_native_profile(kind,phase).y+_lower_climb_sole(phase))
		floor_from=phase;floor_to=phase+.10
		dur+=clampf(absf(absolute_rise-base_height)*.45,0.,.26)
	elif height_adapted:
		# Adapt whole-root entry height, not bone lengths. Accepted high
		# climb timing stays exact; lower source poses align during lift.
		phase=minf(phase,.12)
		floor_offset=floor_y-(top_y-base_height)
		floor_from=maxf(.16,phase+.025)
		floor_to=.282 if floor_offset<=0. and kind=="climb" else (.37 if kind=="climb" else .40)
		dur+=clampf(absf(floor_offset)*.65,0.,.44)
	# The native clip can be later in its approach when already adjacent
	# to the lip. The collision body is never repositioned instantaneously.
	var near_distance:=maxf(RADIUS+.018,minf(RADIUS+.055,dist))
	var near:=Vector3(edge.x,start.y,edge.z)-direction*near_distance
	var apex:=maxf(top_y,land_y)+.075
	var points:Array[Vector3]=[];var times:Array[float]=[]
	if kind=="vault":
		var clear:=Vector3(edge.x,apex,edge.z)+direction*(depth+RADIUS+.075)
		points=[start,Vector3(near.x,apex,near.z),clear,landing]
		times=[phase,maxf(.35,phase+.22),.69,1.0]
	elif kind=="mantle":
		var plant_t:=maxf(.22,phase+.055)
		points=[start,Vector3(near.x,maxf(start.y,floor_y+.32),near.z),Vector3(near.x,apex,near.z),Vector3(landing.x,apex,landing.z),landing]
		times=[phase,plant_t,maxf(.50,plant_t+.12),.89,1.0]
	else:
		var near_t:=maxf(.34,phase+.07)
		var pull_t:=maxf(.59,near_t+.08)
		var clear_t:=maxf(.76,pull_t+.10)
		var near_y:=maxf(start.y,floor_y+.18+maxf(0.,absolute_rise-base_height)*.80 if not airborne else start.y+.12)
		var pull_y:=maxf(near_y,top_y-.65)
		points=[start,Vector3(near.x,near_y,near.z),Vector3(near.x,pull_y,near.z),Vector3(near.x,apex,near.z),Vector3(landing.x,apex,landing.z),landing]
		times=[phase,near_t,pull_t,minf(clear_t,.84),.94,1.0]
		if height_adapted and not airborne and not lower_climb:
			# Source coils into a crouch until .2s. Keep real feet
			# supported during the load, then physically sweep the lift.
			var compression_t:=maxf(.16,phase+.015)
			var compression:=start.lerp(Vector3(near.x,start.y,near.z),.22)+Vector3.UP*.065
			points.insert(1,compression)
			times.insert(1,compression_t)
	if not _path_clear(points):return _reject("native clip destination blocked",false)
	var incoming:=velocity
	var tangent:=_safe_endpoint_tangent(incoming+Vector3.UP*minf(2.8,maxf(0.0,incoming.dot(direction))*.48) if not airborne else incoming,points[1]-start,times[1]-times[0],dur)
	var want:=_analog_speed(_move.length())
	var moving:=want>.35 and (Basis(Vector3.UP,yaw)*Vector3(_move.x,0.,_move.y)).normalized().dot(direction)>.4
	# Endpoint derivative is bounded by the validated last segment.
	var exit_speed:=clampf(want,.65,4.2)
	var end_tangent:=_safe_endpoint_tangent(direction*exit_speed,points[-1]-points[-2],times[-1]-times[-2],dur) if moving else Vector3.ZERO
	# A short diagonal terminal segment produces a legitimate forward
	# derivative for the native exit while continuing to sweep geometry.
	if moving and kind!="vault":
		var alt:=points.duplicate();alt[-2]=Vector3(landing.x,apex,landing.z)-direction*.22
		if _path_clear(alt):points.assign(alt);end_tangent=_safe_endpoint_tangent(direction*exit_speed,points[-1]-points[-2],times[-1]-times[-2],dur)
	var smooth:=false
	for w in [1.0,.65,.35,0.0]:
		if _curve_clear(points,times,tangent*float(w),end_tangent):tangent*=float(w);smooth=true;break
	if not smooth and _curve_clear(points,times):tangent=Vector3.ZERO;end_tangent=Vector3.ZERO;smooth=true
	# A height-adapted path is accepted only with a checked continuous
	# curve, not a series of stop/start interpolation plateaus.
	if height_adapted and not smooth:return _reject("native high climb blocked",false)
	_parkour_points=points;_parkour_times=times;_parkour_kind=kind;_parkour_duration=dur;_parkour_elapsed=dur*phase
	_parkour_start_tangent=tangent if smooth else Vector3.ZERO;_parkour_end_tangent=end_tangent if smooth else Vector3.ZERO;_parkour_smooth=smooth
	_parkour_airborne=airborne;_parkour_entry_speed=Vector2(incoming.x,incoming.z).length();_parkour_depth=depth
	_parkour_height=top_y-start.y;_parkour_contact_world=Vector3(edge.x,top_y,edge.z);_parkour_facing=direction;_last_path_position=start
	_native_anchor_kind=kind;_native_anchor_edge=_parkour_contact_world;_native_anchor_floor=top_y-base_height
	_native_entry_phase=phase
	_native_height_adapted=height_adapted
	_native_entry_floor_offset=floor_offset
	_native_floor_blend_from=floor_from
	_native_floor_blend_to=floor_to
	_native_exit_shift=(landing_xz-(lip+direction*nominal_distance))+Vector3.UP*(land_y-top_y) if alternative else Vector3.ZERO
	if kind=="vault" and nonnominal_ground:_native_exit_shift.y=land_y-floor_y
	_native_entry_setback=maxf(.15 if airborne else 0.,clampf((ref-dist)*.35,0.,.20))
	if not airborne and kind!="vault" and Vector2(incoming.x,incoming.z).length()>4.5:
		# During a fast run the pre-clip stride may project beyond the
		# capsule. Align that brief source transition back from the lip.
		_native_entry_setback=maxf(_native_entry_setback,.45)
	parkour_progress=phase;_jump_active=false;grounded=false;attack_phase=0.;_attack_remaining=0.;last_parkour_reason="";_coyote=0.;_jump_buffer=0.
	_set_action(kind)
	return true

# Planned grounded reach from a real, capsule-clear approach. This is never
# a physical airborne grip permission: air_grip_sensor still requires both
# weighted skin contacts on the current frame.
func _ground_lip_reachable(start:Vector3,edge:Vector3,into:Vector3)->bool:
	_ground_plant.clear()
	if not is_instance_valid(rig) or not rig.has_method("get_air_grip_chains"):return false
	var chains:Array=rig.call("get_air_grip_chains")
	if chains.size()!=2:return false
	var lateral:=Vector3(-into.z,0.,into.x)
	var near:=Vector3(edge.x,start.y,edge.z)-into*(RADIUS+.055)
	if not _free_at(near+Vector3.UP*.015):return false
	var facing:=Basis(Vector3.UP,atan2(-into.x,-into.z))
	var current:Array[Vector3]=[]
	for c in chains:current.append(global_basis.inverse()*(Vector3(c.shoulder)-global_position))
	var postures:Array=[current]
	# A *grounded planned* plant may transition from a previous visual blend
	# to the rig's measured resting shoulder offsets. Never substitute rest
	# bones in the airborne grip sensor, and never increase the actual chain
	# lengths. Ignore the preceding clip's temporary whole-body translation.
	if "skeleton" in rig and "body" in rig and is_instance_valid(rig.skeleton) and is_instance_valid(rig.body):
		var sk:Skeleton3D=rig.skeleton;var b:Node3D=rig.body
		var rest:Array[Vector3]=[]
		for bone in ["LeftUpperArm","RightUpperArm"]:
			var id:=sk.find_bone(bone)
			if id<0:break
			var local:=global_basis.inverse()*((sk.global_transform*sk.get_bone_global_rest(id).origin)-b.global_position)
			if local.y<.95 or local.y>1.65 or absf(local.x)>.50:break
			rest.append(local)
		if rest.size()==2:postures.append(rest)
	for half:float in [.183,.12]:
		var anchors:Array[Vector3]=[];var owners:Array=[]
		for i in 2:
			var a:=edge+lateral*half*(-1. if i==0 else 1.)+into*.037
			var top:=_ray(a+Vector3.UP*.12,a-Vector3.UP*.10)
			if top.is_empty() or _is_door_parkour_surface(top.get("collider")) or top.normal.y<.74 or absf(float(top.position.y)-edge.y)>.055:break
			a.y=top.position.y+.009;anchors.append(a);owners.append(top.collider)
		if anchors.size()!=2:continue
		for posture in postures:
			var both:=true
			for i in 2:
				var shoulder:=near+facing*Vector3(posture[i]);var a:Vector3=anchors[i]
				# Low grounded plants include native knee compression/lean;
				# lower projected shoulder at most 40cm, never extend an arm.
				if edge.y-start.y<=1.35:shoulder.y-=clampf(shoulder.y-edge.y-.38,0.,.40)
				if shoulder.distance_to(a)>float(chains[i].length)+.026:both=false;break
				if not _ray(shoulder,a-into*.055+Vector3.UP*.035).is_empty():both=false;break
			if both:
				_ground_plant={"point":edge,"into":into,"left":anchors[0],"right":anchors[1],"owners":owners}
				return true
	return false

# Apply only to the new grounded lower-climb preparation, never the existing
# airborne grip, mantle/vault source, or post-landing/locomotion.
func _ground_plant_weight()->float:
	if _ground_plant.is_empty() or _parkour_airborne or _parkour_kind!="climb" or _native_entry_phase<.32 or _parkour_points.is_empty() or parkour_progress>=.65:return 0.
	var phase:=parkour_progress
	var requested:=smoothstep(_native_entry_phase,_native_entry_phase+.035,phase)*(1.-smoothstep(.49,.53,phase))
	if requested<.001:return 0.
	var chains:Array=rig.call("get_air_grip_chains")
	if chains.size()!=2:return 0.
	var into:Vector3=_ground_plant.into
	for i in 2:
		var a:Vector3=_ground_plant["left" if i==0 else "right"]
		var shoulder:Vector3=chains[i].shoulder
		# The real current arm must be able to reach the actual current ledge.
		# No contact animation is forced when the source pose is out of reach.
		if shoulder.distance_to(a)>float(chains[i].length)+.015:return 0.
		var top:=_ray(a+Vector3.UP*.075,a-Vector3.UP*.075)
		if top.is_empty() or top.collider!=_ground_plant.owners[i] or top.normal.y<.74 or absf(float(top.position.y)-a.y)>.04:return 0.
		if not _ray(shoulder,a-into*.055+Vector3.UP*.035).is_empty():return 0.
	return requested

# A top ray must terminate at the same physical front lip, not a roof/setback
# belonging to another shape on a compound architecture/road body.
func _same_front_lip(wall_point:Vector3,top_y:float,direction:Vector3)->bool:
	var e:=Vector3(wall_point.x,top_y,wall_point.z)
	var lip:=_ray(e-direction*.085-Vector3.UP*.04,e+direction*.10-Vector3.UP*.04)
	return not lip.is_empty() and not _is_door_parkour_surface(lip.get("collider")) and lip.normal.dot(direction)<-.62 and absf((lip.position-e).dot(direction))<.055

func _begin_parkour(raw_dir: Vector3, close_wall: bool = false) -> bool:
	_ground_plant.clear()
	if not is_on_floor():
		return _reject("airborne", false)
	var intent := Vector3(raw_dir.x, 0.0, raw_dir.z).normalized()
	if intent.length_squared() < 0.001:
		return _reject("no direction", false)
	var start := global_position
	var front: Dictionary = {}
	var reach := CONTEXT_REACH + clampf(Vector2(velocity.x,velocity.z).length()*0.022,0.0,0.12)
	for h in [0.32, 0.64, 1.08, 1.48]:
		var origin := start + Vector3.UP * float(h)
		var sample := _ray(origin, origin + intent * reach)
		if not sample.is_empty() and absf(sample.normal.y) < 0.50 and sample.normal.dot(intent) < -0.42:
			front = sample
			break
	if front.is_empty():
		return _reject("", false)
	if _is_door_parkour_surface(front.get("collider")):
		_visual_wall_ttl=0.
		return _reject("", false) # ordinary jump may physically push the leaf
	# Detect continuous tall faces even when a downward top ray would begin
	# inside the wall. This keeps high rejection explicit rather than a silent jump.
	var high_origin := start+Vector3.UP*(MAX_LEDGE+0.055)
	var high_face := _ray(high_origin,high_origin+intent*reach)
	if not high_face.is_empty() and high_face.collider==front.collider and absf(high_face.normal.y)<0.55 and absf((high_face.position-front.position).dot(Vector3(front.normal)))<.055:
		_remember_visual_wall(front,global_position.y+MAX_LEDGE+.8,false)
		return _reject("",false) # permit an ordinary ballistic jump and evaluate later in flight
	# Align to the obstacle for reliable diagonal approaches instead of trying
	# to fit an angled capsule at a corner. Project onto its actual front plane.
	var direction := Vector3(-front.normal.x,0.0,-front.normal.z).normalized()
	var front_point: Vector3 = front.position
	var front_distance := (front_point - start).dot(direction)
	var wall_point := start + direction*front_distance
	var top_hit: Dictionary = {}
	for depth in [0.12,0.27,0.46]:
		var sample_xz := wall_point + direction*float(depth)
		var candidate := _ray(sample_xz + Vector3.UP*(MAX_LEDGE+0.40), sample_xz + Vector3.DOWN*0.15)
		if not candidate.is_empty() and not _is_door_parkour_surface(candidate.get("collider")) and candidate.normal.y > 0.72 and _same_front_lip(wall_point,float(candidate.position.y),direction):
			top_hit = candidate
			break
	if top_hit.is_empty():
		_remember_visual_wall(front,global_position.y+MAX_LEDGE+.8,false)
		return _reject("no flat top")
	var top_y: float = top_hit.position.y
	_remember_visual_wall(front,top_y,true)
	var rise := top_y - start.y
	if rise < STEP_HEIGHT+.025:
		return _reject("",false)
	if rise > MAX_LEDGE:
		return _reject("",false) # permit an ordinary ballistic jump and evaluate later in flight
	if _native_ready():
		var depth:=_measure_top_depth(Vector3(wall_point.x,top_y,wall_point.z),direction)
		var native_kind:=_native_kind(rise,depth)
		if native_kind.is_empty():return _reject("",false)
		# Never turn a tall close wall into a promised climb. Near humanoid
		# height, use real projected arm reach and a swept grounded path.
		var nominal:=1.10 if native_kind=="vault" else (1.0 if native_kind=="mantle" else 2.0)
		if close_wall and rise>1.82:return _reject("",false)
		if close_wall or (absf(rise-nominal)>.15 and rise<1.80):
			if not _ground_lip_reachable(start,Vector3(wall_point.x,top_y,wall_point.z),direction):return _reject("",false)
		if _begin_native_path(start,wall_point,top_y,direction,native_kind,depth,false):return true
		if native_kind=="vault" and depth>=.55 and rise<=1.35:
			return _begin_native_path(start,wall_point,top_y,direction,"mantle",depth,false)
		return false
	var apex_y := top_y + (0.12 if rise<=MEDIUM_LEDGE else .10)
	# The tall-climb body leans into the lip, so keep its animated torso
	# and shoes clear of the vertical face during reach/pull-up. When
	# pressed directly against the wall, permit a small checked retreat.
	var extra_clearance := 0.10 if rise > MEDIUM_LEDGE else 0.0
	var approach_room := clampf(front_distance - RADIUS - 0.085 - extra_clearance, -.03 if front_distance<RADIUS+.04 else 0.0, 0.62)
	var near_wall := start + direction * approach_room
	var rise_point := Vector3(near_wall.x, apex_y, near_wall.z)
	var points: Array[Vector3] = []
	var times: Array[float] = []
	var kind := "mantle"
	# Vault when the obstacle is low and a lower, fully supported exit exists.
	if rise <= LOW_LEDGE:
		for d in [1.22,0.97,1.48,1.76,2.08,2.42]:
			var landing_xz := wall_point + direction * float(d)
			var ground_hit := _ray(landing_xz + Vector3.UP*(MAX_LEDGE+0.4), landing_xz + Vector3.DOWN*0.72)
			if ground_hit.is_empty() or ground_hit.normal.y<0.72:
				continue
			var land_y:float = ground_hit.position.y
			if land_y > start.y + 0.18 or land_y < start.y - 0.55:
				continue
			if not _footing(landing_xz,direction,land_y):
				continue
			var landing := _landing_at(landing_xz,land_y)
			var quick_apex := top_y+clampf(.045+rise*.04,.055,.085)
			# Keep the glide moving over the actual top, unlike an isolated
			# upward jump. Begin descending only after the rear edge clears
			# the full capsule and visual trailing foot.
			var cross_end:=landing-direction*.22
			var across := Vector3(cross_end.x,quick_apex,cross_end.z)
			# Advance throughout the quick vault rather than stop against
			# the wall, climb vertically and resume. The low capsule
			# clears before crossing the face; both alternative paths are
			# fully checked. No hand plant is forced by the controller.
			var rise_xz:=near_wall+direction*.06
			var quick_rise := Vector3(rise_xz.x,quick_apex,rise_xz.z)
			var gather_xz:=start.lerp(near_wall,.58)
			var plant := Vector3(gather_xz.x,start.y+clampf(rise*.16,.055,.11),gather_xz.z)
			var candidate:Array[Vector3] = [start,plant,quick_rise,across,landing]
			if not _path_clear(candidate):
				# Narrow far-side clearance may require keeping the whole
				# capsule raised until fully beyond the obstacle.
				across=Vector3(landing.x,quick_apex,landing.z)
				candidate=[start,plant,quick_rise,across,landing]
			if not _path_clear(candidate):
				quick_rise = Vector3(near_wall.x,quick_apex,near_wall.z)
				plant = Vector3(near_wall.x,start.y+0.065,near_wall.z)
				candidate = [start,plant,quick_rise,across,landing]
			if _path_clear(candidate):
				kind = "vault"
				points = candidate
				times = [0.0,0.18,0.36,0.76,1.0]
				if approach_room<.16 and Vector2(velocity.x,velocity.z).length()>1.5:
					# Already close at running speed: redirect into lift at
					# once instead of a near-stationary gather in front of wall.
					var quick:Array[Vector3]=[start,quick_rise,across,landing]
					if _path_clear(quick):
						points=quick
						times=[0.0,.34,.76,1.0]
				break
	# Mantle/high-climb needs a real surface with room for both feet and the
	# entire capsule. Try multiple landing depths (not just one precarious lip).
	if points.is_empty():
		var moving_exit:=_move.length()>.20 and (Basis(Vector3.UP,yaw)*Vector3(_move.x,0,_move.y)).normalized().dot(direction)>.4
		var deck_depths:Array=[.66,.88,1.12,.49] if moving_exit else [.49,.66,.88,1.12]
		for d in deck_depths:
			var destination := wall_point + direction*float(d)
			if not _footing(destination,direction,top_y):
				continue
			var top_destination := _landing_at(destination,top_y)
			var above_xz:=top_destination-direction*minf(.20,maxf(0.0,float(d)-.42)) if moving_exit else top_destination
			var above_top := Vector3(above_xz.x,apex_y,above_xz.z)
			var candidate:Array[Vector3]
			if rise > MEDIUM_LEDGE:
				# Jump to reach, momentarily hang, pull up, traverse the lip, settle.
				var grab_y := start.y + clampf(rise-1.57,0.48,1.0)
				var grab := Vector3(near_wall.x,grab_y,near_wall.z)
				var pull := Vector3(near_wall.x,top_y-clampf(rise*.43,.82,1.08),near_wall.z)
				var clear_xz:=near_wall+direction*clampf(front_distance-approach_room-RADIUS-.045,0.0,.07)
				var clear_point:=Vector3(clear_xz.x,apex_y,clear_xz.z)
				candidate = [start,grab,pull,clear_point,above_top,top_destination]
				if not _path_clear(candidate):
					var retreat:=direction*minf(0.0,front_distance-(RADIUS+.045))
					var safe_near:=start+retreat
					grab=Vector3(safe_near.x,grab_y,safe_near.z)
					pull=Vector3(safe_near.x,top_y-clampf(rise*.43,.82,1.08),safe_near.z)
					clear_point=Vector3(safe_near.x,apex_y,safe_near.z)
					candidate=[start,grab,pull,clear_point,above_top,top_destination]
			else:
				# Approach and plant before lifting the whole capsule. The old
				# direct rise left the lip over a metre below the shoulders by
				# the time the hands could plant. A real near-wall waypoint
				# retains a reachable ledge while the pose loads the arms.
				var fast_near:=approach_room<.20 and Vector2(velocity.x,velocity.z).length()>2.2
				var plant := Vector3(near_wall.x,start.y+(.18 if fast_near else .08),near_wall.z)
				candidate = [start,plant,rise_point,above_top,top_destination]
			if not _path_clear(candidate):
				continue
			points = candidate
			if rise > MEDIUM_LEDGE:
				kind = "climb"
				times = [0.0,0.28,0.50,0.70,0.90,1.0]
			else:
				kind = "mantle"
				times = [0.0,.10 if approach_room<.20 and Vector2(velocity.x,velocity.z).length()>2.2 else .20,.62,.89,1.0]
			break
	if points.is_empty():
		return _reject("blocked path or narrow landing")
	_parkour_duration = clampf(.52+rise*.26,.66,.82) if kind=="vault" else (clampf(.82+rise*.34,1.12,1.40) if kind=="mantle" else clampf(1.10+rise*.29,1.60,1.89))
	var incoming:=Vector3(velocity.x,0,velocity.z)
	_parkour_entry_speed=incoming.length()
	_parkour_airborne=false
	_parkour_depth=_measure_top_depth(Vector3(wall_point.x,top_y,wall_point.z),direction)
	var forward_speed:=maxf(0.0,incoming.dot(direction))
	var launch_momentum:=incoming+Vector3.UP*minf(4.0,forward_speed*.58)
	_parkour_start_tangent=_safe_endpoint_tangent(launch_momentum,points[1]-points[0],times[1]-times[0],_parkour_duration)
	_parkour_end_tangent=Vector3.ZERO
	if kind=="vault" or (_move.length()>.20 and (Basis(Vector3.UP,yaw)*Vector3(_move.x,0,_move.y)).normalized().dot(direction)>.4):
		var exit_speed:=clampf(maxf(incoming.length()*.65,_analog_speed(_move.length())*.55),.65,2.8)
		_parkour_end_tangent=_safe_endpoint_tangent(direction*exit_speed,points[-1]-points[-2],times[-1]-times[-2],_parkour_duration)
	_parkour_smooth=_curve_clear(points,times,_parkour_start_tangent,_parkour_end_tangent)
	if not _parkour_smooth:
		_parkour_start_tangent=Vector3.ZERO
		_parkour_smooth=_curve_clear(points,times,_parkour_start_tangent,_parkour_end_tangent)
	if not _parkour_smooth:
		_parkour_end_tangent=Vector3.ZERO
		_parkour_smooth=_curve_clear(points,times)
	_parkour_points = points
	_parkour_times = times
	_parkour_kind = kind
	_parkour_elapsed = 0.0
	parkour_progress = 0.0
	_parkour_height = rise
	_parkour_contact_world = Vector3(wall_point.x,top_y,wall_point.z)
	_parkour_facing = direction
	_last_path_position = start
	_jump_active=false
	grounded = false
	attack_phase = 0.0
	_attack_remaining = 0.0
	last_parkour_reason = ""
	_coyote = 0.0
	_jump_buffer = 0.0
	_set_action(kind)
	return true

func _advance_parkour(delta: float) -> void:
	_parkour_elapsed = minf(_parkour_duration,_parkour_elapsed+delta)
	var t := _parkour_elapsed / maxf(_parkour_duration,0.001)
	parkour_progress = clampf(t,0.0,1.0)
	var desired := _path_position(_parkour_points,_parkour_times,t,_parkour_smooth,_parkour_start_tangent,_parkour_end_tangent)
	var motion := desired - global_position
	rotation.y = rotate_toward(rotation.y,atan2(-_parkour_facing.x,-_parkour_facing.z),deg_to_rad(720.0)*delta)
	var collision := move_and_collide(motion,false,0.002,false)
	velocity = (global_position-_last_path_position)/maxf(delta,0.0001)
	_visual_velocity = velocity
	_last_path_position = global_position
	if collision != null and global_position.distance_to(desired)>0.025:
		if _parkour_airborne and bool(_air_grip.get("caught",false)):_fall_apex=global_position.y;_landing_variant="normal"
		if _air_grip.get("caught",false) and is_instance_valid(_air_grip.get("face_owner")):
			_release_face={"point":_air_grip.point,"into":_air_grip.into,"owner":_air_grip.face_owner}
		_air_grip={};_ground_plant.clear();_grip_retry_delay=.22
		# Revalidate dynamically if geometry streams in or moves mid-action.
		_parkour_points.clear()
		_parkour_times.clear()
		_parkour_kind = ""
		_native_anchor_kind=""
		parkour_progress = 0.0
		velocity=velocity.slide(collision.get_normal())
		_visual_velocity=velocity
		_set_action("fall")
		_reject("interrupted by obstacle")
		return
	if t>=1.0:
		_air_grip={};_ground_plant.clear()
		var exit_motion:=Vector3(_parkour_end_tangent.x,0,_parkour_end_tangent.z)/maxf(_parkour_duration,.001) if _parkour_end_tangent.length_squared()>.001 else Vector3.ZERO
		_jump_kind="stand"
		_jump_impact=minf(0.0,velocity.y)
		_jump_takeoff_speed=exit_motion.length()
		_parkour_points.clear()
		_parkour_times.clear()
		_parkour_kind = ""
		_native_anchor_kind=""
		parkour_progress = 0.0
		velocity = exit_motion+Vector3.DOWN*.5
		_post_parkour_grace = 0.13
		_land_remaining = 0.18
		_set_action("land")

func _walk_offset(basis_y: Basis, elevation: float) -> Vector3:
	return basis_y * Vector3(_camera_shoulder,sin(elevation)*_camera_distance,cos(elevation)*_camera_distance)

func walk_camera_pose(pivot: Vector3, heading: float, elevation: float) -> Transform3D:
	var basis_y := Basis(Vector3.UP,heading)
	var offset := _walk_offset(basis_y,elevation)
	var aim := basis_y.x * (_camera_shoulder*0.88)
	return Transform3D(Basis.looking_at(aim-offset),pivot+offset)

func _update_camera(delta: float, instant: bool = false) -> void:
	if not is_instance_valid(camera) or not is_inside_tree():
		return
	var actual_pivot := global_position + Vector3.UP * CAMERA_HEIGHT
	if instant:
		# Camera-angle changes may happen during play; only reset the stair
		# reference on initial placement/respawn, not after a touch look.
		if not _camera_initialized:
			_terrain_presentation.reset(global_position.y)
	else:
		_terrain_presentation.advance(global_position.y,delta,grounded,_terrain_step_near or _step_recent>0.0,not _parkour_points.is_empty(),Vector2(_visual_velocity.x,_visual_velocity.z).length())
	if is_instance_valid(rig):
		var presentation_y:float=_terrain_presentation.offset()
		# The palm/back adopt the true impact plane. A stair/camera smoothing
		# offset from the preceding free fall must not sink them into it.
		if grounded and _landing_variant in ["brace","roll"] and ("_landing_visual" in rig and bool(rig.get("_landing_visual"))):presentation_y=maxf(presentation_y,0.)
		rig.position.y=presentation_y
	var view_y:float=_terrain_presentation.y+CAMERA_HEIGHT
	if instant or not _camera_initialized:
		_camera_pivot_y=view_y
		_camera_initialized=true
	else:
		# No hard envelope clamp: it defeated smoothing at every 25cm riser.
		# Stair reference already has a continuous velocity; regular jumps
		# and traversal retain a gently damped follow camera.
		var rate:=38.0 if _terrain_presentation.smoothing() else (17.0 if _parkour_points.is_empty() else 13.0)
		_camera_pivot_y=lerpf(_camera_pivot_y,view_y,1.0-exp(-rate*delta))
	if not camera_control_enabled:
		return
	var pivot := Vector3(actual_pivot.x,_camera_pivot_y,actual_pivot.z)
	var basis_y := Basis(Vector3.UP,yaw)
	# Preserve the standing actor's screen height with the shared vertical lens.
	var target_distance := (2.8 if _aim else 4.15) * tan(deg_to_rad(32.5)) / tan(deg_to_rad(camera_base_fov * 0.5))
	# A narrow actual opening can occlude the rear camera only after the
	# player has crossed it, causing a sudden full-arm retraction. Shorten
	# progressively after a witnessed physical push and only within that
	# prefab's aperture; the same collision sphere cast remains authoritative.
	var door_camera_region := false
	var door_camera := false
	if not instant and not _aim and is_instance_valid(_door_camera_root) and _parkour_points.is_empty() and not _air_hanging:
		var local := _door_camera_root.to_local(global_position)
		var half_width := 0.5 * float(_door_camera_root.get_meta("opening_width", 0.0))
		door_camera_region = absf(local.x) <= half_width + .50 and absf(local.z) <= 1.45 and local.y < 1.45
		if door_camera_region:
			# Do not grow the arm through an opening that is still closing.
			# A real accepted leaf, not a proximity trigger, owns this brief
			# local presentation until the actor leaves or the leaf closes.
			var moving_leaf := is_instance_valid(_door_camera_leaf) and _door_camera_leaf.has_method("is_closed") and not bool(_door_camera_leaf.call("is_closed"))
			door_camera = _door_camera_left > 0.0 or moving_leaf
		else:
			_door_camera_root=null;_door_camera_leaf=null;_door_camera_left=0.
	if door_camera:
		_camera_distance = move_toward(_camera_distance, minf(1.75, target_distance), 7.0*delta)
	else:
		_camera_distance = target_distance if instant else lerpf(_camera_distance,target_distance,1.0-exp(-10.0*delta))
	var target_shoulder := 0.48 if _aim else 0.25
	_camera_shoulder = target_shoulder if instant else lerpf(_camera_shoulder,target_shoulder,1.0-exp(-12.0*delta))
	var target_fov := camera_base_fov + (-8.0 if _aim else 4.0*clampf((Vector2(_visual_velocity.x,_visual_velocity.z).length()-3.0)/3.2,0.0,1.0))
	camera.fov = target_fov if instant else lerpf(camera.fov,target_fov,1.0-exp(-7.0*delta))
	var offset := _walk_offset(basis_y,pitch)
	# Query one coherent sphere-cast arm along the smoothed view pivot.
	# A pivot can lag the collision capsule briefly; if this puts the
	# sphere inside geometry (ceiling, wall, edge), fall back to the
	# validated physical reference. Arm shortening is collision-safe;
	# extending is damped and never overridden by an unsmoothed endpoint.
	var space:=get_world_3d().direct_space_state
	_camera_query.motion=Vector3.ZERO
	_camera_query.transform=Transform3D(Basis.IDENTITY,pivot)
	if absf(pivot.y-actual_pivot.y)>.07 and not space.intersect_shape(_camera_query,1).is_empty():
		pivot=actual_pivot
		_camera_query.transform=Transform3D(Basis.IDENTITY,pivot)
	_camera_query.motion=offset
	var fractions:=space.cast_motion(_camera_query)
	var available:=offset.length()
	if fractions.size()>=1 and fractions[0]<0.999:
		available=maxf(0.02,available*fractions[0]-.025)
	var retract:=fractions.size()>=1 and fractions[0]<0.999 and available<_camera_offset-.03
	if instant or available<_camera_offset:
		_camera_offset=available
	else:
		var extension := lerpf(_camera_offset,available,1.0-exp(-8.0*delta))
		if door_camera_region:extension=minf(extension,_camera_offset+3.5*delta)
		_camera_offset=minf(available,extension)
	camera.global_position=pivot+offset.normalized()*_camera_offset
	# Scale the shoulder target with the collision arm to avoid looking
	# sideways into the character when a wall forces the lens inward.
	var arm_ratio := minf(1.0, _camera_offset / maxf(offset.length(), .01))
	var aim_at := pivot+basis_y*Vector3(_camera_shoulder*0.88*arm_ratio,0.0,0.0)
	if camera.global_position.distance_squared_to(aim_at)>0.00001:
		camera.look_at(aim_at,Vector3.UP)
	if instant or retract:camera.reset_physics_interpolation()

func _start_mock_action() -> void:
	_attack_duration = [0.38, 0.34, 0.44, 0.58][weapon_mode]
	_attack_remaining = _attack_duration
	attack_phase = 0.01
	attack_started.emit(weapon_mode)
	if weapon_mode==0:return # fictional unarmed action, pose only
	# One generic target selection event for both fictional ranged props. No
	# projectile path, ammunition, physical parameters or real weapon models.
	var origin := camera.global_position
	var end := origin - camera.global_basis.z * 36.0
	if weapon_mode == 3:
		origin = global_position + Vector3.UP * 1.0
		end = origin - global_basis.z * 1.65
	var selection := _ray(origin, end, WORLD_MASK | TARGET_MASK)
	if not selection.is_empty():
		var target := selection.collider as Node
		if is_instance_valid(target) and target.is_in_group("test_target"):
			test_hit.emit(weapon_mode, target)
			if target.has_method("on_test_hit"):
				target.call("on_test_hit", weapon_mode)

## Respawn only at a checked empty location. The caller owns ensuring ground
## exists in the current streamed cell; small upward offsets avoid floor contact.
func reset_to(spawn_pos: Vector3) -> bool:
	_fall_apex=-INF;_roll_elapsed=-1.;_last_drop=0.;_landing_variant="normal";_walking_latched=false
	_impact_elapsed=-1.;_impact_duration=0.;_impact_heading=Vector3.ZERO;_impact_entry_speed=0.
	_view_action_time = 0.0
	if not is_inside_tree() or not is_instance_valid(body_shape):
		return false
	var valid := false
	var target := spawn_pos
	for h in [0.04, 0.20, 0.45, 0.70, 1.0]:
		target = spawn_pos + Vector3.UP * float(h)
		if _free_at(target):
			valid = true
			break
	if not valid:
		return false
	clear_controls()
	_door_camera_root=null;_door_camera_leaf=null;_door_camera_left=0.0
	_parkour_points.clear()
	_parkour_times.clear()
	_parkour_kind = ""
	_native_anchor_kind=""
	_visual_wall_ttl=0.0
	_release_face={};_air_grip={};_air_wall_pose={};_air_hanging=false;_grip_retry_delay=0.;_hang_release_delay=0.;_hang_retry_queued=false
	_native_entry_phase=0.0
	_native_entry_setback=0.0
	_native_height_adapted=false
	_native_entry_floor_offset=0.0
	_native_floor_blend_from=0.0
	_native_floor_blend_to=1.0
	_native_exit_shift=Vector3.ZERO
	_ground_plant.clear()
	_parkour_elapsed = 0.0
	_parkour_start_tangent=Vector3.ZERO
	_parkour_end_tangent=Vector3.ZERO
	_parkour_airborne=false
	_parkour_entry_speed=0.0
	_parkour_depth=0.0
	_jump_active=false
	_jump_elapsed=0.0
	_jump_takeoff_speed=0.0
	_jump_impact=0.0
	_jump_kind="stand"
	parkour_progress = 0.0
	_post_parkour_grace = 0.0
	_step_recent = 0.0
	_step_hold_y = -INF
	_terrain_step_near=false
	_terrain_probe_delay=0.0
	_terrain_visual_lead=0.0
	_terrain_near_hold=0.0
	_terrain_slope_hold=0.0
	_terrain_speed_mix=0.0
	_terrain_grade=0.0
	_sampled_terrain_grade=0.0
	_jump_context = "JUMP"
	_context_delay = 0.0
	_coyote = 0.0
	_land_remaining = 0.0
	_attack_remaining = 0.0
	attack_phase = 0.0
	_wanted_weapon = weapon_mode
	last_parkour_reason = ""
	velocity = Vector3.ZERO
	_visual_velocity = Vector3.ZERO
	grounded = false
	global_position = target
	_terrain_presentation.reset(global_position.y)
	if is_instance_valid(rig):rig.position.y=0.0
	rotation.y = 0.0
	_set_action("idle")
	set_camera_angles(0.0, 0.28)
	reset_physics_interpolation()
	return true

func get_status() -> Dictionary:
	return {
		"action": action,
		"grounded": grounded,
		"speed": Vector2(_visual_velocity.x, _visual_velocity.z).length(),
		"vertical_speed": velocity.y,
		"weapon": weapon_mode,
		"weapon_mode": weapon_mode,
		"sprint": not _aim and is_analog_sprint(_move.length()),
		"step_up_count": _step_up_count,
		"step_down_count": _step_down_count,
		"step_delta": _last_ground_step_delta,
		"terrain_grade":_terrain_grade,
		"aim": _aim,
		"attack_phase": attack_phase,
		"parkour_active": _air_hanging or not _parkour_points.is_empty(),
		"ledge_hanging":_air_hanging,
		"parkour_reason": last_parkour_reason,
		"jump_context": _jump_context,
		"parkour_progress": parkour_progress,
		"parkour_height": _parkour_height if not _parkour_points.is_empty() else 0.0,
		"parkour_smooth": _parkour_smooth,
		"parkour_airborne":_parkour_airborne if _air_hanging or not _parkour_points.is_empty() else false,
		"parkour_depth":_parkour_depth if not _parkour_points.is_empty() else 0.0,
		"jump_kind":_jump_kind,
		"jump_progress":clampf(_jump_elapsed/maxf(_jump_flight,.001),0.0,1.0) if _jump_active else (1.0 if action=="land" else 0.0),
		"jump_takeoff_speed":_jump_takeoff_speed,
		"camera_distance": _camera_offset,
		"camera_yaw": yaw,
		"camera_pitch": pitch
	}
