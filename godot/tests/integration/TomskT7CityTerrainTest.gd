extends SceneTree
# Independent whole-city actual Jolt probes; no runtime edits.
var w:Node3D
var t:Node3D
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
 for i in n:await physics_frame
func check(ok:bool,label:String)->void:
 if not ok:failures+=1;printerr("FAIL ",label)
func ray(q:Vector3,mask:int)->Dictionary:
 var from:=Vector3(q.x,300.,q.z)
 var to:=Vector3(q.x,-200.,q.z)
 var query:=PhysicsRayQueryParameters3D.create(from,to,mask)
 return t.get_world_3d().direct_space_state.intersect_ray(query)
func nullable(v:float)->Variant:return v if is_finite(v) else null
func match_height(actual:float,expected:Variant,tol:float)->bool:
 if expected==null:return not is_finite(actual)
 return is_finite(actual) and absf(actual-float(expected))<tol
func run()->void:
 var fixture:=""
 var output:=""
 for a:String in OS.get_cmdline_user_args():
  if a.begins_with("--fixture="):fixture=a.trim_prefix("--fixture=")
  if a.begins_with("--output="):output=a.trim_prefix("--output=")
 var items:Array=JSON.parse_string(FileAccess.get_file_as_string(fixture)).probes
 w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
 if t==null or not t.buildings.stats().ready:quit(1);return
 w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
 var rows:Array=[]
 for f:Dictionary in items:
  var es:Variant=f.expect_solid_y
  var ew:Variant=f.expect_water_y
  var y:float=float(es) if es!=null else (float(ew) if ew!=null else 0.)
  var q:=Vector3(float(f.xz[0]),y,float(f.xz[1]))
  t.prepare_focus(q,q);await ticks(4)
  var hit:=ray(q,int(f.mask));var jolt_y:float=hit.position.y if not hit.is_empty() else NAN
  var runtime_y:float=t.solid_height_at(q)
  var water_y:float=t.water_height_at(q)
  var collider:String=str(hit.collider.name) if not hit.is_empty() and is_instance_valid(hit.collider) else ""
  var ok_physical:=match_height(jolt_y,es,.015)
  var ok_runtime:=match_height(runtime_y,es,.015)
  var ok_water:=match_height(water_y,ew,.015)
  var lbl:=str(f.kind)+" "+str(f.xz)
  check(ok_physical,"actual mask32 "+lbl+" expected="+str(es)+" actual="+str(jolt_y)+" collider="+collider)
  check(ok_runtime,"runtime terrain "+lbl+" expected="+str(es)+" actual="+str(runtime_y))
  check(ok_water,"runtime water "+lbl+" expected="+str(ew)+" actual="+str(water_y))
  rows.append({"kind":f.kind,"xz":f.xz,"sector":f.get("sector"),"expected_solid_y":es,"expected_water_y":ew,"jolt_y":nullable(jolt_y),"runtime_solid_y":nullable(runtime_y),"runtime_water_y":nullable(water_y),"collider":collider,"physical_pass":ok_physical,"runtime_pass":ok_runtime,"water_pass":ok_water})
  if rows.size()%10==0:print("CITY QA ",rows.size(),"/",items.size()," failures ",failures)
 var ff:=FileAccess.open(output,FileAccess.WRITE);ff.store_string(JSON.stringify({"failures":failures,"checks":rows.size()*3,"rows":rows,"physics_engine":ProjectSettings.get_setting("physics/3d/physics_engine"),"t7_patch_flags":OS.get_cmdline_user_args()}));ff.close()
 w.vehicle_audio.bind_vehicle(null);w.queue_free()
 for i in 15:OS.delay_msec(8);await process_frame
 print("CITY TERRAIN QA ",rows.size()," probes, ",rows.size()*3," checks, failures ",failures);quit(failures)

