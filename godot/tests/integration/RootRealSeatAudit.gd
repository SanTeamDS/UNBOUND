extends SceneTree
const HOST=preload("res://game/World.tscn")
var checks:=0
var failures:=0
var h:Node3D
var s:Node3D
var p:CharacterBody3D
var c:Control
var car:RigidBody3D
func _initialize()->void:call_deferred("run")
func ck(ok:bool,what:String)->void:
	checks+=1;print(("PASS " if ok else "FAIL "),what)
	if not ok:failures+=1
func ticks(n:int)->void:
	for i in n:await physics_frame
func tap(name:String)->bool:
	var btn:Button=h.hud.view_button if name=="CAM" else h.hud.interaction
	for down in [true,false]:
		var e:=InputEventMouseButton.new()
		e.button_index=MOUSE_BUTTON_LEFT
		e.position=btn.get_global_rect().get_center()
		e.pressed=down
		root.push_input(e,true)
	return not btn.disabled
func pedal(name:String,down:bool)->void:
	var e:=InputEventScreenTouch.new()
	e.position=h.driver.regions[2 if name=="GAS" else 3].get_center()
	e.index=11
	e.pressed=down
	root.push_input(e,true)
func run()->void:
	h=HOST.instantiate();root.add_child(h);await ticks(120)
	h.driver.force_touch=true;h.driver.hide_touch_with_pad=false;h.driver._refresh()
	s=h.session;p=h.player;c=h.controls;car=h.car
	ck(s.can_board() and s.car.has_seat(),"real Sport profile and real pose ready")
	if not s.can_board():quit(1);return
	ck(car.get_node_or_null("VisualBody/Shell/DoorLeftPivot")!=null,"real pivot installed")
	var target:Vector3=s.floor_feet_at(s.car.to_global(Vector3(-2.2,0,1.10)),false)
	ck(target.is_finite(),"actual valid approach start")
	if not target.is_finite():quit(1);return
	p.reset_to(target);await ticks(30)
	print("before enter ",p.global_position," goal ",s.exit_floor()," grounded ",p.grounded," near ",s.near_door()," doorClear ",s.door_clear()," hud ",c.car_buttons())
	ck(s.near_door() and s.door_clear() and c.vehicle_near,"actual prompt near clear grounded door")
	ck(tap("ENTER CAR"),"toolbar enter action")
	var visited:Dictionary={};var peak:=0.;var camera_max:=0.;var prev:Vector3=p.camera.global_position;var invalid:=0
	for i in 550:
		await physics_frame
		visited[s.state]=true
		peak=maxf(peak,s.car.get_door_ratio())
		camera_max=maxf(camera_max,prev.distance_to(p.camera.global_position));prev=p.camera.global_position
		if not p.global_position.is_finite() or not p.camera.global_position.is_finite():invalid+=1
		if i%60==0:print("entry tick ",i," state=",s.state," phase=",s.phase," pos=",p.global_position," target=",s.exit_floor()," dir=",s.direction," pvel=",p.velocity," angle=",p.rotation.y," car=",car.global_rotation.y)
		if s.state=="drive":break
	ck(visited.has("approach") and visited.has("enter") and s.state=="drive","actual auto-approach and animated entry complete")
	ck(peak>.90 and s.car.get_door_ratio()<.01,"measured real door opens and closes")
	ck(invalid==0 and camera_max<1.,"entry camera finite and no major frame teleport")
	if s.state!="drive":quit(1);return
	ck(p.collision_layer==0 and not p.is_physics_processing() and s.car.is_occupied(),"seated owner and capsule state")
	ck(h.get_viewport().get_camera_3d()==h.camera and h.driver.buttons.visible and not h.hud.walking,"driving camera and actual UI handoff")
	var gripworld:Vector3=s.pose.world("Hips")
	var localhip:Vector3=car.to_local(gripworld)
	var before:Vector3=car.global_position
	for i in 4:
		tap("CAM")
		await ticks(22)
		ck(h.camera_mode==(i+1)%4 and p.camera.global_position.is_finite(),"actual camera cycle %d"%i)
	ck(p.rig.visible and h.camera_mode==0,"return external view restores model")
	await ticks(8)
	pedal("GAS",true)
	await ticks(90)
	pedal("GAS",false)
	var moved:float=car.global_position.distance_to(before)
	var local_error:float=car.to_local(s.pose.world("Hips")).distance_to(localhip)
	print("drive moved ",moved," local hip error ",local_error," speed ",s.car.get_speed_mps()," state ",s.state)
	ck(moved>1.5 and s.car.get_speed_mps()>.5,"actual gas moves real rigid body")
	ck(local_error<.04 and s.stream_focus()==car,"seated actor follows moving car")
	# Stationary transitions must reject rolling. UI taps opt into a separate
	# checked departure, covered at normal speed by DriveGesturesTest.
	s.try_exit()
	ck(s.state=="drive" and not s.moving_exit,"stationary exit rejected while rolling")
	var saved_velocity := car.linear_velocity
	car.linear_velocity = -car.global_basis.z * (s.MOVING_EXIT_MAX_SPEED + 1.0)
	ck(tap("EXIT"),"toolbar exit action while rolling")
	car.linear_velocity = saved_velocity
	await ticks(4)
	ck(s.state=="drive" and not s.moving_exit,"toolbar rejects exit above speed limit")
	pedal("BRAKE",true);await ticks(140);pedal("BRAKE",false);await ticks(5)
	ck(s.car.can_transition(),"actual braking stops enough to exit")
	print("Exit clear ",s.door_clear()," floor ",s.exit_floor()," vehicle ",car.global_position)
	ck(s.door_clear() and s.exit_floor().is_finite(),"destination door clearance real geometry")
	tap("EXIT")
	var saw_exit:=false;peak=0.
	for i in 230:
		await physics_frame
		saw_exit=saw_exit or s.state=="exit"
		peak=maxf(peak,s.car.get_door_ratio())
		if s.state=="foot":break
	ck(saw_exit and s.state=="foot" and peak>.9,"actual animated exit with door")
	ck(p.collision_layer==2 and p.collision_mask==25 and p.is_physics_processing() and not s.car.is_occupied(),"restored player controls and park")
	await ticks(25)
	ck(s.stream_focus()==p and p.grounded and h.camera_mode==0 and p.rig.visible and h.hud.walking,"camera stream and visible character restored")
	print("REAL SEAT AUDIT ",checks," checks ",failures," failures")
	h.vehicle_audio.bind_vehicle(null)
	h.queue_free()
	var until := Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	quit(failures)
