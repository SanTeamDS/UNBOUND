extends SceneTree
var h
var checks:=0
var failures:=0
func _initialize():go.call_deferred()
func ticks(n:int):
 for i in n:await physics_frame
func check(ok:bool,label:String):
 checks+=1;failures+=int(not ok);print("PASS " if ok else "FAIL ",label)
func tap():
 var at:Vector2=h.hud.interaction.get_global_transform_with_canvas()*(h.hud.interaction.size*.5)
 for down in [true,false]:
  var e:=InputEventScreenTouch.new()
  e.index=8;e.position=at;e.pressed=down;root.push_input(e,true)
  await process_frame
func wait_state(s:String,n:int)->bool:
 for i in n:
  if h.session.state==s:return true
  await physics_frame
 return false
func go():
 h=load("res://game/World.tscn").instantiate()
 root.add_child(h)
 await ticks(160)
 var a=h.parking.cars["Hatch"]
 var pos:Vector3=a.access_point(-1);pos.y=.02
 h.player.reset_to(pos);h.player.reset_physics_interpolation()
 await ticks(28)
 h.controls.visible=true;await tap()
 if not await wait_state("drive",600):
  check(false,"actual Hatch boarding");quit(failures);return
 var parked:Dictionary={}
 for b in h.session.vehicles:
  if b!=a:parked[b.body.name]=b.body.global_position
 var orig:Vector3=a.body.global_position
 check(a.body.get_parent()==h.parking,"active secondary starts as true parked body")
 h.select_map(1);await ticks(110)
 check(h.map_index==1 and h.session.state=="drive" and h.car==a.body and a.get_driver_owner()==h.session and a.body.is_inside_tree(),"same active secondary across map transition")
 for b in h.session.vehicles:
  if b!=a:check(not b.body.is_inside_tree(),"other city vehicle detached from empty map")
 h.select_map(0);await ticks(130)
 check(h.map_index==0 and h.session.state=="drive" and h.car==a.body and a.body.global_position.distance_to(orig)<.10,"return to actual prior city position")
 for b in h.session.vehicles:
  if b!=a:check(b.body.is_inside_tree() and b.body.global_position.distance_to(parked[b.body.name])<.08,"other parked body returned without teleport")
 await tap();check(await wait_state("foot",500),"real GUI exit after changing maps")
 var old_poses:Dictionary={}
 for b in h.session.vehicles:
  if b!=a:old_poses[b.body.name]=b.body.global_position
 h.reset();await ticks(110)
 for b in h.session.vehicles:
  if b!=a:check(b.body.global_position.distance_to(old_poses[b.body.name])<.08,"reset does not move another car")
 print("Map checks ",checks-failures,"/",checks)
 h.vehicle_audio.bind_vehicle(null);h.queue_free()
 await process_frame
 quit(failures)
