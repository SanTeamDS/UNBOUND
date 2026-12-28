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
func tap(name:String,idx:=11)->bool:
	var at:Vector2=c.car_rect[name].get_center()
	var out:bool=c.handle_touch(idx,at,true)
	c.handle_touch(idx,at,false)
	return out
func hold(name:String,idx:=11)->void:
	c.handle_touch(idx,c.car_rect[name].get_center(),true)
func release(name:String,idx:=11)->void:
	c.handle_touch(idx,c.car_rect[name].get_center(),false)
func run()->void:
	h=HOST.instantiate();root.add_child(h);await ticks(120)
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
	ck(tap("ENTER CAR"),"touch enter action")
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
	ck(h.get_viewport().get_camera_3d()==p.camera and c.car_buttons().has("GAS") and h._speed_label.visible,"driving camera and actual UI handoff")
	var gripworld:Vector3=s.pose.world("Hips")
	var localhip:Vector3=car.to_local(gripworld)
	var before:Vector3=car.global_position
	for i in 4:
		tap("CAM")
		await ticks(22)
		ck(h.camera_mode==(i+1)%4 and p.camera.global_position.is_finite(),"actual camera cycle %d"%i)
	ck(p.rig.visible and not h.presentation.cabin_view,"return external view restores model")
	await ticks(8)
	hold("GAS")
	await ticks(90)
	release("GAS")
	var moved:float=car.global_position.distance_to(before)
	var local_error:float=car.to_local(s.pose.world("Hips")).distance_to(localhip)
	print("drive moved ",moved," local hip error ",local_error," speed ",s.car.get_speed_mps()," state ",s.state)
	ck(moved>1.5 and s.car.get_speed_mps()>.5,"actual gas moves real rigid body")
	ck(local_error<.04 and s.stream_focus()==car,"seated actor follows moving car")
	tap("EXIT");await ticks(4)
	ck(s.state=="drive","exit rejected while rolling")
	hold("BRAKE");await ticks(140);release("BRAKE");await ticks(5)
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
	ck(s.stream_focus()==p and p.grounded and h.camera_mode==0 and p.rig.visible and not h._speed_label.visible,"camera stream and visible character restored")
	print("REAL SEAT AUDIT ",checks," checks ",failures," failures")
	h.vehicle_audio.bind_vehicle(null)
	h.queue_free()
	var until := Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	quit(failures)
