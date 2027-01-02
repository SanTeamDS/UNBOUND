extends SceneTree
# Real input router, real Sport profile/floor query, real enter/exit state machine.
const HOST=preload("res://game/World.tscn")
const SPY=preload("res://tests/integration/NativeCabinR4WorldWitness.gd")
var checks:=0
var failures:=0
var verify_exit:=false
var witnessed:=false
var h:Node3D
var spy:RefCounted
var gap:=INF
var joints_gap:=INF
var camera_gap:=INF
var camera_turn:=INF
var sole_clearance:=INF
var floor_hits:=0
func ck(ok:bool,what:String)->void:
	checks+=1
	if not ok:
		failures+=1;push_error(what)
func _initialize()->void:call_deferred("run")
func ticks(n:int)->void:
	for i in n:await physics_frame
func cmd(press:bool=false,jump:bool=false,stick:Vector2=Vector2.ZERO)->Dictionary:
	return {"vehicle_press":press,"move":stick,"look_delta":Vector2.ZERO,"sprint":false,"jump_pressed":jump,
		"parkour_pressed":false,"aim":false,"attack_pressed":false,"weapon_mode":2}
func state(value:String)->void:
	if value!="foot" or not verify_exit:return
	witnessed=true
	var cam:Transform3D=h.player.camera.global_transform
	camera_gap=cam.origin.distance_to(spy.last_camera.origin)
	var delta_q:Quaternion=cam.basis.orthonormalized().get_rotation_quaternion().inverse()*spy.last_camera.basis.orthonormalized().get_rotation_quaternion()
	camera_turn=rad_to_deg(2.*atan2(Vector3(delta_q.x,delta_q.y,delta_q.z).length(),absf(delta_q.w)))
	var sk:Skeleton3D=h.player.rig.skeleton
	var floor_support:RefCounted=h.player.rig._floor
	var transforms:Array[Transform3D]=[]
	for bone_id:int in floor_support.ids:transforms.append(sk.get_bone_global_pose(bone_id))
	for probe in floor_support.probes:
		var point:=Vector3.ZERO
		for row in probe:point+=(transforms[row[0]]*Vector3(row[1]))*float(row[2])
		point=sk.to_global(point)
		var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.22,point+Vector3.DOWN*.42,1,[h.player.get_rid(),h.session.car.get_rid()])
		var hit:Dictionary=h.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty():
			floor_hits+=1;sole_clearance=minf(sole_clearance,point.y-Vector3(hit.position).y)
	gap=spy.last_root.distance_to(h.player.global_position)
	joints_gap=0.
	if spy.last_joints.size()!=SPY.POINTS.size():
		joints_gap=INF
	else:
		for i in SPY.POINTS.size():
			joints_gap=maxf(joints_gap,spy.last_joints[i].distance_to(spy.world(SPY.POINTS[i])))
func done()->void:
	h.vehicle_audio.bind_vehicle(null)
	h.queue_free()
	var until:=Time.get_ticks_msec()+360
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	quit(1 if failures>0 else 0)
func run()->void:
	h=HOST.instantiate();root.add_child(h);await ticks(120)
	var p:CharacterBody3D=h.player;var s:Node3D=h.session
	if not s.can_board():ck(false,"real Sport is unavailable");await done();return
	if OS.get_cmdline_user_args().has("--seat-slope"):
		# A physical support test in the actual World, not an edited map or
		# mock actor. 8% cross-camber beneath the external driver-side foot,
		# no support under the vehicle's wheels and no doorway obstruction.
		var support:=StaticBody3D.new();support.name="QAExternalCamber8Pct"
		support.collision_layer=1|32;support.collision_mask=0
		var shape:=CollisionShape3D.new();var box:=BoxShape3D.new()
		box.size=Vector3(1.0,.22,2.1);shape.shape=box
		support.add_child(shape);h.add_child(support)
		var ref_floor:Vector3=s.exit_floor()
		support.global_position=s.car.to_global(Vector3(-1.65,0,.79))
		support.global_position.y=ref_floor.y-.018+.044-.11
		support.global_basis=Basis(Vector3.UP,s.car.global_rotation.y)*Basis(Vector3.BACK,.08)
		await ticks(5)
		var actual:Vector3=s.exit_floor()
		ck(actual.is_finite() and actual.y>ref_floor.y+.015,"true camber intersects external support")
		print("Real World external camber support, exit floor ",ref_floor.y," -> ",actual.y," m")
	spy=SPY.new();spy.setup(p,s.car);s.pose=spy
	s.state_changed.connect(state)
	var away:Vector3=s.floor_feet_at(s.car.to_global(Vector3(-2.2,0,1.10)),false)
	if not away.is_finite():ck(false,"no valid start");await done();return
	p.reset_to(away);await ticks(32)
	for is_jump:bool in [true,false]:
		s.submit(cmd(true));ck(s.state=="approach","entered approach")
		var local:=Basis(Vector3.UP,-p.yaw)*(-Vector3(s.direction))
		var cancel_root:=p.global_position
		s.submit(cmd(false,is_jump,Vector2.ZERO if is_jump else Vector2(local.x,local.z).normalized()))
		ck(cancel_root.distance_to(p.global_position)<.0001,"cancel must not teleport")
		ck(s.state=="foot","approach cancellation returns owner")
		ck(p._wanted_weapon==2 and p.is_physics_processing() and not s.car.is_occupied(),"original selection/capsule restored")
		ck(not is_jump or p._jump_pending,"cancel forwards jump in same input")
		ck(absf(s.car.get_door_ratio())<.001,"cancel did not open door")
		p.clear_controls()
	var feet:Vector3=s.exit_floor()
	if not feet.is_finite():ck(false,"real exit floor unavailable");await done();return
	p.reset_to(feet);await ticks(32)
	s.enter();ck(s.state=="enter","native entry started on real floor")
	for i in 235:
		await physics_frame
		if s.state=="drive":break
	if s.state!="drive":ck(false,"did not reach seat");await done();return
	verify_exit=true;s.try_exit()
	for i in 215:
		await physics_frame
		if s.state=="foot":break
	ck(witnessed,"witness captured real exit/release boundary")
	ck(gap<.012,"exit actor handoff pop %.5f m"%gap)
	ck(joints_gap<.012,"exit anatomical handoff pop %.5f m"%joints_gap)
	ck(spy.max_final_step<.05,"shift moved to a preceding frame: %.5f m"%spy.max_final_step)
	ck(camera_gap<.06 and camera_turn<4.,"exit camera boundary recoil")
	ck(floor_hits>0 and sole_clearance>-.012,"actual sole penetrates floor")
	ck(p.is_physics_processing() and p.collision_layer==s.old_layer and p.collision_mask==s.old_mask and not s.car.is_occupied(),"foot ownership/collision restored")
	print("Camera delta ",camera_gap,"m / ",camera_turn,"deg; ",floor_hits," skinned sole probes, minimum clearance ",sole_clearance,"m")
	print("Last 16%: maximum actor travel/frame ",spy.max_final_step,"m")
	print("Actual exit/cancel: ",checks," checks, ",failures," failures. Actor boundary ",gap,"m; max bone shift ",joints_gap,"m.")
	for i in 2:
		var label:="entry" if i==0 else "exit"
		print("Full shoe ",label,": ",spy.frame_counts[i]," frames / ",spy.ray_hits[i]," ground intersections, min ",spy.minimum[i]," m at phase ",spy.min_phase[i],", vertex ",spy.min_vertex[i]," world ",spy.min_position[i]," collider ",spy.min_surface[i],"; deep frames ",spy.penetrated[i],"; vehicle collider overlap outside/inside ",spy.outside_hits[i],"/",spy.cabin_hits[i])
		ck(spy.frame_counts[i]>0 and spy.probes.size()>0 and spy.ray_hits[i]>0,"full shoe measurement must not be empty")
		ck(spy.minimum[i]>-.012,"actual shoe enters street in "+label)
	if spy.candidate!=null:
		print("Candidate upper-body contact delta ",spy.upper_delta," m / ",spy.upper_angle," deg (8 landmarks)")
		ck(spy.upper_delta<.00015 and spy.upper_angle<.15,"local foot correction must leave hips and upper contacts invariant")
		if OS.get_cmdline_user_args().has("--seat-surface"):
			print("Correction cost avg/max ",float(spy.candidate.correction_usec)/maxi(1,spy.candidate.calls),"/",spy.candidate.max_usec,"us; actual support contacts ",spy.candidate.contacts)
			ck(spy.candidate.contacts>0,"surface correction sampled real support")
	var args:=OS.get_cmdline_user_args()
	var dump:=args.find("--seat-cabin-json")
	var output:=args[dump+1] if dump>=0 and dump+1<args.size() else ""
	spy.report_cabin(output)
	ck(spy.worst_knee_over_hip[0]<.10 and spy.worst_knee_over_hip[1]<.10,"seated knee cannot intersect torso")
	# Sport97 carpet is 50 mm below the sill. Use actual skinned vertices.
	var carpet:float = s.car.to_local(s.car.get_anchor("sill_left").origin).y - .050
	ck(absf(spy.seated_sole_y-carpet)<.012,"seated footwear at carpet height")
	ck(spy.max_wheel_error<.025,"actual wheel contact")
	await done()
