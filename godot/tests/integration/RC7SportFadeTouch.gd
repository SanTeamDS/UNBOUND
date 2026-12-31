extends SceneTree
# Real World fixture: input exclusively via actual toolbar and driver regions.
# The historical Sport animation is reserved separately; all 3 live vehicles
# now use the same concealed seat transfer, with their real anchor policies.
var h
var checks:=0
var failures:=0
var last_fade_alpha:=0.
var rendered_alpha_peak:=0.
var sample_render:=false
func _initialize():run.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
func check(ok:bool,label:String):
 checks+=1;failures+=int(not ok)
 print("PASS " if ok else "FAIL ",label)
func draw_sample():
 if sample_render:rendered_alpha_peak=maxf(rendered_alpha_peak,float(h.session.fade.color.a))
func find_car(m:String):
 for a in h.session.vehicles:
  if a.body.name==m:return a
 return null
func reset_near(a,side:int,offset:=Vector3.ZERO):
 var feet:Vector3=a.access_point(side)+a.body.global_basis*offset;feet.y=.025
 h.player.reset_to(feet)
 h.player.set_camera_angles(PI,.20)
 h.player.reset_physics_interpolation()
 await ticks(35)
func touch(id:int,at:Vector2,down:bool,emu:bool):
 var e:=InputEventScreenTouch.new()
 e.index=id;e.position=at;e.pressed=down;root.push_input(e,true)
 if emu:
  var m:=InputEventMouseButton.new()
  m.device=InputEvent.DEVICE_ID_EMULATION;m.position=at;m.button_index=MOUSE_BUTTON_LEFT;m.pressed=down
  root.push_input(m,true)
func tap(btn:Button,id:int,emu:=false):
 var at:Vector2=btn.get_global_transform_with_canvas()*(btn.size*.5)
 touch(id,at,true,emu)
 await process_frame
 touch(id,at,false,emu)
 await process_frame
func wait_state(wanted:String,n:int)->bool:
 for i in n:
  if h.session.state==wanted:return true
  await physics_frame
 return false
func blocker(a,side:int)->StaticBody3D:
 var b:=StaticBody3D.new();b.collision_layer=8;b.collision_mask=0
 var c:=CollisionShape3D.new();c.shape=BoxShape3D.new();c.shape.size=Vector3(.58,1.4,.65)
 b.add_child(c);h.add_child(b);b.global_position=a.access_point(side)+Vector3.UP*.7
 return b
func traverse(a,entering:bool,emu:bool,label:String)->bool:
 var saw_approach:=false;var saw_middle:=false;var black:=false
 var hidden_safe:=true;var capsule_safe:=true;var max_door:=0.;var peak:=0.
 var transition_count:=0;var last_state:String=h.session.state
 var before:Vector3=h.player.global_position
 rendered_alpha_peak=0.;sample_render=true
 await tap(h.hud.interaction,7,emu)
 var target:="drive" if entering else "foot"
 for i in 560:
  var state:String=h.session.state
  var alpha:float=h.session.fade.color.a
  peak=maxf(peak,alpha);max_door=maxf(max_door,a.get_door_ratio())
  if last_state!=state:transition_count+=1;last_state=state
  saw_approach=saw_approach or state=="approach"
  if state==("enter" if entering else "exit"):
   saw_middle=true
   if entering:
    hidden_safe=hidden_safe and h.player.rig.visible
    capsule_safe=capsule_safe and h.player.collision_layer==2
   else:
    hidden_safe=hidden_safe and not h.player.rig.visible
    capsule_safe=capsule_safe and h.player.collision_layer==0
  if state==target:
   black=alpha>=.999
   break
  await physics_frame
 var complete:bool=h.session.state==target
 check(complete and h.session.car==a and saw_middle and (saw_approach or not entering),label+" actual approach/transfer completes")
 check(hidden_safe and capsule_safe,label+" no visible seat motion/capsule switch before commit")
 check(black and peak>=.999 and max_door<.0001,label+" opaque commit, real door stays closed")
 await ticks(20)
 sample_render=false
 check(rendered_alpha_peak>=.999,label+" opaque display-frame sample")
 print("Fade detail ",label," physics peak=",peak," render peak=",rendered_alpha_peak," transition_count=",transition_count," moved=",h.player.global_position.distance_to(before))
 check(not h.session.fade.visible and h.session.fade.color.a<=.001,label+" fade clears fully")
 return complete
func run_model(m:String,side:int,emu:bool):
 var a=find_car(m)
 await reset_near(a,side)
 var others:Dictionary={}
 for b in h.session.vehicles:
  if b!=a:others[b]=b.body.global_transform
 check(h.player.grounded and h.session.near_door() and not h.hud.interaction.disabled,m+" real access prompt")
 if not await traverse(a,true,emu,m+" enter"):return
 check(a.uses_static_transfer() and h.session.pose.get_script().resource_path.ends_with("static_cabin_transfer.gd"),m+" shared exact fade driver")
 check(a.get_driver_owner()==h.session and h.player.get_parent()==a and not h.player.rig.visible and h.player.collision_layer==0 and h.player.collision_mask==0 and h.player.global_position.distance_to(a.get_anchor("seat_driver").origin)<.025,m+" actual anchor owner and rig concealed")
 check(h.car==a.body and h.driver.vehicle==a.body and h.view==a.view and root.get_camera_3d()==h.camera and not a.body.sleeping,m+" active physical body, input, view and wake")
 var pv:=true
 for b in others:
  pv=pv and not b.is_occupied() and b.body.global_position.distance_to(others[b].origin)<.035
 check(pv,m+" other fleet bodies unchanged and unowned")
 # Rotate the real view control through each cabin/exterior camera.
 for i in 4:
  await tap(h.hud.view_button,8,emu);await ticks(7)
  check(not h.player.rig.visible,m+" camera "+str(i+1)+" never exposes unvalidated position")
 h.driver.force_touch=true;h.driver._refresh()
 var gas:Vector2=h.driver.regions[2].get_center()
 var brake:Vector2=h.driver.regions[3].get_center()
 var start:Vector3=a.body.global_position
 touch(21,gas,true,emu);await ticks(18);touch(21,gas,false,emu)
 check(a.body.global_position.distance_to(start)>.05,m+" actual gas moves selected car")
 # This is the stopped-transfer route. RC7MovingExitTouch separately verifies
 # deliberate moving taps, their safe bounds, and modal/obstruction cancellation.
 check(h.session.state=="drive" and a.get_driver_owner()==h.session,m+" retains driver until requested exit")
 touch(22,brake,true,emu);await ticks(95);touch(22,brake,false,emu);await ticks(23)
 if not a.can_transition():await ticks(100)
 check(a.can_transition(),m+" stopped")
 var b:StaticBody3D=blocker(a,side)
 var alternate:bool=a.access_sides().has(-side)
 var c:StaticBody3D
 if alternate:c=blocker(a,-side)
 await ticks(3);await tap(h.hud.interaction,10,emu);await ticks(5)
 check(h.session.state=="drive" and a.get_driver_owner()==h.session,m+" all allowed exits blocked, remains driver")
 if alternate:c.free()
 else:b.free();b=null
 await ticks(3)
 if not await traverse(a,false,emu,m+" exit"):return
 check(not a.is_occupied() and h.player.get_parent()==h and h.player.rig.visible and h.player.collision_layer==2 and h.player.collision_mask==25 and h.player.is_physics_processing() and root.get_camera_3d()==h.player.camera,m+" exit restores capsule/rig/owner/camera")
 if b:
  check(h.player.global_position.distance_to(a.access_point(-side))<.35,m+" real alternate exit")
  b.free()
 else:
  check(h.player.global_position.distance_to(a.access_point(side))<.35,m+" Sport actual driver-side exit")
 await ticks(160)
 print("Released park detail ",m," sleeping=",a.body.sleeping," rest=",a._rest_time)
func run():
 h=load("res://game/World.tscn").instantiate();root.add_child(h)
 process_frame.connect(draw_sample)
 await ticks(160)
 var sport=find_car("Sport")
 check(h.session.vehicles.size()==3,"all actual cars")
 for a in h.session.vehicles:
  check(a.has_seat() and a.uses_static_transfer() and a.body.sleeping,a.body.name+" profile available; parked asleep")
 check(sport.access_sides()==[-1] and not sport.access_point(1).is_finite(),"Sport constrained to actual driver door")
 var old=load("res://game/interaction/SportSeatProfile.gd").new();old.allow_unvalidated=true
 check(old.bind(sport.body),"original Sport profile still binds exact geometry")
 check(old.get_anchor("seat_driver").origin.distance_to(sport.body.to_local(sport.get_anchor("seat_driver").origin))<.0001 and old.get_anchor("approach_left").origin.distance_to(sport.body.to_local(sport.access_point(-1)))<.0001,"original seat/door anchors unchanged")
 old=null
 await run_model("Sport",-1,false)
 if h.session.state=="foot":await run_model("Hatch",-1,true)
 if h.session.state=="foot":await run_model("Offroad",1,false)
 if h.session.state=="foot":await run_model("Sport",-1,true)
 print("RC7 SPORT FADE ",checks-failures,"/",checks," failures=",failures)
 sample_render=false;process_frame.disconnect(draw_sample)
 h.vehicle_audio.bind_vehicle(null);h.queue_free()
 await process_frame
 quit(failures)
