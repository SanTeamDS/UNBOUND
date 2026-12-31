extends SceneTree
# Independent actual World / Polygon raw viewport touch witness.
# Door leaf geometry is discovered from the real scene; only explicit
# starting placements and a labeled real swept blocker are test fixtures.
# No door angle, impulse, player velocity, movement or pose is injected.
class Watch extends Node:
 var cb:Callable
 func _process(_dt:float):cb.call()
var w
var p
var sk:Skeleton3D
var display
var label:=""
var t:=0
var frame:=0
var joy:Vector2
var jump_at:Vector2
var stick_on:=false
var jump_on:=false
var output:FileAccess
var bonefile:FileAccess
var physics:FileAccess
var summary:FileAccess
var qp:PhysicsShapeQueryParameters3D
var camera_q:PhysicsShapeQueryParameters3D
var leaves:Array[AnimatableBody3D]=[]
var closed:Dictionary={}
var leaf_shapes:Dictionary={}
var prims:Array[Node3D]=[]
var tracked:AnimatableBody3D
var active_root:Node3D
var frame_radius:=1.6
var errors:=0
var prefix:String
func _initialize():run.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
func v(a:Vector3)->Array:return [a.x,a.y,a.z]
func tr12(t0:Transform3D)->Array:return v(t0.basis.x)+v(t0.basis.y)+v(t0.basis.z)+v(t0.origin)
func twelve(t0:Transform3D,b:PackedFloat32Array):
 for q in [t0.basis.x,t0.basis.y,t0.basis.z,t0.origin]:b.append(q.x);b.append(q.y);b.append(q.z)
func check(ok:bool,msg:String):
 if not ok:errors+=1;printerr("DOOR FAIL ",msg)
func touch(id:int,at:Vector2,down:bool):
 var e:=InputEventScreenTouch.new()
 e.index=id;e.position=at;e.pressed=down;root.push_input(e,true)
func drag(id:int,at:Vector2,rel:Vector2):
 var e:=InputEventScreenDrag.new()
 e.index=id;e.position=at;e.relative=rel;root.push_input(e,true)
func move(mag:float):
 if absf(mag)<.001:
  if stick_on:touch(11,joy,false)
  stick_on=false;return
 if not stick_on:touch(11,joy,true);stick_on=true
 var step:=Vector2(0,-signf(mag)*(7.+absf(mag)*63.))
 drag(11,joy+step,step)
func jump(d:bool):
 if d!=jump_on:touch(12,jump_at,d);jump_on=d
func all_leaves()->Array[AnimatableBody3D]:
 var result:Array[AnimatableBody3D]=[]
 for node in get_nodes_in_group("push_door_leaf"):
  if node is AnimatableBody3D and node.is_inside_tree() and not node.is_queued_for_deletion():result.append(node)
 return result
func shape_of(leaf:AnimatableBody3D)->CollisionShape3D:
 for c in leaf.find_children("*","CollisionShape3D",true,false):
  if c.shape is BoxShape3D and not c.disabled:return c
 return null
func find_root(leaf:AnimatableBody3D)->Node3D:
 # The actual prefab root contains a static frame and one or two real leaves.
 var n:Node3D=leaf
 for i in 4:
  if n.get_node_or_null("Frame")!=null:return n
  if not n.get_parent() is Node3D:break
  n=n.get_parent()
 return leaf.get_parent()
func collect()->bool:
 leaves=all_leaves();closed.clear();leaf_shapes.clear();prims.clear()
 for leaf in leaves:
  var s:=shape_of(leaf)
  if s==null:check(false,"missing leaf collision: "+str(leaf.get_path()));return false
  var owner:=find_root(leaf)
  if owner not in prims:prims.append(owner)
  closed[leaf.get_instance_id()]=leaf.transform
  leaf_shapes[leaf.get_instance_id()]=s
  print("DOOR_DISCOVER ",JSON.stringify({"leaf":str(leaf.get_path()),"owner":str(owner.get_path()),"root_position":v(owner.global_position),"local_hinge":v(leaf.position),"leaf_transform":tr12(leaf.global_transform),"shape_transform":tr12(s.global_transform),"size":v(s.shape.size),"layer":leaf.collision_layer,"mask":leaf.collision_mask}))
 return leaves.size()==4 and prims.size()==3
func angle(leaf:AnimatableBody3D)->float:
 var old:Transform3D=closed[leaf.get_instance_id()]
 var relative:=old.basis.inverse()*leaf.basis
 return rad_to_deg(relative.get_euler().y)
func angles()->Dictionary:
 var result={}
 for leaf in leaves:
  if is_instance_valid(leaf):result[str(leaf.get_path())]=angle(leaf)
 return result
func is_closed()->bool:
 for leaf in leaves:
  if is_instance_valid(leaf) and absf(angle(leaf))>1.0:return false
 return true
func true_shape_contact()->Dictionary:
 # Slightly inset actual character capsule: ignore mere surface tangency.
 # Report all actual blockers, including leaf; no filtering from gameplay.
 qp.transform=Transform3D(Basis.IDENTITY,p.global_position+Vector3.UP*.9)
 var hits:Array=p.get_world_3d().direct_space_state.intersect_shape(qp,16)
 var doors:=0;var frame_hits:=0
 for h in hits:
  var n=h.get("collider")
  if n is Node and n.is_in_group("push_door_leaf"):doors+=1
  if n is Node and str(n.get_path()).contains("DoorPractice") and not n.is_in_group("push_door_leaf"):frame_hits+=1
 return {"leaf":doors,"frame":frame_hits}
func camera_hits()->int:
 camera_q.transform=Transform3D(Basis.IDENTITY,p.camera.global_position)
 var a=p.get_world_3d().direct_space_state.intersect_shape(camera_q,16)
 var n:=0
 for h in a:
  var c=h.get("collider")
  if c is Node and str(c.get_path()).contains("DoorPractice"):n+=1
 return n
func setup_mesh():
 var f:=FileAccess.open(prefix+"/mesh.bin",FileAccess.WRITE)
 var m:Dictionary={"meshes":[],"bones":[]}
 for i in sk.get_bone_count():m.bones.append(String(sk.get_bone_name(i)))
 for n in display.find_children("*","MeshInstance3D",true,false):
  if not n.is_visible_in_tree() or n.skin==null:continue
  var ids:=PackedInt32Array();var bind:=PackedFloat32Array()
  for i in n.skin.get_bind_count():
   var j=sk.find_bone(n.skin.get_bind_name(i))
   if j<0:j=n.skin.get_bind_bone(i)
   assert(j>=0);ids.append(j);twelve(n.skin.get_bind_pose(i),bind)
  var e={"name":str(n.name),"ids":Array(ids),"bind":Array(bind),"surfaces":[]}
  for i in n.mesh.get_surface_count():
   var a=n.mesh.surface_get_arrays(i)
   var vv:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var ii:PackedInt32Array=a[Mesh.ARRAY_BONES];var ww:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
   var off=f.get_position();f.store_buffer(vv.to_byte_array());f.store_buffer(ii.to_byte_array());f.store_buffer(ww.to_byte_array());e.surfaces.append([vv.size(),int(ii.size()/float(vv.size())),off])
  m.meshes.append(e)
 f.close();var js:=FileAccess.open(prefix+"/mesh.json",FileAccess.WRITE);js.store_string(JSON.stringify(m));js.close()
func sample():
 if label.is_empty() or not is_instance_valid(active_root):return
 var c:=0
 for n in display.find_children("*","MeshInstance3D",true,false):
  if n.is_visible_in_tree() and n.skin!=null:c+=1
 var boxes:Array=[]
 for leaf in leaves:
  if not is_instance_valid(leaf) or find_root(leaf)!=active_root:continue
  var s:CollisionShape3D=leaf_shapes.get(leaf.get_instance_id())
  if not is_instance_valid(s):continue
  if p.global_position.distance_to(Vector3(s.global_position.x,p.global_position.y,s.global_position.z))>frame_radius:continue
  boxes.append({"id":str(leaf.get_path()),"pose":tr12(s.global_transform),"render_pose":tr12(leaf.get_global_transform_interpolated()*s.transform),"size":v(s.shape.size),"angle":angle(leaf)})
 # Full weighted skin only near actual leaf; every chosen render frame retained.
 var sampled:=not boxes.is_empty()
 var b_id:=-1
 if sampled:
  var a:=PackedFloat32Array()
  for i in sk.get_bone_count():twelve(sk.global_transform*sk.get_bone_global_pose(i),a)
  b_id=int(bonefile.get_position()/(sk.get_bone_count()*12*4))
  bonefile.store_buffer(a.to_byte_array())
 var row={"case":label,"t":t,"frame":frame,"bones_index":b_id,"skin_display_delta":tr12(sk.get_global_transform_interpolated()*sk.global_transform.affine_inverse()),"p":v(p.global_position),"v":v(p.velocity),"phase":p.parkour_progress,"action":p.action,"ground":p.grounded,"path":not p._parkour_points.is_empty(),"hang":p._air_hanging,"camera":v(p.camera.global_position),"camera_door_overlap":camera_hits(),"skin":c,"original_visible":p.rig.character_mesh.is_visible_in_tree(),"boxes":boxes}
 output.store_line(JSON.stringify(row));frame+=1
func capture_physics()->Dictionary:
 var contacts:Array=[];var leaf_contact:=false
 var door_debug:Dictionary={}
 for leaf in leaves:
  if is_instance_valid(leaf) and leaf.has_method("get_debug_state"):door_debug[str(leaf.get_path())]=leaf.get_debug_state()
 for i in p.get_slide_collision_count():
  var col:KinematicCollision3D=p.get_slide_collision(i)
  # Jolt may return floor as primary and genuine door as another subcontact
  # in the SAME KinematicCollision3D. Observe every contact, as the solver does.
  for j in col.get_collision_count():
   var node=col.get_collider(j)
   if node is Node and node.is_in_group("push_door_leaf"):leaf_contact=true
   contacts.append({"name":str(node.get_path()) if node is Node else str(node),"normal":v(col.get_normal(j)),"point":v(col.get_position(j))})
 var g:Dictionary=p._air_grip
 var owner=g.get("owner")
 var support_leaf:bool=owner is Node and owner.is_in_group("push_door_leaf")
 var row={"case":label,"t":t,"p":v(p.global_position),"v":v(p.velocity),"visual_v":v(p._visual_velocity),"action":p.action,"ground":p.grounded,"phase":p.parkour_progress,"hanging":p._air_hanging,"path":not p._parkour_points.is_empty(),"caught":g.get("caught",false),"caught_door":g.get("caught",false) and support_leaf,"grip_owner":str(owner.get_path()) if owner is Node else str(owner),"jump_active":p._jump_active,"jump_held":jump_on,"move_input":v(Vector3(p._move.x,0,p._move.y)),"angles":angles(),"door_debug":door_debug,"leaf_contact":leaf_contact,"contacts":contacts,"overlap":true_shape_contact(),"camera_overlap":camera_hits()}
 physics.store_line(JSON.stringify(row));return row
func initial(on:Vector3,axis:Vector3)->bool:
 label="";move(0);jump(false);w.controls._clear_gameplay();p.clear_controls();await ticks(4)
 var hit=p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(on+Vector3.UP*.30,on-Vector3.UP*.45,1|32,[p.get_rid()]))
 if hit.is_empty() or absf(hit.position.y-on.y)>.15:
  printerr("FIXTURE FLOOR FAIL ",on," ",hit);return false
 if not p.reset_to(hit.position):return false
 var yaw:=atan2(-axis.x,-axis.z)
 p.set_camera_angles(yaw,.2);await ticks(20);await process_frame;p.set_camera_angles(yaw,.2)
 w.controls.visible=true;joy=w.controls._default_joy();jump_at=w.controls.buttons.jump
 return p.grounded
func wait_close(door:Node3D)->bool:
 label="";move(0);jump(false);w.controls._clear_gameplay();p.clear_controls()
 # Position far from all swept leaves only as initial fixture for the next trial.
 var far:=door.global_position+door.global_basis.z*3.1
 if not await initial(far,-door.global_basis.z):return false
 for i in 420:
  if is_closed():return true
  await physics_frame
 return false
func route(leaf:AnimatableBody3D,side:int,mag:float,kind:String,block:Node3D=null):
 active_root=find_root(leaf);tracked=leaf
 if not await wait_close(active_root):
  check(false,"door did not return before route "+str(leaf.get_path()));return
 var normal:=active_root.global_basis.z.normalized()
 var axis:Vector3=-normal*float(side)
 var s:CollisionShape3D=leaf_shapes.get(leaf.get_instance_id())
 var center:=Vector3(s.global_position.x,active_root.global_position.y,s.global_position.z)
 var gap:=1.9 if mag>.6 else 1.45
 if kind=="witness-no-input":gap=.48
 # At .70 m the header catches the capsule first. Keep that route,
 # and start close enough for a separate airborne hit on the leaf.
 if kind.begins_with("jump"):gap={"jump":1.1,"jump-header":.70,"jump-near":.40}[kind]
 var start:=center-axis*gap
 if not await initial(start,axis):
  check(false,"route initial floor "+str(start));return
 label=str(active_root.name)+"-"+str(leaf.name)+"-side"+str(side)+"-"+kind
 var base:=angle(leaf);var expected_sign:=float(side)*signf(leaf.global_basis.x.dot(active_root.global_basis.x));var opening_sign_ok:=true;var first_open:=-1;var first_contact:=-1;var max_open:=0.;var leaf_contacts:=0;var deep_overlap:=0;var frame_overlap:=0;var lens_overlap:=0;var air_door_grip:=0;var leaf_air_contact:=0
 var passed:=false;var crossed_at:=-1;var release_tick:=-1;var return_tick:=-1;var early_open:=false;var jumped:=false;var ground_before:bool=p.grounded
 var peak_speed:=0.;var max_step:=0.;var prev:Vector3=p.global_position
 var seen_door_motion:=false;var blocked_ticks:=0
 var no_input:=kind=="witness-no-input"
 if not no_input and not kind.begins_with("jump"):move(mag)
 if kind.begins_with("jump"):
  move(mag);await ticks(2);jump(true);jumped=true
 var max_ticks:=280 if kind!="witness-no-input" else 80
 if kind=="blocked":max_ticks=200
 for i in max_ticks:
  t=i
  if jumped and i==8:jump(false)
  await physics_frame
  var r:=capture_physics();var theta:=angle(leaf);var abs_theta:=absf(theta-base)
  if r["leaf_contact"]:
   leaf_contacts+=1
   if first_contact<0:first_contact=i
   if not r["ground"]:leaf_air_contact+=1
  if abs_theta>.25 and first_open<0:
   first_open=i;early_open=(first_contact<0);opening_sign_ok=signf(theta-base)==expected_sign
  max_open=maxf(max_open,abs_theta);seen_door_motion=seen_door_motion or abs_theta>.25
  if leaf.has_method("is_blocked") and leaf.is_blocked():blocked_ticks+=1
  deep_overlap+=r["overlap"]["leaf"];frame_overlap+=r["overlap"]["frame"];lens_overlap+=r["camera_overlap"];air_door_grip+=int(r["caught_door"] or r["hanging"] or r["path"])
  peak_speed=maxf(peak_speed,Vector2(p.velocity.x,p.velocity.z).length());max_step=maxf(max_step,p.global_position.distance_to(prev));prev=p.global_position
  var advance:float=(p.global_position-center).dot(axis)
  if advance>.65 and p.grounded and not passed:
   passed=true;crossed_at=i
  if passed and kind!="blocked" and release_tick<0 and advance>1.35:
   move(0);release_tick=i
  if passed and kind!="blocked" and release_tick>=0:
   if absf(theta)<1.0 and first_open>=0 and i>release_tick+30:
    return_tick=i;break
  if no_input and abs_theta>.25:break
  if kind.begins_with("jump") and jumped and not p._jump_active and p.grounded and first_open<0 and i>90:move(0);break
 # If no opening yet, preserve direct contact/block metrics. If crossed,
 # give sufficient actual time to return while actor stays off the swing.
 move(0);jump(false)
 if kind!="blocked" and not no_input and passed and return_tick<0:
  for i in 260:
   t=max_ticks+i;await physics_frame
   var r:=capture_physics();deep_overlap+=r["overlap"]["leaf"];frame_overlap+=r["overlap"]["frame"];lens_overlap+=r["camera_overlap"]
   if absf(angle(leaf))<1.0:return_tick=t;break
 var result={"case":label,"side":side,"kind":kind,"initial_ground":ground_before,"passed":passed,"crossed_tick":crossed_at,"first_contact":first_contact,"first_open":first_open,"early_open":early_open,"opens_away":opening_sign_ok,"peak_angle_deg":max_open,"leaf_contact_ticks":leaf_contacts,"leaf_air_contact":leaf_air_contact,"blocked_ticks":blocked_ticks,"release_tick":release_tick,"return_tick":return_tick,"final_angle_deg":angle(leaf),"capsule_deep_overlap_samples":deep_overlap,"frame_deep_overlap_samples":frame_overlap,"camera_door_overlap_samples":lens_overlap,"door_parkour_samples":air_door_grip,"max_actual_speed":peak_speed,"max_root_step_m":max_step,"final":v(p.global_position)}
 print("DOOR_ROUTE ",JSON.stringify(result));summary.store_line(JSON.stringify(result))
 check(air_door_grip==0,label+" no door grab/path")
 check(deep_overlap==0,label+" no inset capsule intersect leaf")
 check(lens_overlap==0,label+" no camera door penetration")
 check(frame_overlap==0,label+" no inset capsule intersect door frame/wall")
 if no_input:check(max_open<.25,label+" no proximity opening")
 if kind=="walk" or kind=="run" or kind.begins_with("jump"):
  check(passed,label+" actor did not pass")
  check(first_contact>=0 and first_open>=first_contact,label+" actual physical contact before motion")
  check(max_open>20.0,label+" meaningful open angle")
  check(opening_sign_ok,label+" opens away from incoming player")
  check(return_tick>=0 or absf(angle(leaf))<1.0,label+" return to closed")
 if kind=="jump-near":check(leaf_air_contact>0,label+" real airborne leaf contact, no false grip")
 if kind=="blocked":
  check(not passed,label+" physically blocked leaf cannot be crossed")
  check(blocked_ticks>0,label+" actual sweep obstruction witnessed")
 label=""
func make_blocker(leaf:AnimatableBody3D,side:int)->StaticBody3D:
 # Only a controlled diagnostic: place a real short box inside the opening
 # swing arc, away from the closed plane and direct approach.
 var sh:=shape_of(leaf);var root_d:=find_root(leaf);var normal:=root_d.global_basis.z.normalized()
 var arm:=sh.global_position-leaf.global_position;arm.y=0.
 var axis:=arm.normalized()
 var swing:=Basis(Vector3.UP,deg_to_rad(38.*float(side)*signf(axis.dot(root_d.global_basis.x))))*axis
 var center:Vector3=leaf.global_position+swing*(sh.shape.size.x*.78)
 center.y=root_d.global_position.y+.72
 var b:=StaticBody3D.new();b.name="QA_ActualDoorSwingBlocker";b.position=center;b.collision_layer=1;b.collision_mask=0
 var c:=CollisionShape3D.new();var box:=BoxShape3D.new();box.size=Vector3(.32,.90,.32);c.shape=box;b.add_child(c);w.add_child(b)
 return b
func run():
 prefix=OS.get_cmdline_user_args()[0];DirAccess.make_dir_recursive_absolute(prefix)
 output=FileAccess.open(prefix+"/render.jsonl",FileAccess.WRITE);bonefile=FileAccess.open(prefix+"/bones.bin",FileAccess.WRITE);physics=FileAccess.open(prefix+"/physics.jsonl",FileAccess.WRITE);summary=FileAccess.open(prefix+"/summary.jsonl",FileAccess.WRITE)
 root.size=Vector2i(1280,720);w=load("res://game/World.tscn").instantiate();root.add_child(w);p=w.player;await ticks(65)
 # No new doors in city; map2 own actual training placement only.
 check(all_leaves().size()==0,"no Polygon door instance in City")
 w.select_map(2);await ticks(80)
 check(collect(),"Polygon wood, single glass and double glass doors")
 if leaves.size()!=4:quit(2);return
 var display0=p.rig.body.get_node_or_null("DenimDisplay");display=display0;sk=display.skeleton;setup_mesh()
 qp=PhysicsShapeQueryParameters3D.new();var cap:=CapsuleShape3D.new();cap.radius=.312;cap.height=1.784;qp.shape=cap;qp.collision_mask=1|8|16|64;qp.exclude=[p.get_rid()]
 camera_q=PhysicsShapeQueryParameters3D.new();var sphere:=SphereShape3D.new();sphere.radius=.10;camera_q.shape=sphere;camera_q.collision_mask=1|8|16|64;camera_q.exclude=[p.get_rid()]
 var obs=Watch.new();obs.process_priority=900;obs.cb=sample;root.add_child(obs)
 var ordered:Array[AnimatableBody3D]=leaves.duplicate()
 ordered.sort_custom(func(a,b):return str(a.get_path())<str(b.get_path()))
 var single:AnimatableBody3D
 for leaf in ordered:
  if find_root(leaf).name=="SingleDoor":single=leaf
  else:check(leaf.has_node("LeafVisual/Glazing"),"glass pane on "+str(leaf.get_path()))
 if single==null:check(false,"actual single door path");quit(2);return
 await route(single,1,0.,"witness-no-input")
 for leaf in ordered:
  for side in [1,-1]:
   await route(leaf,side,.42,"walk")
   await route(leaf,side,1.0,"run")
 # Jump against actual single from both sides: no fake airborne latch.
 for side in [1,-1]:
  await route(single,side,1.,"jump")
  await route(single,side,1.,"jump-header")
  await route(single,side,1.,"jump-near")
 # Real static obstruction in the actual door's swing. Remove only this test box.
 for side in [1,-1]:
  active_root=find_root(single)
  await wait_close(active_root)
  var blocker:=make_blocker(single,side);await ticks(3)
  await route(single,side,.42,"blocked",blocker)
  blocker.queue_free();await ticks(4)
  label="blocked-release-side"+str(side);t=0;move(-.42)
  for i in 90:
   t=i;await physics_frame;capture_physics()
  move(0)
  var closed_after:=false
  for i in 420:
   t=90+i;await physics_frame
   capture_physics()
   if is_closed():closed_after=true;break
  print("DOOR_BLOCKER_CLEAR ",JSON.stringify({"side":side,"closed":closed_after,"angle":angle(single),"feet":v(p.global_position),"ticks":t}))
  check(closed_after,"door returns after real blocker cleared and actual walk-back")
 label="";move(0);jump(false);w.controls._clear_gameplay();p.clear_controls()
 # actual map detach/re-enter lifecycle; no stale leaves retained.
 w.select_map(0);await ticks(90);check(all_leaves().size()==0,"Polygon leaves detach when switching city")
 w.select_map(2);await ticks(90);check(collect(),"Polygon leaves recreated once")
 check(is_closed(),"recreated leaves closed")
 print("RC10 DOOR WORLD infrastructure and gates ",errors)
 output.close();bonefile.close();physics.close();summary.close();obs.queue_free();w.queue_free();await process_frame;quit(int(errors>0))
