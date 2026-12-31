extends RefCounted

enum { CLOSE, DISTANT, HOOD, CABIN }
const DRIVER_EYE := Vector3(-0.355, 1.255, 0.46)
var model_scale := Vector3.ONE
const OFFROAD_BONNET := Vector3(0, 2.02, -1.30)
var eye := DRIVER_EYE
var tall := false
const BONNET := Vector3(0, 1.24, -1.15)
const HEAD_LIMIT := Vector3(0.034, 0.022, 0.038)
const HEAD_RATE := Vector3(12.0, 26.0, 12.0)
const ZOOM_LIMIT := [5.0, 4.0, 2.4, 1.6]
const FILTER_STEP := 1.0 / 120.0

var yaw := 0.0
var height := 0.0
var pitch := 0.0
var turn := 0.0
var surge := 0.0
var previous_speed := 0.0
var clearance := 1.0
var sweep := PhysicsShapeQueryParameters3D.new()
var glass: StandardMaterial3D
var tint: Color
var _last_velocity := Vector3.ZERO
var _head := Vector3.ZERO
var _head_speed := Vector3.ZERO
var _acceleration := Vector3.ZERO
var _lean := 0.0
var _mode := -1
var rc12 := false
# Only a sustained selected reverse gear can turn a chase view. A handbrake
# spin or downhill rollback never flips it. Manual gestures own the look.
var reverse_gear := false
var manual_look := false
var _reverse_time := 0.0
var _forward_time := 0.0
var _reverse := false
var _reverse_angle := 0.0
var _reverse_rate := 0.0
var _chase_length := 6.55
var _look_lead := 0.0
# Rear-first chase. Follow the car's interpolated heading rather than the
# instantaneous direction of its tires; drift and turn-in never choose a new
# camera target on the far side of the vehicle.
var _heading := 0.0
var _steer_lag := 0.0
var _turn_activity:=0.0
var _chase_grade:=0.0
var _aim_bias:=0.0

var _orbit_return_rate:=Vector2.ZERO

func recenter_orbit(orbit:Vector2,dt:float,enabled:bool)->Vector2:
	if not enabled or dt<=0.0 or dt>.2:
		_orbit_return_rate=Vector2.ZERO
		return orbit
	var result:=orbit
	for i in 2:
		var gap:=angle_difference(orbit[i],0.0) if i==0 else -orbit[i]
		var accel:=7.5 if i==0 else 6.0
		var limit:=1.65 if i==0 else 1.15
		var target:=signf(gap)*minf(limit,minf(sqrt(2.*accel*absf(gap)),absf(gap)*4.2))
		_orbit_return_rate[i]=move_toward(_orbit_return_rate[i],target,accel*dt)
		var step:=_orbit_return_rate[i]*dt
		if absf(step)>=absf(gap) or absf(gap)<.0001:
			result[i]=0.0
			_orbit_return_rate[i]=0.0
		else:
			result[i]+=step
	if result.x!=0.0:result.x=wrapf(result.x,-PI,PI)
	return result

func can_blend_to(mode:int)->bool:
	return _mode in [CLOSE,DISTANT] and mode in [CLOSE,DISTANT]


func _direction_change(forward: float, dt: float, snap: bool, motion: float) -> void:
	if snap or motion <= 0.0:
		_reverse_time=0.;_forward_time=0.;_reverse=false;_reverse_angle=0.;_reverse_rate=0.
		return
	if manual_look:
		_reverse_time=0.;_forward_time=0.;_reverse_rate=0.
		return
	_reverse_time = _reverse_time + dt if reverse_gear and forward < -1.65 else 0.
	_forward_time = _forward_time + dt if not reverse_gear and forward > -0.15 else 0.
	if _reverse_time >= 0.42:_reverse = true
	elif _forward_time >= 0.24:_reverse = false
	var target := PI if _reverse else 0.0
	# Bounded rate and acceleration: no single-frame 180-degree switch at R/D.
	var gap := target-_reverse_angle
	var speed := minf(1.95, sqrt(2.0*5.2*absf(gap)))
	_reverse_rate=move_toward(_reverse_rate,signf(gap)*speed,5.2*dt)
	var step := _reverse_rate*dt
	if signf(step)==signf(gap) and absf(step)>=absf(gap):
		_reverse_angle=target;_reverse_rate=0.
	else:_reverse_angle=clampf(_reverse_angle+step,0.,PI)

func _effective_bonnet() -> Vector3:
	return OFFROAD_BONNET * model_scale if tall else BONNET

func _init() -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = 0.23
	sweep.shape = sphere
	sweep.collision_mask = 1

func bind_glass(shell: MeshInstance3D) -> void:
	if not shell:
		return
	for i in shell.mesh.get_surface_count():
		if shell.mesh.surface_get_material(i).resource_name in ["Sport_Automotive_Glass","HD_M_Clear_automotive_glass"]:
			# VehicleView already duplicates this material for each vehicle.
			glass = shell.get_surface_override_material(i)
			if glass:
				tint = glass.albedo_color
			return

func set_cabin(active: bool) -> void:
	if glass:
		glass.albedo_color = Color(tint, 0.14) if active else tint

func _update_load(basis: Basis, velocity: Vector3, dt: float, reset: bool) -> void:
	var delta_v := velocity - _last_velocity
	_last_velocity = velocity
	if reset:
		_acceleration = Vector3.ZERO
		surge = 0.0
		_lean = 0.0
		_head = Vector3.ZERO
		_head_speed = Vector3.ZERO
		return
	# At 120 FPS the same 60 Hz velocity arrives twice. Filter the impulse
	# before limiting the response, or half the acceleration gets discarded.
	var sample_time := maxf(dt, 1.0 / Engine.physics_ticks_per_second)
	var limit := Vector3(10, 60, 10) * sample_time
	var input := (basis.transposed() * delta_v).clamp(-limit, limit) / dt
	var steps := ceili(dt / FILTER_STEP)
	var step := dt / steps
	var blend := 1.0 - exp(-36.0 * step)
	var ease := 1.0 - exp(-8.0 * step)
	for i in steps:
		_acceleration = _acceleration.lerp(input, blend)
		var load_z := -_acceleration.z / 10.0
		surge = clampf(load_z, -1.0, 1.0)
		_lean = clampf(lerpf(_lean, load_z, ease), -1.0, 1.0)
		if _mode == CABIN:
			_update_head(step)

func _update_head(dt: float) -> void:
	var target := -_acceleration * Vector3(0.0032, 0.0013, 0.0036)
	target.y = clampf(target.y, -HEAD_LIMIT.y, HEAD_LIMIT.y)
	# Exact critically damped spring. Vertical chassis impulses settle faster
	# than the driver's lean, with no synthetic shake on smooth roads.
	var plane := exp(-HEAD_RATE.x * dt)
	var decay := Vector3(plane, exp(-HEAD_RATE.y * dt), plane)
	var offset := _head - target
	var impulse := (_head_speed + HEAD_RATE * offset) * dt
	_head = (target + (offset + impulse) * decay).clamp(-HEAD_LIMIT, HEAD_LIMIT)
	_head_speed = (_head_speed - HEAD_RATE * impulse) * decay

func update(camera: Camera3D, arm: Node3D, pose: Transform3D, velocity: Vector3,
		yaw_rate: float, mode: int, drift: bool, orbit: Vector2, base_fov: float,
		motion: float, dt: float, snap: bool) -> void:
	motion = clampf(motion, 0.0, 1.0)
	var chase_switch := rc12 and _mode in [CLOSE,DISTANT] and mode in [CLOSE,DISTANT]
	snap = snap or (mode != _mode and not chase_switch) or dt <= 0.0 or dt > 0.2
	_mode = mode
	var back := pose.basis.z
	var heading := atan2(back.x, back.z)
	var speed := Vector2(velocity.x, velocity.z).length()
	var blend := 1.0 if snap else 1.0 - exp(-6.0 * dt)
	_update_load(pose.basis, velocity, dt, snap or motion == 0.0)
	var sampled_speed := speed if snap else (previous_speed + speed) * 0.5
	previous_speed = speed
	turn = lerpf(turn, clampf(yaw_rate, -1.2, 1.2) * smoothstep(1.0, 9.0, speed), blend)
	var mounted := mode >= HOOD
	# Speed changes the lens gradually. Throttle and brakes affect posture
	# only, so a gear shift never pumps the field of view.
	var zoom := sampled_speed / sqrt(32.0 * 32.0 + sampled_speed * sampled_speed)
	var fov: float = base_fov + (12.0 if mounted else 0.0) + ZOOM_LIMIT[mode] * zoom * motion
	camera.fov = lerpf(camera.fov, fov, 1.0 if snap or motion == 0.0 else 1.0 - exp(-3.2 * dt))
	var slope := -asin(clampf(back.y, -1.0, 1.0))
	pitch = lerpf(pitch, slope, 1.0 if snap else 1.0 - exp(-10.0 * dt))
	if mode == CABIN:
		var head := _head * motion
		var bank := clampf(atan2(pose.basis.x.y, pose.basis.y.y), -0.15, 0.15)
		arm.global_position = pose * (eye + head)
		arm.rotation = Vector3(pitch - 0.10 - orbit.y + head.z * 0.48 + head.y * 0.30,
			heading + orbit.x + turn * 0.05 * motion, bank * 0.25 * motion - head.x * 0.55)
		return
	if mode == HOOD:
		arm.global_position = pose * _effective_bonnet()
		arm.rotation = Vector3(pitch - 0.10 - orbit.y + _lean * 0.010 * motion,
			heading + orbit.x + turn * 0.05 * motion, 0.0)
		return

	var forward := velocity.dot(-back)
	if not rc12:
		var slip := angle_difference(heading, atan2(-velocity.x, -velocity.z))
		var slide := clampf(slip, -0.85, 0.85) * smoothstep(0.0, 6.0, forward)
		var target := heading + slide * (0.62 if drift else 0.40) * motion
		yaw = target if snap or motion == 0.0 else lerp_angle(yaw, target, 1.0 - exp(-9.0 * dt))
		var y := pose.origin.y
		height = lerpf(height, y, 1.0 if snap else 1.0 - exp(-13.0 * dt))
		height = clampf(height, y - 0.30, y + 0.30)
		var focus := Vector3(pose.origin.x, height + (1.22 * model_scale.y if tall else 0.62), pose.origin.z)
		var tilt := -0.30 - orbit.y + motion * (clampf(pitch, -0.2, 0.2) * 0.35 + _lean * 0.010)
		var direction := Basis.from_euler(Vector3(tilt, yaw + orbit.x, 0)).z
		var distance := (8.1 if mode == DISTANT else 6.55) + _lean * motion * 0.12
		if tall: distance += 1.65 * model_scale.z
		# Sweep from above the roof so even a wall immediately behind the car cannot
		# push the lens inside the shell. Retract immediately and ease back out.
		sweep.transform = Transform3D(Basis.IDENTITY, pose.origin + Vector3.UP * (3.0 * model_scale.y if tall else 1.90))
		sweep.motion = focus + direction * distance - sweep.transform.origin
		var safe := arm.get_world_3d().direct_space_state.cast_motion(sweep)[0]
		clearance = safe if snap or safe < clearance else lerpf(clearance, safe, blend)
		arm.global_position = sweep.transform.origin + sweep.motion * clearance
		arm.rotation = Vector3(tilt, yaw + orbit.x + turn * 0.064 * motion, 0)

		return
	_direction_change(forward,dt,snap,motion)
	# A compact rear-quarter view with a short, bounded drag behind yaw.
	# During a large slide preserve the rear-oriented car composition. A
	# slight, smooth drift cue is enough; never latch to world travel or
	# anticipate a corner by integrating yaw-rate as a second target.
	# Interpolated chassis heading avoids the 60 Hz step in raw yaw velocity.
	var planar_back:=Vector2(back.x,back.z)
	if planar_back.length_squared()<.04 and not snap:
		heading=_heading
	# Use the actual interpolated heading change; higher lag under an intentional
	# curve and a quicker settle on a straight. No velocity direction takeover.
	var delta_heading:=angle_difference(_heading,heading)
	_heading=heading
	var yaw_sample:=absf(delta_heading)/maxf(dt,.001)
	var turning:=smoothstep(.055,.48,yaw_sample)
	_turn_activity=turning if snap else lerpf(_turn_activity,turning,1.-exp(-5.4*dt))
	var direction_error:=0.0
	if speed>2.0 and forward>0.8:
		direction_error=angle_difference(heading,atan2(-velocity.x,-velocity.z))
	var slide_target:=clampf(direction_error,-.65,.65)*.12*smoothstep(2.0,9.0,speed)*motion
	# Only the small composition cue is filtered on velocity. The chassis
	# yaw has one exponential follow stage with an inertial trailing angle.
	_steer_lag=slide_target if snap else lerpf(_steer_lag,slide_target,1.-exp(-5.*dt))
	if snap or motion==0.0:
		yaw=heading
	else:
		var tau:=lerpf(0.125,0.22,_turn_activity)*lerpf(0.85,1.0,smoothstep(0.7,8.0,speed))*motion
		# In a very fast spin keep camera catch-up comparable to the proven RC6
		# rate bound; do not make a faster sideways spin into a wide orbit.
		tau=lerpf(tau,.175*motion,smoothstep(1.6,3.8,yaw_sample))
		var decay:=exp(-dt/maxf(tau,.001))
		# Integrate the moving heading over this sample. For a constant-radius
		# turn the lag converges to yaw_rate*tau independently of display FPS.
		var old_error:=angle_difference(_heading-delta_heading,yaw)
		var residual:=old_error*decay-_steer_lag*decay+_steer_lag
		var yaw_per_s:=delta_heading/dt
		residual-=yaw_per_s*tau*(1.-decay)
		# Aim for a rear-quarter view, without a sudden target-mode flip.
		var rear_bound:=lerpf(.28,.65,smoothstep(1.0,10.0,speed))*motion
		var goal:=heading+clampf(residual,-rear_bound,rear_bound)
		# A spin can exceed the camera's comfortable angular speed. Let the
		# camera briefly trail further instead of snapping to the bound;
		# recover through the same filter once the chassis settles.
		var step:=angle_difference(yaw,goal)
		yaw=wrapf(yaw+clampf(step,-2.62*dt,2.62*dt),-PI,PI)
	var y:=pose.origin.y
	var vertical_rate:=lerpf(8.0,12.0,smoothstep(.15,.43,absf(y-height)))
	height=lerpf(height,y,1.0 if snap else 1.0-exp(-vertical_rate*dt))
	height=clampf(height,y-0.3,y+0.3)
	var focus:=Vector3(pose.origin.x,height+(1.22*model_scale.y if tall else .62),pose.origin.z)
	var speed_mix:=smoothstep(2.0,28.0,speed)
	var look_heading:=yaw+orbit.x+_reverse_angle
	# Keep the focus offset aligned with the actual viewing axis rather than
	# making the car drift sideways on screen as world velocity changes.
	# Low urban speeds need a useful amount of road ahead, not only a
	# speed-dependent near-zero correction. Fade slowly, and constrain the
	# small directional cue to the chassis axis (never raw slip).
	var lead:=.82*smoothstep(.7,9.5,speed)*motion if not manual_look else 0.0
	_look_lead=lead if snap or motion==0. else lerpf(_look_lead,lead,1.0-exp(-3.2*dt))
	# A small road-facing cue may ease the lens independently of the boom.
	# Filter this separate optical angle as well: turning the chassis sharply
	# must not inject a sudden extra rotation into the camera.
	var bias_target:=0.0
	if not manual_look and not reverse_gear and not _reverse and absf(_reverse_angle)<.04:
		var err:=angle_difference(look_heading,heading+_reverse_angle)
		bias_target=clampf(err*.45,-.18,.18)*(1.-smoothstep(.6,1.2,yaw_sample))*motion
	_aim_bias=bias_target if snap or motion==0.0 else lerpf(_aim_bias,bias_target,1.-exp(-4.2*dt))
	var aim_yaw:=look_heading+_aim_bias
	var aim_point:=focus-Vector3(sin(aim_yaw),0.,cos(aim_yaw))*_look_lead
	_chase_grade=pitch if snap else lerpf(_chase_grade,pitch,1.-exp(-4.2*dt))
	var tilt:=-.30-orbit.y+motion*(clampf(_chase_grade,-.22,.22)*0.25+_lean*.008)
	var chase_heading:=look_heading
	var direction:=Basis.from_euler(Vector3(tilt,chase_heading,0)).z
	var wanted:float=(8.1 if mode==DISTANT else 6.55)+(0.68 if mode==DISTANT else 0.94)*speed_mix*motion
	if tall:wanted+=1.65*model_scale.z
	_chase_length=wanted if snap or motion==0.0 else lerpf(_chase_length,wanted,1.-exp(-3.4*dt))
	var distance:=_chase_length+_lean*motion*0.14
	# Sweep from above the roof so even a wall immediately behind the car cannot
	# push the lens inside the shell. Retract immediately and ease back out.
	sweep.transform = Transform3D(Basis.IDENTITY, pose.origin + Vector3.UP * (3.0 * model_scale.y if tall else 1.90))
	sweep.motion = focus + direction * distance - sweep.transform.origin
	var safe := arm.get_world_3d().direct_space_state.cast_motion(sweep)[0]
	clearance = safe if snap or safe < clearance else lerpf(clearance, safe, blend)
	arm.global_position = sweep.transform.origin + sweep.motion * clearance
	# On obstruction keep the lens looking at the actual focus instead of
	# pitching above the roof when the swept endpoint is close.
	var to_focus:=aim_point-arm.global_position
	if to_focus.length_squared()>.01:
		var look:=Basis.looking_at(to_focus.normalized(),Vector3.UP).get_euler()
		arm.global_rotation=Vector3(clampf(look.x,tilt-.20,tilt+.16),look.y,0.)

