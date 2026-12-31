extends SceneTree
# Headless GUI witness: Viewport.push_input uses the actual raw touch
# event path and actual button rects; no direct interact/seat calls.
var host
var fails:=0
var checks:=0
func _initialize():go.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
func check(ok:bool,label:String):
 checks+=1;print("PASS " if ok else "FAIL ",label)
 fails+=int(not ok)
func side_pose(adapter,side:int,offset:=Vector3.ZERO):
 var a:Vector3=adapter.access_point(side)+adapter.body.global_basis*offset
 a.y=.025
 host.player.reset_to(a)
 host.player.set_camera_angles(PI,.20)
 host.player.reset_physics_interpolation()
 await ticks(28)
 host.controls.visible=true
func touch(id:int,position:Vector2,down:bool,emulated:=false):
 var e:=InputEventScreenTouch.new()
 e.index=id;e.position=position;e.pressed=down
 root.push_input(e,true)
 if emulated:
  var m:=InputEventMouseButton.new()
  m.device=InputEvent.DEVICE_ID_EMULATION;m.position=position;m.button_index=MOUSE_BUTTON_LEFT;m.pressed=down
  root.push_input(m,true)
func tap_button(id:int,emulated:=false):
 var pos:Vector2=host.hud.interaction.get_global_transform_with_canvas()* (host.hud.interaction.size*.5)
 touch(id,pos,true,emulated)
 await process_frame
 touch(id,pos,false,emulated)
 await process_frame
func wait_state(value:String,seconds:float)->bool:
 for i in int(seconds*60.0):
  if host.session.state==value:return true
  await physics_frame
 return false
func blocker(adapter,side:int)->StaticBody3D:
 var body:=StaticBody3D.new()
 body.collision_layer=8;body.collision_mask=0
 var shape:=CollisionShape3D.new();shape.shape=BoxShape3D.new();shape.shape.size=Vector3(.58,1.4,.65)
 body.add_child(shape)
 host.add_child(body)
 body.global_position=adapter.access_point(side)+Vector3.UP*.7
 return body
func current_model(m:String):
 for a in host.session.vehicles:
  if a.body.name==m:return a
 return null
func driving_check(a,label:String):
 check(host.car==a.body and host.driver.vehicle==a.body and host.view==a.view and a.get_driver_owner()==host.session,label+" exclusive driver/view")
 check(root.get_camera_3d()==host.camera and host.rig.sweep.exclude.has(a.get_rid()),label+" camera target")
 for other in host.session.vehicles:
  if other!=a:check(not other.is_occupied(),label+" other owner released "+other.body.name)
 check(not a.body.sleeping,label+" claimed body awake")
 var shell=a.body.get_node("VisualBody/Shell")
 var proxy=shell.get_node_or_null("ShellShadow")
 var mobile=RenderingServer.get_current_rendering_method()!="forward_plus"
 check(absf(shell.lod_bias-(.32 if mobile else 3.))<.001 and (proxy==null or not proxy.visible),label+" active LOD and real shadow")
 for other in host.session.vehicles:
  if other!=a:
   var parked_shell=other.body.get_node("VisualBody/Shell")
   check(absf(parked_shell.lod_bias-(.24 if mobile else 1.))<.001,label+" parked LOD "+other.body.name)
 if a.uses_static_transfer():
  check(not host.player.rig.visible and host.player.global_position.distance_to(a.get_anchor("seat_driver").origin)<.025,label+" measured seat, temporary concealed rig")
func main_route(m:String,side:int,emulated:bool):
 var a=current_model(m)
 await side_pose(a,side)
 check(host.player.grounded and host.session.near_door(),m+" near")
 var old_poses:Dictionary={}
 for other in host.session.vehicles:
  if other!=a:old_poses[other.body.name]=other.body.global_transform
 await tap_button(7,emulated)
 var entered:=await wait_state("drive",10.)
 check(entered and host.session.car==a,m+" real raw/emulated entry")
 if not entered:return
 driving_check(a,m)
 await ticks(18)
 host.driver.force_touch=true;host.driver._refresh()
 var gas:Vector2=host.driver.regions[2].get_center()
 var brake:Vector2=host.driver.regions[3].get_center()
 var start:Vector3=a.body.global_position
 touch(21,gas,true,emulated);await ticks(30);touch(21,gas,false,emulated)
 check(a.body.global_position.distance_to(start)>.05,m+" actual gas moves selected car")
 for other in host.session.vehicles:
  if other!=a:check(other.body.global_position.distance_to(old_poses[other.body.name].origin)<.035,m+" untouched parked "+other.body.name)
 if not a.can_transition():
  await tap_button(9,emulated)
  check(host.session.state=="drive",m+" cannot exit rolling")
 await ticks(2)
 touch(22,brake,true,emulated);await ticks(95);touch(22,brake,false,emulated)
 await ticks(16)
 if not a.can_transition():await ticks(90)
 check(a.can_transition(),m+" stopped")
 var b:StaticBody3D
 var c:StaticBody3D
 if a.uses_static_transfer():
  b=blocker(a,side);c=blocker(a,-side);await ticks(2)
  await tap_button(10,emulated);await ticks(8)
  check(host.session.state=="drive" and a.get_driver_owner()==host.session,m+" both sides blocked")
  c.free();await ticks(3)
 await tap_button(11,emulated)
 var exited:=await wait_state("foot",8.)
 check(exited and not a.is_occupied() and host.player.rig.visible,m+" real exit restores rig")
 if exited:
  check(host.player.collision_layer==2 and host.player.collision_mask==25 and root.get_camera_3d()==host.player.camera,m+" capsule and foot camera restored")
  if b:
   check(host.player.global_position.distance_to(a.access_point(-side))<.35,m+" safe alternate-side exit")
 if b:b.free()
 for i in 360:
  if a.body.sleeping:break
  await physics_frame
 if not a.body.sleeping:
  print("Sleep detail ",m," v=",a.body.linear_velocity.length()," w=",a.body.angular_velocity.length()," rest=",a._rest_time," wheels=",a.body.wheels.map(func(w): return [w.grounded,w.load_n,w.omega]))
 check(a.body.sleeping,m+" released former driver car sleeps")
func go():
 host=load("res://game/World.tscn").instantiate()
 root.add_child(host)
 await ticks(160)
 check(host.session.vehicles.size()==3,"all three physical models")
 for a in host.session.vehicles:
  check(a.has_seat(),a.body.name+" profile available")
  check(a.body.sleeping,a.body.name+" parked body asleep")
 await main_route("Hatch",-1,false)
 if host.session.state=="foot":await main_route("Offroad",1,true)
 if host.session.state=="foot":await main_route("Sport",-1,false)
 if host.session.state=="foot":await main_route("Hatch",1,true)
 print("TOTAL ",checks-fails,"/",checks," failures=",fails)
 host.vehicle_audio.bind_vehicle(null)
 host.queue_free()
 await process_frame
 quit(fails)
