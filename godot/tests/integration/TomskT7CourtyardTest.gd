extends SceneTree
var w:Node3D
var t:Node3D
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
 for i in n:await physics_frame
func check(ok:bool,label:String)->void:
 if not ok:failures+=1;printerr("FAIL ",label)
func ray(p:Vector3,mask:int)->Dictionary:return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*3,p-Vector3.UP*3,mask))
func run()->void:
 var fixture:=""
 var output:=""
 for a:String in OS.get_cmdline_user_args():
  if a.begins_with("--fixture="):fixture=a.trim_prefix("--fixture=")
  if a.begins_with("--output="):output=a.trim_prefix("--output=")
 var items:Array=JSON.parse_string(FileAccess.get_file_as_string(fixture)).fixtures
 w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
 if t==null or not t.buildings.stats().ready:quit(1);return
 w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
 var rows:Array=[]
 for f:Dictionary in items:
  var q:=Vector3(float(f.xz[0]),float(f.physical_y),float(f.xz[1]));t.prepare_focus(q,q);await ticks(3)
  var a:=ray(q,1);var b:=ray(q,32)
  var ea:=absf(a.position.y-q.y) if not a.is_empty() else 999.
  var eb:=absf(b.position.y-q.y) if not b.is_empty() else 999.
  check(ea<.015 and eb<.015,"actual support "+str(f.id))
  rows.append({"id":f.id,"sector":f.sector,"static_error":ea,"wheel_error":eb,"visual_offset":float(f.render_y)-q.y})
 var ff:=FileAccess.open(output,FileAccess.WRITE);ff.store_string(JSON.stringify({"failures":failures,"rows":rows}));ff.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
 for i in 15:OS.delay_msec(8);await process_frame
 print("COURTYARD QA ",rows.size()," failures ",failures);quit(failures)

