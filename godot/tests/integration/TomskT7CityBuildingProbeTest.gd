extends SceneTree
# Whole-city building representative rays using the ordinary world streaming path.
var w:Node3D
var t:Node3D
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
 for i in n:await physics_frame
func ray(a:Vector3,b:Vector3,m:int)->Dictionary:return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,m))
func run()->void:
 var fixture_path:=""
 var output:=""
 var batch_start:=0
 var batch_limit:=0
 for a:String in OS.get_cmdline_user_args():
  if a.begins_with("--fixture="):fixture_path=a.trim_prefix("--fixture=")
  if a.begins_with("--output="):output=a.trim_prefix("--output=")
  if a.begins_with("--batch-start="):batch_start=int(a.trim_prefix("--batch-start="))
  if a.begins_with("--batch-limit="):batch_limit=int(a.trim_prefix("--batch-limit="))
 if fixture_path.is_empty() or output.is_empty():quit(2);return
 var fx:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(fixture_path));var probes:Array=fx.probes
 w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
 if t==null or not t.buildings.stats().ready:quit(1);return
 w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
 var checks:Array=[];var tiles:Dictionary={};var owners:Dictionary={};var last_cell:=-1
 var end:=probes.size() if batch_limit<=0 else mini(probes.size(),batch_start+batch_limit)
 for i in range(batch_start,end):
  var row:Dictionary=probes[i];var ground:=float(row.expected_wheel_ground_y);var roof:=float(row.expected_roof_y)
  var p:=Vector3(float(row.point[0]),ground,float(row.point[1]));var cell:=int(row.focus_sector)
  if cell!=last_cell:t.prepare_focus(p,p);await ticks(3);last_cell=cell
  var upper:=Vector3(p.x,roof+10.,p.z);var lower:=Vector3(p.x,ground-10.,p.z)
  var a:=ray(upper,lower,1);var b:=ray(upper,lower,32)
  var ea:=absf(a.position.y-roof) if not a.is_empty() else 999.
  var eb:=absf(b.position.y-ground) if not b.is_empty() else 999.
  var actualcell:Vector2i=t.tile_at(p);var actualsector:=actualcell.y*40+actualcell.x
  var ok:=ea<.007 and eb<.007 and actualsector==cell
  if not ok:
   failures+=1;printerr("CITY BUILDING FAIL ",row.osm_id," sector ",cell," roof err ",ea," wheel err ",eb)
  checks.append({"id":row.osm_id,"owner":int(row.owner),"sector":cell,"actual_sector":actualsector,"roof_error":ea,"wheel_error":eb,"passed":ok});tiles[cell]=true;owners[int(row.owner)]=true
  if (i-batch_start+1)%50==0:print("CITY BUILDING QA ",i+1,"/",end," failures=",failures)
 var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"failures":failures,"checks":checks,"covered_owners":owners.size(),"covered_query_cells":tiles.size(),"batch_start":batch_start,"batch_end":end}));f.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
 for i in 15:OS.delay_msec(8);await process_frame
 print("CITY BUILDING QA complete ",checks.size()," failures ",failures);quit(0 if failures==0 else 1)

