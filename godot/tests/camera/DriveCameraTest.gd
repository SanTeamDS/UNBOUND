extends SceneTree

var lab
var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func step(velocity: Vector3, snap := false, motion := 1.0, pose := Transform3D.IDENTITY, rate := 0.0) -> void:
	lab.rig.update(lab.camera, lab.arm, pose, velocity, rate, 0, true,
		Vector2.ZERO, 47.0, motion, 1.0/60.0, snap)

func cabin(velocity: Vector3, snap := false, motion := 1.0, dt := 1.0/60.0,
		pose := Transform3D.IDENTITY) -> Vector3:
	lab.rig.update(lab.camera, lab.arm, pose, velocity, 0.0, lab.rig.CABIN, false,
		Vector2.ZERO, 47.0, motion, dt, snap)
	return pose.affine_inverse() * lab.arm.global_position - lab.rig.DRIVER_EYE

func test_head() -> void:
	var lean := Vector3.ZERO
	for fps in [30, 60, 120]:
		cabin(Vector3.ZERO, true)
		var offset := Vector3.ZERO
		for i in fps / 2:
			offset = cabin(Vector3(6,0,-8) * (i+1) / fps, false, 1.0, 1.0/fps)
		if fps == 30:
			lean = offset
		check(lean.distance_to(offset) < 0.0001, "Head response at %d FPS" % fps)
	check(lean.x < -0.01 and lean.z > 0.02 and lab.arm.rotation.z > 0, "Inertial lean")
	check(cabin(Vector3(3,0,-4), false, 0.5).distance_to(lean * 0.5) < 0.001, "Half motion")
	var braking := Vector3.ZERO
	for i in 30:
		braking = cabin(Vector3(3,0,-4) * (29-i) / 30.0)
	check(braking.z < -0.02 and lab.arm.rotation.x < -0.1, "Head moves forward under braking")
	cabin(Vector3.ZERO, true)
	var bump := cabin(Vector3.UP * 1.2)
	check(bump.y < -0.001 and lab.arm.rotation.x < -0.1, "Suspension impulse")
	for i in 60:
		bump = cabin(Vector3.ZERO)
	check(bump.is_zero_approx(), "No idle vibration")
	var impact := Vector3.ZERO
	for i in 90:
		impact = cabin(Vector3.ONE * (i+1) * 2.0)
	check(impact.abs().x <= 0.0341 and impact.abs().y <= 0.0221 and impact.abs().z <= 0.0381,
		"Impact stays inside head limits")
	var bank := Transform3D(Basis(Vector3.BACK, 0.4), Vector3(5,2,7))
	var off := cabin(Vector3.ONE * -30.0, false, 0.0, 1.0/60.0, bank)
	check(off.is_zero_approx() and lab.arm.rotation.is_equal_approx(Vector3(-0.1,0,0))
		and lab.camera.fov == 59.0, "Disabling motion clears all head offsets and zoom")
	check(cabin(Vector3.ZERO, true).is_zero_approx(), "Teleport resets head")
	var rotated := Transform3D(Basis(Vector3.UP, PI/2), Vector3.ZERO)
	check(cabin(Vector3.LEFT * 2, false, 1.0, 0.05, rotated).z > 0, "Local acceleration axes")

func run() -> void:
	lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	for i in 45:
		await physics_frame
	lab.set_process(false)
	var cam: Camera3D = lab.camera
	var start := Vector3.UP * 0.62 + Vector3.BACK.rotated(Vector3.RIGHT, -0.3) * 6.55
	check(cam.global_position.distance_to(start) < 0.03, "Start framing")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_C
	key.pressed = true
	lab._input(key)
	check(lab.camera_mode == 1 and cam.global_position.distance_to(start)<0.04, "C distant blends without jumping")
	for i in 100:lab._follow(1./60.)
	check(cam.global_position.z > 7.6,"Distant blend reaches full framing")
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_Y
	button.pressed = true
	lab._input(button)
	check(lab.camera_mode == 2 and cam.global_position.z < -1, "Y hood")
	var tint: Color = lab.rig.glass.albedo_color
	lab.change_view()
	check(lab.camera_mode == 3 and cam.global_position.x < -0.3 and lab.rig.glass.albedo_color.a < tint.a, "Cabin")
	var touch := InputEventScreenTouch.new()
	touch.index = 3
	touch.pressed = true
	# A blank viewport point owns this look; HUD fingers are intentionally excluded.
	touch.position=lab.get_viewport().get_visible_rect().size*Vector2(.5,.3)
	lab._unhandled_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(90, 50)
	drag.index = 4
	lab._input(drag)
	check(lab.orbit == Vector2.ZERO, "Ignore other fingers")
	drag.index = 3
	lab._input(drag)
	check(lab.orbit.x < 0.0, "Drag")
	touch.pressed=false
	lab._input(touch)
	check(lab.finger==-1,"Look release clears the owner")
	lab.reset()
	check(lab.camera_mode == 3 and lab.orbit == Vector2.ZERO and lab.finger == -1, "Reset keeps view")
	lab.change_view()
	check(lab.camera_mode == 0 and lab.rig.glass.albedo_color == tint, "Restore tint")
	step(Vector3.ZERO, true)
	step(Vector3(0,0,-0.15))
	check(lab.rig.surge > 0 and cam.fov > 47, "Acceleration")
	step(Vector3.ZERO)
	check(lab.rig.surge < 0, "Braking")
	step(Vector3(15,0,-20))
	check(lab.rig.yaw < 0 and lab.rig.yaw > -0.1, "Drift smoothing")
	step(Vector3.BACK * 15, true)
	check(is_zero_approx(lab.rig.yaw), "Reverse")
	step(Vector3(15,0,-20), true, 0.0, Transform3D.IDENTITY, 1.0)
	check(cam.global_position.is_equal_approx(start) and cam.fov == 47 and is_zero_approx(cam.global_rotation.y), "Motion off")
	step(Vector3.ZERO, false, 1.0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.14))
	check(lab.rig.height > 0 and lab.rig.height < 0.04, "Bump isolation")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6,7,0.2)
	shape.shape = box
	wall.add_child(shape)
	wall.position.z = 3.5
	root.add_child(wall)
	await physics_frame
	step(Vector3.ZERO, true)
	var hit := cam.global_position.z
	check(hit > 2.6 and hit < 3.3 and cam.global_position.y > 1.6, "Wall obstruction")
	wall.queue_free()
	await process_frame
	await physics_frame
	step(Vector3.ZERO)
	check(cam.global_position.z > hit and cam.global_position.z < hit + 0.5, "Soft recovery")
	for i in 90:
		step(Vector3.ZERO)
	check(cam.global_position.distance_to(start) < 0.01, "Full recovery")
	lab.car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(50,1,50)))
	lab._follow(0.1)
	lab.reset()
	check(cam.global_position.distance_to(start + lab.SPAWN.origin) < 0.02, "Immediate reset from teleport")
	test_head()
	test_chase_controls()
	test_turn_follow()
	test_idle_return()
	test_road_preview()
	print("Camera checks: ", checks, ", failures: ", failures)
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(int(failures > 0))


func test_chase_controls() -> void:
	var r=lab.rig
	for hz in [20,30,60,120]:
		var dt:=1./float(hz)
		r.reverse_gear = true
		r.manual_look = false
		r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.ZERO,0.,0,false,Vector2.ZERO,47.,1.,dt,true)
		for j in 3:
			for i in roundi(.24*hz):r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.BACK*3.,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
			for i in roundi(.16*hz):r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.ZERO,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
		check(absf(lab.arm.global_rotation.y)<.01,"Short parking reversals do not flip view @%d"%hz)
		r.manual_look=true
		for i in 3*hz:r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.BACK*5.,0.,0,false,Vector2(.6,0),47.,1.,dt,false)
		check(absf(angle_difference(lab.arm.global_rotation.y,.6))<.08,"Manual look owns reversing @%d"%hz)
		r.manual_look=false
		var prev:float=lab.arm.global_rotation.y
		var peak:=0.
		for i in 3*hz:
			r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.BACK*6.,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
			if i>1:peak=maxf(peak,absf(angle_difference(prev,lab.arm.global_rotation.y))/dt)
			prev=lab.arm.global_rotation.y
		check(absf(angle_difference(lab.arm.global_rotation.y,PI))<.035 and peak<2.1,"Sustained R faces travel; bounded angular speed @%d"%hz)
		for i in 2*hz:r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.ZERO,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
		check(absf(angle_difference(lab.arm.global_rotation.y,PI))<.035,"Standstill does not rotate away from R @%d"%hz)
		r.reverse_gear=false
		for i in 3*hz:r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.FORWARD*4.,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
		check(absf(lab.arm.global_rotation.y)<.03,"After sustained forward, recenter @%d"%hz)
		r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.ZERO,0.,r.CLOSE,false,Vector2.ZERO,47.,1.,dt,true)
		var prevz:float=lab.arm.position.z
		var z0:float=prevz
		var monotonic:=true
		var peak_speed:=0.
		for i in 2*hz:
			r.update(lab.camera,lab.arm,Transform3D.IDENTITY,Vector3.ZERO,0.,r.DISTANT,false,Vector2.ZERO,47.,1.,dt,false)
			monotonic=monotonic and lab.arm.position.z>=prevz-.0001
			peak_speed=maxf(peak_speed,(lab.arm.position.z-prevz)/dt)
			prevz=lab.arm.position.z
		check(monotonic and prevz>z0+1.40 and prevz<z0+1.52 and peak_speed<5.2,"C→D is monotonic, bounded, and settled at 2 s @%d"%hz)
	r.manual_look=false
	r.reverse_gear=false


# Additional tests for the rear-first chase contract. They complement the
# unmodified mounted-motion, reverse, sweep and mode-transition checks.
func test_turn_follow() -> void:
	var r=lab.rig
	for hz in [20,30,60,120]:
		var dt:=1./float(hz)
		var pm:=Transform3D.IDENTITY
		r.update(lab.camera,lab.arm,pm,Vector3.FORWARD*12.,0.,0,false,Vector2.ZERO,47.,1.,dt,true)
		var peak:=0.0
		for i in hz*2:
			var h:=float(i+1)*dt*PI/4.
			pm=Transform3D(Basis(Vector3.UP,h),Vector3.ZERO)
			var v:=pm.basis*Vector3.FORWARD*12.
			r.update(lab.camera,lab.arm,pm,v,PI/4.,0,false,Vector2.ZERO,47.,1.,dt,false)
			peak=maxf(peak,absf(angle_difference(h,r.yaw)))
		var lag:=angle_difference(r.yaw,PI/2.)
		check(lag>.07 and lag<.21 and peak<.24,"Comfortable rearward turn lag at %s Hz"%hz)
		for i in hz:
			r.update(lab.camera,lab.arm,pm,pm.basis*Vector3.FORWARD*12.,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
		check(absf(angle_difference(r.yaw,PI/2.))<.002,"Return after exit from turn at %s Hz"%hz)
		# 85deg slip: no side view or front-view latch.
		var v:=pm.basis*Vector3.FORWARD.rotated(Vector3.UP,1.48)*20.
		for i in hz*2:
			r.update(lab.camera,lab.arm,pm,v,0.,0,true,Vector2.ZERO,47.,1.,dt,false)
		check(absf(angle_difference(r.yaw,PI/2.))<.09,"Large slip never swings into front-quarter at %s Hz"%hz)
		# Actual 180 deg / 0.65 s chassis spin: never exceed angular rate
		# budget, then return to the new orientation without latch.
		var old:float=r.yaw
		var max_rate:=0.0
		for i in roundi(hz*.65):
			var h:=PI/2.+float(i+1)*dt*PI/.65
			pm=Transform3D(Basis(Vector3.UP,h),Vector3.ZERO)
			r.update(lab.camera,lab.arm,pm,Vector3.FORWARD*10.,PI/.65,0,true,Vector2.ZERO,47.,1.,dt,false)
			max_rate=maxf(max_rate,absf(angle_difference(old,r.yaw))/dt)
			old=r.yaw
		check(max_rate<2.63,"Bounded camera yaw at %s Hz"%hz)
		for i in 2*hz:r.update(lab.camera,lab.arm,pm,pm.basis*Vector3.FORWARD*10.,0.,0,true,Vector2.ZERO,47.,1.,dt,false)
		check(absf(angle_difference(pm.basis.get_euler().y,r.yaw))<.01,"Recover to rear after high-rate spin @%s Hz"%hz)

func test_idle_return() -> void:
	var r=lab.rig
	for hz in [20,30,60,120]:
		var dt:=1./float(hz)
		var orbit:=Vector2(-1.80,.4)
		r.recenter_orbit(orbit,dt,false)
		var peak:=0.0
		for i in hz*3:
			var next:Vector2=r.recenter_orbit(orbit,dt,true)
			peak=maxf(peak,absf(angle_difference(orbit.x,next.x))/dt)
			orbit=next
		check(orbit.length()<.006 and peak<1.66,"Smooth 103-degree idle return @%s Hz"%hz)
		check(r.recenter_orbit(Vector2(.8,.3),dt,false)==Vector2(.8,.3),"Owned look never auto-recentres @%s Hz"%hz)

# New RC7 optical/lag contract: at urban speed show a little more road, keep
# a straight car centred laterally and allow a deliberate turn to trail.
func test_road_preview() -> void:
	var r=lab.rig
	for hz in [20,30,60,120]:
		var dt:=1./float(hz)
		var pm:=Transform3D.IDENTITY
		var focus:=Vector3(0.,.62,0.)
		r.update(lab.camera,lab.arm,pm,Vector3.ZERO,0.,0,false,Vector2.ZERO,47.,1.,dt,true)
		var prev:Vector3=lab.camera.to_local(focus)
		var y0:float=prev.y/maxf(.001,-prev.z)/tan(deg_to_rad(lab.camera.fov)*.5)
		for i in hz*2:r.update(lab.camera,lab.arm,pm,Vector3.FORWARD*6.,0.,0,false,Vector2.ZERO,47.,1.,dt,false)
		var v:Vector3=lab.camera.to_local(focus)
		var y1:float=v.y/maxf(.001,-v.z)/tan(deg_to_rad(lab.camera.fov)*.5)
		check(y0-y1>.02 and y0-y1<.20,"Road headroom appears at urban speed @%s Hz"%hz)
		check(absf(v.x)<.001,"No lateral shift on a straight @%s Hz"%hz)
		for i in hz*2:
			var h:=float(i+1)*dt*deg_to_rad(40.)
			pm=Transform3D(Basis(Vector3.UP,h),Vector3.ZERO)
			r.update(lab.camera,lab.arm,pm,pm.basis*Vector3.FORWARD*6.,deg_to_rad(40.),0,false,Vector2.ZERO,47.,1.,dt,false)
		var lag:=angle_difference(r.yaw,deg_to_rad(80.))
		check(lag>.105 and lag<.18,"Natural trailing angle in a low-speed turn @%s Hz"%hz)
