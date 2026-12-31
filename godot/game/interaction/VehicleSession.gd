extends Node3D
## Single owner for walking/approach/boarding/driving/exiting. No chassis force,
## wheel state, or gearbox modifications. Runtime door access requires a
## real validated vehicle-specific SeatProfile plus a compatible pose solver.
const ADAPTER = preload("res://game/interaction/VehicleAdapter.gd")
const SPORT = preload("res://vehicles/unbound/core/Sport.tscn")
const VIEW = preload("res://vehicles/unbound/view/VehicleView.gd")
const QUERY_MASK := 1 | 8 | 16
const POSE_PATH := "res://game/interaction/vehicle_seat_pose.gd"
const PROFILE_PATH := "res://game/interaction/SportSeatProfile.gd"
signal state_changed(value: String)
signal camera_handoff(driving: bool, camera: Camera3D)
var p: CharacterBody3D
var car: Node3D # VehicleAdapter, identity child of the RigidBody3D
var body: RigidBody3D
var view: Node
var ui: Control
var host: Node3D
var player_home: Node3D
var pose: RefCounted
signal vehicle_changed(selected: Node3D)
var vehicles: Array[Node3D] = []
var access_side := -1
var primary: Node3D
var nearby_model := ""
var state := "foot"
var phase := 0.0
var previous_phase := 0.0
var modal := false
var driving_input_external := false
var camera_external := false
var route: Array[Vector3] = []
var direction := Vector3.ZERO
var align_time := 0.0
var stuck := 0.0
var best := INF
var approach_pose := Transform3D.IDENTITY
var eye_yaw := 0.0
var eye_pitch := 0.23
var hold_view := 0.0
var old_layer: int
var old_mask: int
var ctx := 0.0
var spawn := Transform3D.IDENTITY
var cap := CapsuleShape3D.new()
var sphere := SphereShape3D.new()
var swing := BoxShape3D.new()
var view_return := 0.0
var saved_cam := Transform3D.IDENTITY
var block_hint := 0.0
var blocked_seconds := 0.0
var fade := ColorRect.new()
var fade_out := 0.0
var fade_black_hold := 0.0
var moving_exit := false
const MOVING_EXIT_MAX_SPEED := 22.0 # 79.2 km/h; higher-speed ragdoll not implemented.
const MOVING_EXIT_MAX_ANGULAR := 1.35
const MOVING_EXIT_LIFT := .18
const MOVING_EXIT_LATERAL := 1.10
var transfer_progress := 0.0

func setup(h: Node3D, actor: CharacterBody3D, hud: Control, world: Node3D, profile: RefCounted = null, pose_driver: RefCounted = null, vehicle_scene: PackedScene = SPORT, auto_profile := true) -> void:
	host = h
	p = actor
	player_home = actor.get_parent()
	ui = hud
	spawn = world.get_vehicle_spawn() if world.has_method("get_vehicle_spawn") else Transform3D(Basis(Vector3.UP, PI), Vector3(-3.15, 0.12, 2.4))
	# A unified driving host already owns the chassis, its audio and its view.
	var shared := host.has_method("select_map")
	body = host.car if shared else vehicle_scene.instantiate() as RigidBody3D
	assert(body != null and body.has_method("set_command"))
	ADAPTER.configure_body(body)
	if not shared:
		body.name = "PlayerVehicle"
		add_child(body)
	body.global_transform = spawn
	body.reset_vehicle(spawn)
	if shared:
		view = host.view
	else:
		view = VIEW.new()
		view.name = "VehicleView"
		body.add_child(view)
		view.attach(body)
	car = ADAPTER.new()
	car.name = "VehicleAdapter"
	body.add_child(car)
	if auto_profile and profile == null and not bool(body.spec.hatch) and not bool(body.spec.offroad) and ResourceLoader.exists(PROFILE_PATH):
		profile = load(PROFILE_PATH).new()
	car.bind(body, profile, view)
	primary = car
	pose = pose_driver
	if pose == null and car.has_seat() and ResourceLoader.exists(POSE_PATH):
		pose = load(POSE_PATH).new()
	if pose != null and car.has_seat():
		pose.setup(p, car)
	old_layer = p.collision_layer
	old_mask = p.collision_mask
	cap.radius = 0.33
	cap.height = 1.50
	sphere.radius = 0.18
	var overlay:=CanvasLayer.new()
	overlay.layer=100
	overlay.add_child(fade)
	fade.color=Color(0,0,0,0)
	fade.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.hide()
	process_physics_priority = 4
	change("foot")

func _host_resetting() -> bool:
	return is_instance_valid(host) and "resetting" in host and bool(host.get("resetting"))

func anchor(key: String) -> Vector3:
	return car.get_anchor(key).origin

func foot_mode() -> bool:
	return state in ["foot", "approach"]

func _new_pose(adapter:Node3D)->RefCounted:
	if adapter.uses_static_transfer():return preload("res://game/interaction/static_cabin_transfer.gd").new()
	return load(POSE_PATH).new()

func uses_static_transfer()->bool:
	return is_instance_valid(car) and car.uses_static_transfer()

func can_board() -> bool:
	return is_instance_valid(car) and pose != null and car.has_seat()

func _candidates()->Array[Dictionary]:
	var options:Array[Dictionary]=[]
	if not p.grounded or p.action in ["climb","mantle","vault","hang","jump","fall"]: return options
	for adapter:Node3D in vehicles:
		if not is_instance_valid(adapter) or not adapter.is_inside_tree() or not adapter.has_seat() or adapter.is_occupied() or not adapter.can_transition():continue
		for side:int in adapter.access_sides():
			var d:Vector3=p.global_position-adapter.access_point(side)
			if not d.is_finite() or absf(d.y)>=.8 or Vector2(d.x,d.z).length()>3.9:continue
			options.append({"car":adapter,"side":side,"range":d.length_squared()})
	options.sort_custom(func(a,b):return a.range<b.range)
	return options

func nearest() -> Dictionary:
	var options := _candidates()
	return options[0] if not options.is_empty() else {}

func near_door() -> bool:
	if not vehicles.is_empty():
		var target := nearest()
		nearby_model = str(target.car.body.name) if not target.is_empty() else ""
		return not target.is_empty()
	if not can_board() or car.is_occupied() or not car.can_transition():
		return false
	if not p.grounded or p.action in ["climb","mantle","vault","hang","jump","fall"]:
		return false
	var d := p.global_position - anchor("approach_left")
	return d.is_finite() and absf(d.y) < 0.8 and Vector2(d.x,d.z).length() <= 3.9

func select_vehicle(adapter: Node3D, side: int) -> void:
	access_side = side
	adapter.set_access_side(side)
	if car == adapter and pose != null: return
	car = adapter
	body = car.body
	view = car.view
	pose = _new_pose(car) if car.has_seat() else null
	if pose: pose.setup(p,car)
	vehicle_changed.emit(car)

func start_nearest() -> void:
	var target := nearest()
	if state != "foot" or modal or _host_resetting(): return
	if target.is_empty():
		hint("Подойдите к двери автомобиля")
		return
	var old := car
	car = target.car
	var old_pose := pose
	if not pose: pose = _new_pose(car)
	car.set_access_side(target.side)
	var clear := route_to_door()
	car = old
	pose = old_pose
	if not clear:
		old.set_access_side(access_side)
		hint("Нет свободного прохода к двери")
		return
	select_vehicle(target.car,target.side)
	change("approach")

func _choose_exit_side()->bool:
	var previous:=access_side
	var options:Array[int]=[previous]
	# A concealed transfer is not permission to invent a usable door.
	for side:int in car.access_sides():
		if not options.has(side):options.append(side)
	for side:int in options:
		car.set_access_side(side)
		if door_clear() and exit_floor().is_finite():
			access_side=side
			return true
	car.set_access_side(previous)
	return false

func change(value: String) -> void:
	previous_phase = phase
	blocked_seconds = 0.0
	var previous := state
	state = value
	if value == "drive" and p.get_parent() != car:
		p.reparent(car,true)
	elif value == "foot" and p.get_parent() != player_home:
		p.reparent(player_home,true)
	if is_instance_valid(ui) and ui.has_method("vehicle_context"):
		ui.vehicle_context(value, value=="foot" and near_door())
	ctx = 0.0
	if previous != value:
		if previous == "drive" or value == "drive":
			camera_handoff.emit(value == "drive", p.get_camera())
		state_changed.emit(value)

func hint(message: String) -> void:
	if is_instance_valid(host) and host.has_method("_notice"):
		host._notice(message)

func query(shape: Shape3D, t: Transform3D, ignore_car := true) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = t
	q.collision_mask = QUERY_MASK
	q.exclude = [p.get_rid(), car.get_rid()] if ignore_car else [p.get_rid()]
	return q

func door_clear() -> bool:
	if not can_board():
		return false
	var sweep: Dictionary = car.get_door_sweep()
	if not sweep.has("center") or not sweep.has("size"):
		return false
	var size: Vector3 = sweep.size
	var center: Vector3 = sweep.center
	var basis: Basis = sweep.get("basis", Basis.IDENTITY)
	if not size.is_finite() or not center.is_finite() or minf(size.x,minf(size.y,size.z)) <= 0.0:
		return false
	swing.size = size
	var q := query(swing, car.contact_transform()*Transform3D(basis,center))
	return get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()

func floor_feet_at(at: Vector3, ignore_car := true) -> Vector3:
	if not at.is_finite():
		return Vector3.INF
	var sp := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP*0.68,at-Vector3.UP*0.95,1,[car.get_rid(),p.get_rid()])
	var hit := sp.intersect_ray(ray)
	if hit.is_empty() or Vector3(hit.normal).y < 0.78:
		return Vector3.INF
	var feet := Vector3(hit.position)+Vector3.UP*0.018
	var q := query(p.body_shape, Transform3D(Basis.IDENTITY, feet+p.CENTER), ignore_car)
	return feet if sp.intersect_shape(q,1).is_empty() else Vector3.INF

func exit_floor() -> Vector3:
	if not can_board():
		return Vector3.INF
	# SeatProfile's exit marker is already the true foot placement; old P24's
	# +0.52m offset is NOT applied to other vehicles.
	return floor_feet_at(anchor("exit_left"), false)

func clear_line(a: Vector3,b: Vector3) -> bool:
	var q := query(cap,Transform3D(Basis.IDENTITY,a+Vector3.UP*0.92),false)
	q.motion = b-a
	if q.motion.length_squared() < 0.003:
		return true
	var sp := get_world_3d().direct_space_state
	# cast_motion ignores shapes already intersecting this volume. Catch them first.
	if not sp.intersect_shape(q,1).is_empty():
		return false
	var f := sp.cast_motion(q)
	return not f.is_empty() and f[0] > 0.994

func route_to_door() -> bool:
	route.clear()
	var goal := exit_floor()
	if not goal.is_finite() or not door_clear():
		return false
	var points: Array[Vector3] = [p.global_position,goal]
	# Measured vehicle-specific waypoints, not six hard-coded P24 corners.
	for waypoint: Vector3 in car.approach_points():
		var feet := floor_feet_at(waypoint,false)
		if feet.is_finite():
			points.append(feet)
	var count := points.size()
	var distances: Array[float] = []
	var visited: Array[bool] = []
	var predecessors: Array[int] = []
	distances.resize(count); distances.fill(INF); distances[0] = 0.0
	visited.resize(count); visited.fill(false)
	predecessors.resize(count); predecessors.fill(-1)
	# Dijkstra, six or similarly small measured local waypoints. No global
	# navmesh change or path through the car.
	for _n in count:
		var at := -1
		for i in count:
			if not visited[i] and is_finite(distances[i]) and (at<0 or distances[i]<distances[at]):
				at=i
		if at<0 or at==1:
			break
		visited[at]=true
		for j in range(1,count):
			var nd := distances[at]+points[at].distance_to(points[j])
			if not visited[j] and nd<distances[j] and clear_line(points[at],points[j]):
				distances[j]=nd
				predecessors[j]=at
	if not is_finite(distances[1]):
		return false
	var j := 1
	while j!=0:
		route.push_front(points[j])
		j=predecessors[j]
		if j<0: # Invalid route may never start an animation.
			route.clear()
			return false
	stuck=0.0;align_time=0.0;best=INF
	approach_pose=car.contact_transform()
	direction=(route[0]-p.global_position).slide(Vector3.UP).normalized()
	return true

func cancel() -> void:
	route.clear()
	p.clear_controls()
	change("foot")

func enter() -> void:
	var feet := exit_floor()
	if not can_board() or not p.grounded or car.is_occupied() or not car.can_transition() or not door_clear() or not feet.is_finite() or p.global_position.distance_to(feet)>0.42:
		cancel()
		hint("Driver door blocked or vehicle moving")
		return
	p.clear_controls()
	p.velocity=Vector3.ZERO
	p.collision_layer=0
	p.collision_mask=0
	p.set_process(false)
	p.set_physics_process(false)
	pose.begin()
	phase=0.0
	eye_yaw=p.yaw
	eye_pitch=p.pitch
	change("enter")
	if uses_static_transfer(): _begin_transfer()

func try_exit(allow_moving := false) -> void:
	if state != "drive" or modal or _host_resetting(): return
	if not car.can_transition():
		if allow_moving and _begin_moving_exit(): return
		hint("Снизьте скорость до 79 км/ч" if body.linear_velocity.length() > MOVING_EXIT_MAX_SPEED else "Для выхода остановитесь или освободите место слева")
		return
	if not _choose_exit_side():
		hint("Освободите место у водительской двери")
		return
	if not car.release_driver(self):
		return
	phase=1.0
	if camera_external:
		# Take the actual drive camera orientation before returning to foot camera.
		eye_yaw=p.camera.global_rotation.y
		eye_pitch=clampf(-p.camera.global_rotation.x, -0.08, 0.9)
	change("exit")
	if uses_static_transfer(): _begin_transfer()

func _set_fade(alpha:float)->void:
	fade.color.a=clampf(alpha,0.,1.)
	fade.visible=alpha>0.001

func _begin_transfer()->void:
	transfer_progress=0.
	fade_out=0.
	fade_black_hold=0.
	_set_fade(.001)

# Validate the actual side and local point velocity of this chassis. A
# short look-ahead uses a real capsule sweep against world, props and cars.
# No fabricated door opening/trajectory or unvalidated collider penetration.
func _motion_exit_sample()->Dictionary:
	var v:Vector3=body.linear_velocity
	var w:Vector3=body.angular_velocity
	if not v.is_finite() or not w.is_finite() or Vector2(v.x,v.z).length()>MOVING_EXIT_MAX_SPEED or absf(v.y)>1.5 or w.length()>MOVING_EXIT_MAX_ANGULAR or body.global_basis.y.dot(Vector3.UP)<cos(deg_to_rad(20.)):return {}
	var supports:=0
	for wheel in body.wheels:
		if wheel.grounded and wheel.load_n>0.:supports+=1
	if supports<3:return {}
	if not door_clear():return {}
	var feet:=exit_floor()
	if not feet.is_finite():return {}
	var outside:=body.global_basis.x*float(access_side);outside.y=0.;outside=outside.normalized()
	var departure:=feet+Vector3.UP*MOVING_EXIT_LIFT
	var carry:=v+w.cross(departure-body.to_global(body.center_of_mass))+outside*MOVING_EXIT_LATERAL
	var sp:=get_world_3d().direct_space_state
	var q:=query(p.body_shape,Transform3D(Basis.IDENTITY,departure+p.CENTER),false)
	q.margin=.004
	if not sp.intersect_shape(q,1).is_empty():return {}
	q.motion=carry.slide(Vector3.UP)*.14
	var f:=sp.cast_motion(q)
	if f.is_empty() or f[0]<.995:return {}
	return {"feet":departure,"velocity":carry}

func _begin_moving_exit() -> bool:
	if not can_board() or _motion_exit_sample().is_empty(): return false
	if not car.begin_exit_coast(self): return false
	moving_exit = true
	phase = 1.0
	eye_yaw = p.camera.global_rotation.y
	eye_pitch = clampf(-p.camera.global_rotation.x,-.08,.9)
	change("exit")
	_begin_transfer()
	return true

# Only for rigid shells with independently measured seat and access markers.
func _advance_static(dt: float) -> void:
	var entering := state == "enter"
	var feet := exit_floor() if car.can_transition() and door_clear() else Vector3.INF
	if not feet.is_finite():
		if entering:
			p.collision_layer = old_layer
			p.collision_mask = old_mask
			p.set_process(true)
			p.set_physics_process(true)
			cancel()
		elif car.claim_driver(self):
			change("drive")
		else:
			return
		fade_out = .18 * fade.color.a
		hint("Проход у двери занят")
		return
	transfer_progress += dt / .18
	_set_fade(smoothstep(0.,1.,transfer_progress))
	if transfer_progress < 1.: return
	fade_black_hold = .06
	fade_out = .18
	if entering:
		if not car.claim_driver(self):
			p.collision_layer = old_layer
			p.collision_mask = old_mask
			p.set_process(true)
			p.set_physics_process(true)
			cancel()
			return
		phase = 1.
		pose.apply(phase,false)
		change("drive")
	else:
		phase = 0.
		_finish_exit(feet)

func _advance_moving_exit(dt:float)->void:
	var sample:=_motion_exit_sample()
	if sample.is_empty():
		moving_exit=false
		car.cancel_exit_coast(self)
		change("drive")
		fade_out=.18*fade.color.a
		hint("Выход заблокирован, остаёмся в машине")
		return
	transfer_progress+=dt/.18
	_set_fade(smoothstep(0.,1.,transfer_progress))
	if transfer_progress<1.:return
	if not car.release_driver_coast(self):
		moving_exit=false
		car.cancel_exit_coast(self)
		change("drive");fade_out=.18*fade.color.a
		return
	moving_exit=false
	fade_black_hold=.06;fade_out=.18
	phase=0.
	_finish_exit(sample.feet,sample.velocity,true)

func release() -> void:
	var feet := exit_floor()
	if not feet.is_finite() or not door_clear() or not car.can_transition():
		# A dynamic obstacle appeared while exiting. Stay in the vehicle,
		# retrace toward seated only when safe; never restore a capsule inside.
		change("enter")
		hint("Driver door blocked; returning to seat")
		return
	_finish_exit(feet)

func _finish_exit(feet:Vector3,inherited:=Vector3.ZERO,coasting:=false)->void:
	saved_cam=p.camera.global_transform;view_return=0.36
	var face := p.global_rotation.y if coasting or uses_static_transfer() else p.rotation.y
	if coasting and inherited.slide(Vector3.UP).length_squared()>.01:
		face=atan2(-inherited.x,-inherited.z)
	p.collision_layer=old_layer;p.collision_mask=old_mask
	p.global_position=feet;p.velocity=inherited;p._visual_velocity=inherited
	if coasting:
		p.grounded=false;p._coyote=0.;p._fall_apex=feet.y;p._grip_retry_delay=.30
	p._terrain_presentation.reset(feet.y);p.rig.position=Vector3.ZERO
	p._camera_initialized=false;p._jump_active=false;p._step_recent=0.0;p._land_remaining=0.0
	p.rig._state_key="vehicle/exit";p.rig._current=pose.base
	if coasting or uses_static_transfer():
		p.global_basis = Basis(Vector3.UP,face)
		p.rig.gait_apply(pose.base)
	p.rig.show()
	p.set_camera_angles(eye_yaw,eye_pitch)
	if not coasting and not uses_static_transfer():p.rotation.y=face
	p.camera.global_transform=saved_cam
	p.set_process(not modal);p.set_physics_process(not modal)
	p.clear_controls()
	if not coasting:car.clear_drive()
	car.set_door_ratio(0.0)
	change("foot")
	if coasting:p.reset_physics_interpolation()

## External driving UI can call this method only when its router owns drive mode.
func submit_drive_command(steer: float, gas: float, brake: float, handbrake: float=0.0, allow_direction_change := true) -> bool:
	return state=="drive" and not modal and not _host_resetting() and car.submit_drive_command(self,steer,gas,brake,handbrake,allow_direction_change)

func submit(c: Dictionary) -> void:
	if modal or _host_resetting():
		return
	var pressed := bool(c.get("vehicle_press",false))
	if state=="foot":
		if pressed and not vehicles.is_empty():
			start_nearest()
		elif pressed and near_door():
			if route_to_door():
				change("approach")
			else:
				hint("No clear path to driver door")
		if state=="foot":
			p.set_controls(c.move,c.look_delta,c.sprint,c.jump_pressed,c.parkour_pressed,c.aim,c.attack_pressed,c.weapon_mode,c.get("jump_held",false))
			return
	if state=="approach":
		var stick := Vector2(c.move)
		var moved := Basis(Vector3.UP,p.yaw)*Vector3(stick.x,0,stick.y)
		var intent_dir := direction if direction.length_squared()>0.1 else (anchor("handle_left")-p.global_position).slide(Vector3.UP).normalized()
		if c.jump_pressed or (moved.length()>0.28 and moved.normalized().dot(intent_dir)<-0.24):
			cancel()
			p.set_controls(c.move,c.look_delta,c.sprint,c.jump_pressed,false,false,false,c.weapon_mode,c.get("jump_held",false))
			return
		var w := Basis(Vector3.UP,-p.yaw)*direction
		p.set_controls(Vector2(w.x,w.z)*0.55,c.look_delta,false,false,false,false,false,0)
	elif state=="drive":
		if pressed:
			try_exit()
		if state=="drive" and not driving_input_external:
			submit_drive_command(c.get("steer",0.0),c.get("gas",0.0),c.get("brake",0.0),c.get("handbrake",0.0))
	if not foot_mode() and not (state=="drive" and camera_external):
		eye_yaw-=float(c.look_delta.x)*0.0043
		eye_pitch=clampf(eye_pitch+float(c.look_delta.y)*0.0034,-0.08,0.90)
		if c.look_delta.length_squared()>0.02:
			hold_view=1.5

func _physics_process(dt: float) -> void:
	previous_phase = phase
	if not is_instance_valid(p) or modal or _host_resetting():
		return
	if fade_black_hold>0.:
		fade_black_hold=maxf(0.,fade_black_hold-dt);_set_fade(1.)
	elif fade_out>0.:
		fade_out=maxf(0.,fade_out-dt);_set_fade(fade_out/.18)
	if moving_exit:
		pose.apply(1.0,false)
		_advance_moving_exit(dt)
		return
	if foot_mode() and view_return>0.0:
		view_return=maxf(0.0,view_return-dt)
		p.camera.global_transform=saved_cam.interpolate_with(p.camera.global_transform,1.0-smoothstep(0.0,0.36,view_return))
	if state=="foot":
		ctx-=dt
		if ctx<=0.0:
			if is_instance_valid(ui) and ui.has_method("vehicle_context"):
				ui.vehicle_context(state,near_door())
			ctx=0.12
		return
	if state=="approach":
		if route.is_empty() or not p.grounded or not car.can_transition() or car.global_position.distance_to(approach_pose.origin)>0.20 or absf(angle_difference(approach_pose.basis.get_euler().y,car.global_rotation.y))>0.08:
			cancel()
			hint("Approach cancelled: vehicle or route moved")
			return
		var d: Vector3=(route[0]-p.global_position).slide(Vector3.UP)
		if (d.length()<0.15 or align_time>0.0) and route.size()==1:
			direction=Vector3.ZERO;align_time+=dt
			var door_yaw: float=car.global_rotation.y+1.42*access_side
			p.rotation.y=rotate_toward(p.rotation.y,door_yaw,dt*4.4)
			if align_time>=0.15 and absf(angle_difference(door_yaw,p.rotation.y))<0.035 and p.velocity.slide(Vector3.UP).length()<0.09:
				enter()
			return
		if d.length()<0.13:
			route.pop_front();best=INF;stuck=0.0
			if route.is_empty():
				enter()
				return
			d=(route[0]-p.global_position).slide(Vector3.UP)
		if d.length()<best-0.035:
			best=d.length();stuck=0.0
		else:
			stuck+=dt
		if stuck>1.3:
			cancel();hint("Approach blocked")
			return
		direction=d.normalized()
		return
	if state in ["enter","exit"] and uses_static_transfer():
		_advance_static(dt)
		return
	if state in ["enter","exit"]:
		# Keep parked and stop phase progression if a moving body, a new prop,
		# or a door obstruction enters the swept path after initial validation.
		# Never force the avatar through a solid collider to finish a timer.
		var safe_floor:=exit_floor() if car.can_transition() and door_clear() else Vector3.INF
		if not safe_floor.is_finite():
			pose.apply(phase,state=="exit")
			blocked_seconds += dt
			if blocked_seconds >= 8.0 and host.has_method("reset_player"):
				hint("Door blocked. Returning to spawn")
				host.call_deferred("reset_player")
				return
			block_hint-=dt
			if block_hint<=0.0:
				hint("Waiting for clear driver door");block_hint=1.0
			camera_follow(dt)
			return
		blocked_seconds = 0.0
		# Give the presentation the same validated support as the capsule.
		# release() still independently validates before restoring controls.
		if state=="exit" and pose.has_method("set_validated_exit_floor"):
			pose.set_validated_exit_floor(safe_floor)
		phase=minf(1.0,phase+dt/2.8) if state=="enter" else maxf(0.0,phase-dt/2.6)
	car.set_door_ratio(pose.door(phase))
	pose.apply(phase,state=="exit")
	if state!="drive" or not camera_external:
		camera_follow(dt)
	if state=="enter" and phase>=1.0:
		if car.claim_driver(self):
			change("drive")
	elif state=="exit" and phase<=0.0:
		release()

func camera_follow(dt: float) -> void:
	# World follows the same phase at render time with its persistent camera.
	if camera_external:
		return
	hold_view=maxf(0.0,hold_view-dt)
	var speed := absf(car.get_speed_mps())
	var w := smoothstep(0.20,0.93,phase)
	if state=="drive" and speed>1.3 and hold_view<=0.0:
		eye_yaw=lerp_angle(eye_yaw,car.global_rotation.y,1.0-exp(-dt*1.6))
	var at: Vector3=(p.global_position+Vector3.UP*1.36).lerp(anchor("camera_focus"),w)
	var length := lerpf(4.3,5.75+minf(speed*0.022,0.5),w)
	var off := Basis(Vector3.UP,eye_yaw)*Vector3(0.22,sin(eye_pitch)*length,cos(eye_pitch)*length)
	var q := query(sphere,Transform3D(Basis.IDENTITY,at));q.motion=off
	var f := get_world_3d().direct_space_state.cast_motion(q)
	var goal := at+off*(maxf(0.07,f[0]-0.008) if not f.is_empty() else 1.0)
	var cam: Camera3D=p.get_camera()
	var k := 1.0-exp(-dt*13.0)
	cam.global_position=cam.global_position.lerp(goal,k)
	if cam.global_position.distance_squared_to(at)>0.02:
		cam.global_basis=cam.global_basis.orthonormalized().slerp(Basis.looking_at((at-cam.global_position).normalized(),Vector3.UP),k)

func _cancel_moving_exit_immediately()->void:
	if not moving_exit:
		if fade_out > 0.0 or fade_black_hold > 0.0:
			fade_out = 0.0
			fade_black_hold = 0.0
			_set_fade(0.0)
		return
	moving_exit=false
	car.cancel_exit_coast(self)
	fade_out=0.;fade_black_hold=0.;_set_fade(0.)
	change("drive")

func set_modal(open: bool) -> void:
	if open: _cancel_moving_exit_immediately()
	modal=open
	car.set_modal(open)
	p.clear_controls()
	p.set_physics_process(not open and foot_mode())
	p.set_process(not open and foot_mode())

func clear_drive() -> void:
	if is_instance_valid(car):
		car.clear_drive()

func reset_session() -> void:
	moving_exit=false
	fade_out=0.0
	fade_black_hold=0.0
	_set_fade(0.0)
	route.clear();phase=0.0;view_return=0.0
	car.reset_at(spawn)
	if pose != null and car.has_seat():
		pose.setup(p,car)
	p.collision_layer=old_layer;p.collision_mask=old_mask
	p.rig.show()
	p.clear_controls()
	p.set_process(not modal);p.set_physics_process(not modal)
	change("foot")

func stream_focus() -> Node3D:
	return body if not foot_mode() else p

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_PAUSED]:
		_cancel_moving_exit_immediately()
		clear_drive()
		if is_instance_valid(p):
			p.clear_controls()
