extends SceneTree
# Actual World + real touch button and pedal dispatch. Reset_vehicle is used
# between independent fixtures, not to set speed or during the maneuver.
const HOST=preload("res://game/World.tscn")
var h:Node3D
var a:Node3D
var body:RigidBody3D
var checks:=0
var failures:=0
var model:=""
var commit_witness:Dictionary={}
func on_state(state:String):
 # Same synchronous state_changed signal emitted by _finish_exit, before
 # another chassis integration. A later physics_frame can already contain
 # the next Jolt angular/linear sample, especially on turning cars.
 if state!="foot" or not is_instance_valid(a) or not a._unattended_coast:return
 var foot:Vector3=h.player.global_position
 var side:Vector3=body.global_basis.x*float(h.session.access_side);side.y=0.;side=side.normalized()
 commit_witness={"foot":foot,"player_v":h.player.velocity,"car_v":body.linear_velocity,
  "angular":body.angular_velocity,"com":body.to_global(body.center_of_mass),"out":side,"opacity":h.session.fade.color.a}
func _initialize():go.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
 await process_frame
func check(ok:bool,label:String,data:Dictionary={}):
 checks+=1;failures+=int(not ok)
 print("PASS " if ok else "FAIL ",model," ",label," ",data)
func at(b:Button)->Vector2:return b.get_global_transform_with_canvas()*(b.size*.5)
func pedal(i:int)->Vector2:return h.driver.buttons.get_global_transform_with_canvas()*h.driver.regions[i].get_center()
func touch(id:int,point:Vector2,down:bool,emu:=false):
 var e:=InputEventScreenTouch.new()
 e.index=id;e.position=point;e.pressed=down;root.push_input(e,true)
 if emu:
  var m:=InputEventMouseButton.new()
  m.device=InputEvent.DEVICE_ID_EMULATION;m.position=point;m.button_index=MOUSE_BUTTON_LEFT;m.pressed=down;root.push_input(m,true)
func tap(emu:=false):
 var point:=at(h.hud.interaction)
 touch(53,point,true,emu);await ticks(3);touch(53,point,false,emu)
func wait_state(wanted:String,n:int)->bool:
 for i in n:
  if h.session.state==wanted:return true
  await physics_frame
 return false
func planar(v:Vector3)->float:return Vector2(v.x,v.z).length()
func board()->bool:
 var p:Vector3=a.access_point(-1)
 var feet:Vector3=h.session.floor_feet_at(p,false)
 if not feet.is_finite():feet=p
 h.player.reset_to(feet)
 h.player.reset_physics_interpolation()
 await ticks(35)
 await tap(true)
 var ok:=await wait_state("drive",550)
 check(ok and h.session.car==a,"actual board")
 if ok:
  h.driver.force_touch=true;h.driver._refresh()
  await ticks(20)
 return ok
func prepare(occupied:bool)->bool:
 if not occupied:
  # Fixture only between runs; clears prior unattended coast with real reset.
  a.reset_at(Transform3D(Basis.IDENTITY,Vector3(0,.15,0)))
  await ticks(100)
  if not await board():return false
 else:
  body.reset_vehicle(Transform3D(Basis.IDENTITY,Vector3(0,.15,0)))
  await ticks(100)
 return true
func accelerate(kmh:float,reverse:=false)->bool:
 var goal:=kmh/3.6
 var p:=pedal(3 if reverse else 2)
 touch(42,p,true)
 for i in 900:
  if planar(body.linear_velocity)>=goal:break
  await physics_frame
 touch(42,p,false)
 await ticks(2)
 return absf(planar(body.linear_velocity)-goal)<.65
func obstacle(side:int,advance:float)->StaticBody3D:
 var b:=StaticBody3D.new();b.collision_layer=8;b.collision_mask=0
 var c:=CollisionShape3D.new();c.shape=BoxShape3D.new();c.shape.size=Vector3(.58,1.4,.65)
 b.add_child(c);h.add_child(b)
 b.global_position=a.access_point(side)+Vector3.UP*.7+body.linear_velocity*advance
 return b
func motion_trial(kmh:float,reverse:=false,emu:=false,turn:=false):
 if not await prepare(h.session.state=="drive"):return
 check(await accelerate(kmh,reverse),"real pedal target "+str(kmh)+" km/h",{"speed":planar(body.linear_velocity)*3.6,"gear":body.gear,"reverse":reverse})
 if turn:
  touch(55,pedal(1),true,emu);await ticks(19);touch(55,pedal(1),false,emu)
  check(absf(body.angular_velocity.y)>.05,"actual turning body, angular point velocity witness",{"w":body.angular_velocity})
 var start_v:=body.linear_velocity
 var start_pos:=body.global_position
 var seen:=false;var stayed_owned:=true;var stayed_hidden:=true;var max_delta:=0.;var prior_v:=body.linear_velocity
 commit_witness.clear()
 await tap(emu)
 for i in 75:
  var cur_v:=body.linear_velocity
  max_delta=maxf(max_delta,cur_v.distance_to(prior_v));prior_v=cur_v
  if h.session.state=="exit":
   seen=true;stayed_owned=stayed_owned and a.get_driver_owner()==h.session
   stayed_hidden=stayed_hidden and not h.player.rig.visible and h.player.collision_layer==0
  if h.session.state=="foot":break
  await physics_frame
 var ok:bool=h.session.state=="foot"
 check(ok and seen and stayed_owned and stayed_hidden and h.session.fade.color.a>=.999,"moving conceal/opaque commit",{"speed":planar(body.linear_velocity)*3.6,"state":h.session.state,"requested":kmh})
 if not ok:return
 check(not commit_witness.is_empty(),"synchronous actual commit signal observed")
 if commit_witness.is_empty():return
 var v:Vector3=commit_witness.player_v
 var omega:Vector3=commit_witness.angular
 var expected:Vector3=commit_witness.car_v+omega.cross(Vector3(commit_witness.foot)-Vector3(commit_witness.com))+Vector3(commit_witness.out)*h.session.MOVING_EXIT_LATERAL
 var error:=v.distance_to(expected)
 check(error<.005 and planar(v)>maxf(.6,planar(start_v)*.6),"actual same-tick COM point velocity inherited",{"error_mps":error,"driver_v":v,"expected_v":expected,"car_v":commit_witness.car_v,"omega":omega,"first_next_frame_v":h.player.velocity})
 check(max_delta<1.6 and planar(body.linear_velocity)>planar(start_v)*.65 and a._unattended_coast and not a.is_occupied() and not body.sleeping and body.throttle<.001 and body.brake<.001 and body.handbrake<.001,"unattended coast, no instant brake/stop/teleport",{"jump_mps":max_delta,"speed_before":planar(start_v),"speed_at_exit":planar(body.linear_velocity),"travel":body.global_position.distance_to(start_pos)})
 var feet:Vector3=h.player.global_position
 var q:=PhysicsShapeQueryParameters3D.new();q.shape=h.player.body_shape;q.transform=Transform3D(Basis.IDENTITY,feet+h.player.CENTER)
 q.collision_mask=25;q.exclude=[h.player.get_rid()]
 var clear:=h.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()
 check(clear and h.player.get_parent()==h and h.player.rig.visible and h.player.collision_layer==2 and h.player.collision_mask==25 and root.get_camera_3d()==h.player.camera,"capsule outside actual car/world; rig/owner/camera restored",{"foot":feet,"side":h.session.access_side})
 await ticks(15)
 var moved:float=h.player.global_position.distance_to(feet)
 check(moved>.06 and h.player.global_position.is_finite(),"existing player motion carries momentum",{"moved_m":moved,"v_after":h.player.velocity})
func blocked_trial():
 if not await prepare(h.session.state=="drive"):return
 check(await accelerate(10.),"blocked trial real speed")
 var b:StaticBody3D=obstacle(-1,.03)
 var c:StaticBody3D
 if a.access_sides().has(1):c=obstacle(1,.03)
 # Pause only the synthetic blocker position update, never vehicle movement.
 await physics_frame
 await tap()
 await ticks(4)
 check(h.session.state=="drive" and a.get_driver_owner()==h.session and not a._unattended_coast,"both actual available sides obstructed; owner retained")
 b.free();if c:c.free()
 await ticks(5)
 # New blocker after a valid fade starts must cancel instead of committing.
 await tap(true)
 var started:=await wait_state("exit",25)
 check(started,"moving fade starts after clear sides")
 if not started:return
 b=obstacle(h.session.access_side,.03)
 await ticks(2)
 check(h.session.state=="drive" and a.get_driver_owner()==h.session and not a._exit_coast and not h.player.rig.visible,"new obstruction during fade cancels safely")
 b.free()
 await ticks(16)
func modal_trial():
 if not await prepare(h.session.state=="drive"):return
 check(await accelerate(10.),"modal trial real moving speed")
 await tap()
 if not await wait_state("exit",25):
  check(false,"modal trial starts moving exit");return
 # Invoke same host pause lifecycle used by the actual settings menu.
 h.pause_game(true);await process_frame
 check(h.session.state=="drive" and a.get_driver_owner()==h.session and not a._exit_coast and not h.session.fade.visible and not h.player.rig.visible,"modal cancels uncommitted moving exit")
 h.pause_game(false);await ticks(12)
 check(h.session.state=="drive" and h.driver.enabled,"resume retains existing driver without delayed exit")
func cap_trial():
 if not await prepare(h.session.state=="drive"):return
 check(await accelerate(85.),"actual speed beyond temporary motion envelope",{"kmh":planar(body.linear_velocity)*3.6})
 await tap();await ticks(15)
 check(h.session.state=="drive" and a.get_driver_owner()==h.session and not a._exit_coast,"overspeed leaves driver seated; no unsafe placeholder jump")
func go():
 for m in ["Sport","Hatch","Offroad"]:
  model=m;h=HOST.instantiate();h.hatch=m=="Hatch";h.offroad=m=="Offroad";root.add_child(h)
  await ticks(150)
  a=null
  for candidate in h.session.vehicles:
   if candidate.body.name==m:a=candidate;break
  if a==null:check(false,"missing model");break
  body=a.body
  h.session.state_changed.connect(on_state)
  if not await board():break
  h.select_map(1);await ticks(60)
  await motion_trial(5.,false,false)
  await motion_trial(20.,false,true)
  await motion_trial(45.,false,false)
  await motion_trial(10.,true,true)
  await motion_trial(20.,false,true,true)
  await blocked_trial()
  await modal_trial()
  if m=="Sport":await cap_trial()
  h.vehicle_audio.bind_vehicle(null);h.queue_free();await ticks(10)
 print("RC7 MOVING EXIT ",checks-failures,"/",checks," failures=",failures)
 quit(failures)
