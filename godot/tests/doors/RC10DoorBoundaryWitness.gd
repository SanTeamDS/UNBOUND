extends SceneTree
## Original runtime World/map2, real door prefab and Jolt collision.
## Native touch input only for opening/jumping. Extra box obstacles are
## diagnostic real physics fixtures, not production geometry or impulses.
## Arguments: output-prefix physics-hz optional-case.
class LateSample extends Node:
	signal sampled
	func _process(_dt:float)->void:sampled.emit()
var late:=LateSample.new()
var world
var actor
var practice:Node3D
var leaves:Array[AnimatableBody3D]=[]
var leaf:AnimatableBody3D
var collision:CollisionShape3D
var leaf_shape:BoxShape3D
var closed:Transform3D
var local_box:Transform3D
var frame_closed:Dictionary={}
var visual_closed:Dictionary={}
var prev_body:Transform3D
var prev_player:=Vector3.ZERO
var has_prev:=false
var joy:=Vector2.ZERO
var joy_vector:=Vector2.ZERO
var pressed:=false
var hz:=60
var prefix:String
var only_case:=""
var out:FileAccess
var bonefile:FileAccess
var skeleton:Skeleton3D
var denim:Node3D
var mesh_written:=false
var compact:=false
var label:=""
var phase:=""
var tick:=0
var frame_id:=0
var side:=1.0
var blocker:PhysicsBody3D
var blocker_start:=Vector3.INF
var metric:Dictionary={}
var failures:=0
var expected_close:=false
var initial_open_angle:=0.
var actor_block_start:=Vector3.INF
func _initialize()->void:run.call_deferred()
func note(ok:bool,msg:String)->void:
	if not ok:
		failures+=1
		printerr("FAIL "+label+" "+msg)
func v3(v:Vector3)->Array:return [v.x,v.y,v.z]
func twelve(t:Transform3D,a:PackedFloat32Array)->void:
	for v in [t.basis.x,t.basis.y,t.basis.z,t.origin]:
		a.append(v.x);a.append(v.y);a.append(v.z)
func tf(t:Transform3D)->Array:return [v3(t.basis.x),v3(t.basis.y),v3(t.basis.z),v3(t.origin)]
func pose(n:PhysicsBody3D)->Transform3D:
	var q=PhysicsServer3D.body_get_state(n.get_rid(),PhysicsServer3D.BODY_STATE_TRANSFORM)
	return q if q is Transform3D else n.global_transform
func angular(a:Basis,b:Basis)->float:
	return rad_to_deg(a.orthonormalized().get_rotation_quaternion().angle_to(b.orthonormalized().get_rotation_quaternion()))
func door_angle(t:Transform3D)->float:
	var basis:=closed.basis.inverse()*t.basis
	return rad_to_deg(atan2(-basis.x.z,basis.x.x))
func floor_at(p:Vector3)->Vector3:
	var r:=PhysicsRayQueryParameters3D.create(Vector3(p.x,2.7,p.z),Vector3(p.x,-.4,p.z),1,[actor.get_rid()])
	# The test is about the threshold, not standing on the moving leaf.
	var exclude:Array[RID]=[actor.get_rid()]
	for d in leaves:exclude.append(d.get_rid())
	r.exclude=exclude
	var hit:Dictionary=actor.get_world_3d().direct_space_state.intersect_ray(r)
	return hit.position if not hit.is_empty() else Vector3.INF
func actual_body_gap(box:Transform3D,feet:Vector3)->float:
	# Exact upright capsule segment distance to the yaw-only physical box.
	# Signed distance is positive for separation, negative for overlap.
	var inv:=box.affine_inverse()
	var r:float=actor.body_shape.radius
	var h:float=actor.body_shape.height
	var a:=inv*(feet+Vector3.UP*r)
	var b:=inv*(feet+Vector3.UP*(h-r))
	var half:=leaf_shape.size*0.5
	var xx:=maxf(absf(a.x)-half.x,0.0)
	var zz:=maxf(absf(a.z)-half.z,0.0)
	var yy:=maxf(maxf(minf(a.y,b.y)-half.y,-half.y-maxf(a.y,b.y)),0.0)
	return Vector3(xx,yy,zz).length()-r
func hits_at(box:Transform3D,mask:int,exclude_actor:bool=false)->Array:
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=leaf_shape;q.transform=box;q.collision_mask=mask;q.margin=0.
	var omit:Array[RID]=[leaf.get_rid()]
	if exclude_actor:omit.append(actor.get_rid())
	q.exclude=omit
	var out_names:=[]
	for h in actor.get_world_3d().direct_space_state.intersect_shape(q,24):
		var body=h.get("collider")
		if is_instance_valid(body):out_names.append(str(body.name))
	return out_names
func mesh_capture()->void:
	if mesh_written:return
	mesh_written=true
	var file:=FileAccess.open(prefix+"-mesh.bin",FileAccess.WRITE)
	var manifest:Dictionary={"meshes":[],"bones":[]}
	for i in skeleton.get_bone_count():manifest.bones.append(String(skeleton.get_bone_name(i)))
	for mesh in denim.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree() or mesh.skin==null:continue
		var bones:=PackedInt32Array();var bind:=PackedFloat32Array()
		for i in mesh.skin.get_bind_count():
			var b:int=skeleton.find_bone(mesh.skin.get_bind_name(i))
			if b<0:b=mesh.skin.get_bind_bone(i)
			note(b>=0,"skin bind "+str(i));bones.append(b);twelve(mesh.skin.get_bind_pose(i),bind)
		var m:Dictionary={"name":str(mesh.name),"bones":Array(bones),"bind":Array(bind),"surfaces":[]}
		for si in mesh.mesh.get_surface_count():
			var a:Array=mesh.mesh.surface_get_arrays(si)
			var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var ids:PackedInt32Array=a[Mesh.ARRAY_BONES];var w:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
			var off:=file.get_position();file.store_buffer(v.to_byte_array());file.store_buffer(ids.to_byte_array());file.store_buffer(w.to_byte_array())
			m.surfaces.append([v.size(),int(ids.size()/float(v.size())),off])
		manifest.meshes.append(m)
	file.close()
	var js:=FileAccess.open(prefix+"-mesh.json",FileAccess.WRITE);js.store_string(JSON.stringify(manifest));js.close()
func sample()->void:
	var actual:=pose(leaf)
	var box:=actual*local_box
	var angle:=door_angle(actual)
	var visual_angle:=door_angle(leaf.global_transform)
	var foot:Vector3=actor.global_position
	var gap:=actual_body_gap(box,foot)
	var sweep_gap:=gap
	# Interpolated swept witness is conservative; actual physics uses its
	# own sequenced updates. We report it separately from real endpoint gap.
	if has_prev:
		for f in [.25,.5,.75]:
			var between:=prev_body.interpolate_with(actual,float(f))*local_box
			sweep_gap=minf(sweep_gap,actual_body_gap(between,prev_player.lerp(foot,float(f))))
	var contacts:=[]
	var door_contact:=false
	var hit_frame:=false
	for i in actor.get_slide_collision_count():
		var h:KinematicCollision3D=actor.get_slide_collision(i)
		for j in h.get_collision_count():
			var body=h.get_collider(j)
			if not is_instance_valid(body):continue
			var who:=str(body.name)
			if body==leaf:door_contact=true
			if body is StaticBody3D and not body is AnimatableBody3D and body.name!="Floor" and absf(h.get_normal(j).y)<.7:hit_frame=true
			var lever:float=(h.get_position(j)-actual.origin).dot(actual.basis.x.normalized()) if body==leaf else -1.
			contacts.append({"body":who,"p":v3(h.get_position(j)),"n":v3(h.get_normal(j)),"lever":lever})
	var state:String=str(leaf.call("get_motion_state")) if leaf.has_method("get_motion_state") else "?"
	var blocked:bool=bool(leaf.call("is_blocked")) if leaf.has_method("is_blocked") else false
	var leaf_result:=hits_at(box,2|8|16)
	var static_result:=hits_at(box,1,true)
	var frame_drift:=0.
	for b in frame_closed:
		if is_instance_valid(b):
			var t:Transform3D=frame_closed[b]
			frame_drift=maxf(frame_drift,t.origin.distance_to(pose(b).origin))
			frame_drift=maxf(frame_drift,angular(t.basis,pose(b).basis)*.001)
	var visual_drift:=0.
	for m in visual_closed:
		if is_instance_valid(m):
			var rel:Transform3D=leaf.global_transform.affine_inverse()*m.global_transform
			var initial:Transform3D=visual_closed[m]
			visual_drift=maxf(visual_drift,rel.origin.distance_to(initial.origin))
			visual_drift=maxf(visual_drift,angular(rel.basis,initial.basis)*.001)
	var pair:=[]
	for other in leaves:
		if other==leaf:continue
		var b:=other.get_node_or_null("LeafCollision") as CollisionShape3D
		if b!=null and b.shape is BoxShape3D:
			var rel:=other.global_transform.affine_inverse()*b.global_transform
			pair.append({"name":str(other.name),"box":tf(pose(other)*rel),"half":v3(b.shape.size*.5),"state":str(other.call("get_motion_state")) if other.has_method("get_motion_state") else "?"})
	var block_info:Dictionary={}
	if is_instance_valid(blocker):
		block_info={"p":v3(blocker.global_position),"delta":blocker.global_position.distance_to(blocker_start),"hit":str(blocker.name) in leaf_result or str(blocker.name) in static_result}
	var actor_block_delta:=foot.distance_to(actor_block_start) if actor_block_start.is_finite() else 0.
	var crossed:=side*(foot-closed.origin).dot(closed.basis.z)<-.38
	var debug:Dictionary=leaf.call("get_debug_state") if leaf.has_method("get_debug_state") else {}
	var data:Dictionary={"debug":debug,"f":frame_id,"case":label,"phase":phase,"tick":tick,"hz":hz,"angle":angle,"visual_angle":visual_angle,"state":state,"blocked":blocked,"actual_box":tf(box),"half":v3(leaf_shape.size*.5),"hinge":v3(actual.origin),"input":[world.controls.joy_value.x,world.controls.joy_value.y],"actor":v3(foot),"v":v3(actor.velocity),"actual_v":v3(actor._visual_velocity),"grounded":actor.grounded,"jump":actor._jump_active,"parkour":not actor._parkour_points.is_empty() or actor._air_hanging,"action":actor.action,"gap":gap,"swept_gap":sweep_gap,"contacts":contacts,"leaf_contact":door_contact,"frame_contact":hit_frame,"leaf_query":leaf_result,"static_query":static_result,"pair":pair,"frame_drift":frame_drift,"visual_rel_drift":visual_drift,"actor_block_delta":actor_block_delta,"blocker":block_info,"crossed":crossed}
	if not compact:
		var buf:=PackedFloat32Array()
		for i in skeleton.get_bone_count():twelve(skeleton.global_transform*skeleton.get_bone_global_pose(i),buf)
		bonefile.store_buffer(buf.to_byte_array())
	out.store_line(JSON.stringify(data))
	metric.max_tick_checks=maxi(metric.max_tick_checks,int(debug.get("last_tick_checks",0)))
	metric.accepted_contacts=maxi(metric.accepted_contacts,int(debug.get("contacts",0)))
	metric.angle=maxf(metric.angle,absf(angle))
	metric.signed_angle=angle if absf(angle)>=absf(metric.signed_angle) else metric.signed_angle
	metric.min_gap=minf(metric.min_gap,gap)
	metric.min_swept=minf(metric.min_swept,sweep_gap)
	metric.hinge_drift=maxf(metric.hinge_drift,actual.origin.distance_to(closed.origin))
	metric.frame_drift=maxf(metric.frame_drift,frame_drift)
	metric.visual_rel_drift=maxf(metric.visual_rel_drift,visual_drift)
	metric.pose_error_deg=maxf(metric.pose_error_deg,absf(angle-visual_angle))
	metric.player_y=maxf(metric.player_y,foot.y)
	metric.crossed=metric.crossed or crossed
	metric.parkour_ticks+=int(data.parkour)
	metric.leaf_contacts+=int(door_contact)
	metric.frame_contacts+=int(hit_frame)
	metric.blocked_ticks+=int(blocked)
	metric.actor_overlap+=int(gap<-.015)
	if door_contact and metric.first_contact<0:metric.first_contact=tick
	if absf(angle)>.5 and metric.first_open<0:metric.first_open=tick
	if bool(block_info.get("hit",false)):
		metric.block_overlap_ticks+=1
	if phase=="blocked_close":
		metric.close_min_gap=minf(metric.close_min_gap,gap)
		metric.close_actor_delta=maxf(metric.close_actor_delta,actor_block_delta)
		metric.close_min_angle=minf(metric.close_min_angle,absf(angle))
		metric.blocker_motion=maxf(metric.blocker_motion,float(block_info.get("delta",0.)))
		metric.close_blocked_ticks+=int(blocked)
	if phase=="released":
		metric.released_final_angle=absf(angle)
	prev_body=actual;prev_player=foot;has_prev=true;tick+=1;frame_id+=1
func wait_ticks(n:int,record:bool=true)->void:
	for i in n:
		await late.sampled
		if record:sample()
func touch(id:int,at:Vector2,down:bool)->void:
	var e:=InputEventScreenTouch.new();e.index=id;e.position=at;e.pressed=down;root.push_input(e,true)
func drag(id:int,at:Vector2,rel:Vector2)->void:
	var e:=InputEventScreenDrag.new();e.index=id;e.position=at;e.relative=rel;root.push_input(e,true)
func move(dir:Vector3,magnitude:float=1.0)->void:
	world.controls.visible=true
	joy=world.controls._default_joy()
	joy_vector=Vector2(dir.x,dir.z).normalized()*(.09+.91*magnitude)*70.
	touch(11,joy,true)
	drag(11,joy+joy_vector,joy_vector);pressed=true
	await process_frame
func stop()->void:
	if pressed:touch(11,joy+joy_vector,false)
	pressed=false
	if is_instance_valid(world):
		world.controls._clear_gameplay()
		actor.clear_controls()
func jump()->void:
	var at:Vector2=world.controls.buttons.jump
	touch(12,at,true);await process_frame;touch(12,at,false)
func setup_case(case_name:String,pair_name:bool=false,pair_index:int=0)->bool:
	label=case_name;phase="setup"
	if is_instance_valid(world):
		stop();world.queue_free();await process_frame;await physics_frame
	set_meta("resume_map",2)
	world=load("res://game/World.tscn").instantiate();root.add_child(world)
	await wait_ticks(maxi(10,roundi(.60*hz)),false)
	actor=world.player
	practice=world.get_node_or_null("TestCourse/DoorPractice")
	leaves.clear()
	if not is_instance_valid(practice):
		note(false,"actual DoorPractice not found");return false
	var target_name:="GlassDoubleDoor" if pair_name else "SingleDoor"
	var target:=practice.get_node_or_null(target_name)
	if target==null:
		note(false,"actual "+target_name+" not found");return false
	for body in target.find_children("*","AnimatableBody3D",true,false):
		var d:=body as AnimatableBody3D
		if d.is_in_group("door_leaf") or d.is_in_group("push_door_leaf") or d.get_node_or_null("LeafCollision")!=null:leaves.append(d)
	if leaves.size()<=pair_index:
		note(false,"door leaves unavailable");return false
	leaf=leaves[pair_index]
	collision=leaf.get_node_or_null("LeafCollision") as CollisionShape3D
	if collision==null or not collision.shape is BoxShape3D:
		note(false,"LeafCollision not actual BoxShape");return false
	leaf_shape=collision.shape as BoxShape3D
	closed=pose(leaf)
	local_box=leaf.global_transform.affine_inverse()*collision.global_transform
	frame_closed.clear();visual_closed.clear()
	for f in practice.find_children("*","StaticBody3D",true,false):
		if not f is AnimatableBody3D:frame_closed[f]=pose(f)
	for m in leaf.find_children("*","MeshInstance3D",true,false):visual_closed[m]=leaf.global_transform.affine_inverse()*m.global_transform
	denim=actor.rig.body.get_node_or_null("DenimDisplay")
	if denim==null or denim.skeleton==null:
		note(false,"actual visible Denim missing");return false
	skeleton=denim.skeleton
	if not compact:mesh_capture()
	blocker=null;blocker_start=Vector3.INF;actor_block_start=Vector3.INF;has_prev=false;tick=0;expected_close=false
	metric={"case":label,"angle":0.,"signed_angle":0.,"min_gap":INF,"min_swept":INF,"hinge_drift":0.,"frame_drift":0.,"visual_rel_drift":0.,"pose_error_deg":0.,"player_y":-INF,"crossed":false,"parkour_ticks":0,"leaf_contacts":0,"frame_contacts":0,"first_contact":-1,"first_open":-1,"blocked_ticks":0,"actor_overlap":0,"close_min_gap":INF,"close_actor_delta":0.,"close_min_angle":INF,"block_overlap_ticks":0,"blocker_motion":0.,"close_blocked_ticks":0,"released_final_angle":INF,"max_tick_checks":0,"accepted_contacts":0,"closed_before":bool(leaf.call("is_closed")) if leaf.has_method("is_closed") else false}
	var center:=closed.origin+closed.basis.x*leaf_shape.size.x*.5+Vector3.UP*.95
	var ray:=PhysicsRayQueryParameters3D.create(center+closed.basis.z*.85,center-closed.basis.z*.85,1,[actor.get_rid()])
	var omit:Array[RID]=[actor.get_rid()]
	for d in leaves:omit.append(d.get_rid())
	ray.exclude=omit
	var h:Dictionary=actor.get_world_3d().direct_space_state.intersect_ray(ray)
	metric.opening_static_clear=h.is_empty()
	metric.leaf_width=leaf_shape.size.x;metric.leaf_height=leaf_shape.size.y;metric.leaf_thickness=leaf_shape.size.z
	metric.leaves=leaves.size()
	note(metric.opening_static_clear,"threshold has invisible static obstruction")
	return true
func place(at:Vector3)->bool:
	stop()
	var floor:=floor_at(at)
	if not floor.is_finite():note(false,"no floor at "+str(at));return false
	if not actor.reset_to(floor):note(false,"invalid spawn "+str(floor));return false
	actor.set_camera_angles(0.,.20)
	await wait_ticks(maxi(5,roundi(.23*hz)),false)
	note(actor.grounded,"actor not grounded after setup")
	return actor.grounded
func report()->void:
	# JSON cannot encode infinity; replace unused sentinels.
	for k in metric.keys():
		if metric[k] is float and is_inf(metric[k]):metric[k]=null
	print("DOOR_BOUNDARY ",JSON.stringify(metric))
func approach(case_name:String,from_side:float,leverage:float=.55,diagonal:float=0.,jumping:bool=false,pair_name:bool=false,pair_index:int=0)->void:
	if not await setup_case(case_name,pair_name,pair_index):return
	side=from_side
	var normal:=closed.basis.z.normalized()
	var across:=closed.basis.x.normalized()
	var start:=closed.origin+across*(leaf_shape.size.x*leverage)+normal*side*(1.60 if jumping else 1.25)
	if not await place(start):return
	phase="approach"
	var dir:=(-normal*side+across*diagonal).normalized()
	await move(dir,1.0)
	for i in roundi(1.7*hz):
		if jumping and i==roundi(.14*hz):await jump()
		await late.sampled;sample()
	stop()
	phase="return"
	await wait_ticks(roundi(3.0*hz))
	if leverage<.0:
		note(not metric.crossed,"crossed solid frame/wall")
		note(metric.frame_contacts>0,"no actual jamb contact")
		if metric.leaf_contacts==0:note(metric.angle<1.,"door moved with no leaf contact")
	else:
		note(metric.leaf_contacts>0,"no real leaf collision")
		note(metric.angle>8.,"did not move after physical contact")
		note(metric.parkour_ticks==0,"door falsely became parkour ledge")
		if not jumping and diagonal==0. and leverage>=.38 and leverage<=.68:note(metric.crossed,"failed to pass actual opening")
		if metric.angle>8.:note(signf(metric.signed_angle)==signf(side),"opened toward pusher")
		if metric.first_contact>=0 and metric.first_open>=0:note(metric.first_open>=metric.first_contact-1,"opened before any contact")
	note(metric.hinge_drift<.003 and metric.frame_drift<.003,"hinge/frame moved")
	note(metric.visual_rel_drift<.003,"visual leaf detached from collider")
	note(metric.actor_overlap==0,"physical capsule intersects leaf >15mm")
	report()
func blocker_box(at:Vector3,kind:String,turn:float=0.)->PhysicsBody3D:
	var floor:=floor_at(at)
	if kind!="static":
		# Actual authored Polygon crate, production collider. Reset home only
		# for the diagnostic starting placement, never during door motion.
		var r:=practice.get_node_or_null("DoorBlockerCrate") as RigidBody3D
		if r!=null and r.has_method("reset_home"):
			r.freeze=false
			r.home=Transform3D(Basis(Vector3.UP,turn),floor+Vector3.UP*.02);r.call("reset_home")
			metric.real_blocker=true
			return r
		note(false,"actual DoorBlockerCrate unavailable")
	var b:PhysicsBody3D
	if kind=="static":
		b=StaticBody3D.new();b.collision_layer=1;b.collision_mask=0
	else:
		var r:=RigidBody3D.new();r.mass=7.8;r.collision_layer=8;r.collision_mask=1|2|8|16;r.freeze=(kind=="standing");r.continuous_cd=true;b=r
	b.name="BoundaryObstacle_"+kind
	var c:=CollisionShape3D.new();var sh:=BoxShape3D.new();sh.size=Vector3(.32,.54,.32);c.shape=sh;b.add_child(c)
	var m:=MeshInstance3D.new();var mesh:=BoxMesh.new();mesh.size=sh.size;m.mesh=mesh;b.add_child(m)
	b.position=floor+Vector3.UP*.27;world.add_child(b)
	return b
func open_blocked()->void:
	if not await setup_case("opening_static_obstacle"):return
	side=1.
	var normal:=closed.basis.z.normalized()
	var across:=closed.basis.x.normalized()
	var start:=closed.origin+across*.52+normal*1.25
	if not await place(start):return
	# Genuine box standing inside positive-direction leaf sweep but clear
	# of the closed leaf and initial player capsule.
	var target:=closed.origin+closed.basis*(Vector3(cos(deg_to_rad(48.)),0,-sin(deg_to_rad(48.)))*.72)
	blocker=blocker_box(target,"static");blocker_start=blocker.global_position
	await wait_ticks(roundi(.15*hz),false)
	phase="opening_blocked";await move(-normal,1.)
	await wait_ticks(roundi(1.45*hz));stop()
	phase="blocked_close";await wait_ticks(roundi(.35*hz))
	note(metric.leaf_contacts>0,"no actual push contact")
	note(metric.angle>5. and metric.angle<82.,"leaf failed to open part way or swept through static obstacle")
	note(metric.blocked_ticks>0,"controller never reported obstruction")
	note(metric.block_overlap_ticks==0,"leaf overlapped real static blocker")
	blocker.queue_free();await process_frame
	phase="released";await wait_ticks(roundi(3.1*hz))
	note(metric.actor_overlap==0,"capsule overlap during blocked opening")
	report()
func close_blocked(kind:String)->void:
	if not await setup_case("closing_blocked_"+kind):return
	side=1.
	var normal:=closed.basis.z.normalized()
	var across:=closed.basis.x.normalized()
	var start:=closed.origin+across*.50+normal*1.25
	if not await place(start):return
	phase="open";await move(-normal,1.)
	for i in roundi(1.9*hz):
		await late.sampled;sample()
		if absf(door_angle(pose(leaf)))>80.:break
	stop();initial_open_angle=door_angle(pose(leaf))
	note(absf(initial_open_angle)>60.,"could not open sufficiently for close test")
	var mid:=deg_to_rad(initial_open_angle*.50)
	var target:=closed.origin+closed.basis*(Vector3(cos(mid),0,-sin(mid)))*(.76 if kind=="actor" else .84)
	# Start obstruction from a valid clear placement, no state writes
	# during the subsequent real auto-close and reopen/blocked cycle.
	if kind=="actor":
		if not await place(target):return
		actor_block_start=actor.global_position
		note(actual_body_gap(pose(leaf)*local_box,actor.global_position)>-.005,"invalid initial actor placement overlaps open leaf")
	else:
		if not await place(closed.origin+across*.50+normal*1.85):return
		blocker=blocker_box(target,kind,closed.basis.get_euler().y+mid)
		await wait_ticks(roundi(.25*hz),false)
		if kind=="standing" and blocker is RigidBody3D:blocker.freeze=true
		blocker_start=blocker.global_position
	phase="blocked_close";await wait_ticks(roundi(3.2*hz))
	note(metric.close_blocked_ticks>0,"door never reported blocked while attempting return")
	note(metric.close_min_angle>3.,"door closed through occupied sweep")
	if kind=="actor":
		note(metric.close_min_gap>-.015,"closing leaf overlapped stationary capsule")
		note(metric.close_actor_delta<.08,"closing leaf pushed/crushed stationary actor")
		if not await place(closed.origin+across*.50+normal*1.9):return
	else:
		note(metric.block_overlap_ticks==0,"closing leaf overlapped object")
		if kind=="standing":note(metric.blocker_motion<.01,"door moved immovable object")
		blocker.queue_free();await process_frame
	phase="released";await wait_ticks(roundi(5.5*hz))
	metric.released_sleeping=leaf.call("get_debug_state").get("sleeping",false)
	note(metric.released_final_angle<.15 and metric.released_sleeping,"did not close after clearing obstruction")
	note(metric.frame_drift<.003 and metric.hinge_drift<.003,"frame or hinge moved")
	report()
func run()->void:
	var args:=OS.get_cmdline_user_args()
	prefix=args[0];hz=int(args[1]);only_case=args[2] if args.size()>2 else "";compact=hz!=60 or (args.size()>3 and args[3]=="compact")
	Engine.physics_ticks_per_second=hz;root.size=Vector2i(1280,720)
	late.process_priority=999;root.add_child(late)
	out=FileAccess.open(prefix+".jsonl",FileAccess.WRITE)
	if not compact:bonefile=FileAccess.open(prefix+".bin",FileAccess.WRITE)
	for c in ["single_from_plus","single_from_minus","single_latch_diagonal","single_hinge_frame","single_jump_plus","single_jump_minus","double_left","double_right","opening_static_obstacle","closing_blocked_actor","closing_blocked_standing","closing_blocked_dynamic"]:
		if only_case!="" and only_case!=c:continue
		match c:
			"single_from_plus":await approach(c,1.)
			"single_from_minus":await approach(c,-1.)
			"single_latch_diagonal":await approach(c,1.,.80,-.17)
			"single_hinge_frame":await approach(c,1.,-.24)
			"single_jump_plus":await approach(c,1.,.55,0.,true)
			"single_jump_minus":await approach(c,-1.,.55,0.,true)
			"double_left":await approach(c,1.,.60,0.,false,true,0)
			"double_right":await approach(c,-1.,.60,0.,false,true,1)
			"opening_static_obstacle":await open_blocked()
			"closing_blocked_actor":await close_blocked("actor")
			"closing_blocked_standing":await close_blocked("standing")
			"closing_blocked_dynamic":await close_blocked("dynamic")
	if not compact:bonefile.close()
	out.close()
	if is_instance_valid(world):stop();world.queue_free();await process_frame
	print("RC10 DOOR BOUNDARY hz=",hz," frames=",frame_id," failures=",failures)
	quit(0 if failures==0 else 1)
