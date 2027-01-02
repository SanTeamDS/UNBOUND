extends SceneTree
var w:Node3D
var t:Node3D
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
 for i in n:await physics_frame
func check(ok:bool,label:String)->void:
 if not ok:failures+=1;printerr("FAIL ",label)
func ray(p:Vector3,mask:int)->Dictionary:return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*100,p-Vector3.UP*100,mask))
func run()->void:
 var fixture:=""
 var output:=""
 for a:String in OS.get_cmdline_user_args():
  if a.begins_with("--fixture="):fixture=a.trim_prefix("--fixture=")
  if a.begins_with("--output="):output=a.trim_prefix("--output=")
 var items:Array=JSON.parse_string(FileAccess.get_file_as_string(fixture))
 w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
 if t==null or not t.buildings.stats().ready:quit(1);return
 w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
 var rows:Array=[]
 for item:Dictionary in items:
  var p:=Vector3(float(item.peak_xz[0]),float(item.peak),float(item.peak_xz[1]));t.prepare_focus(p,p);await ticks(5)
  var peak:=ray(p,1);var wheel:=ray(p,32)
  check(not peak.is_empty() and absf(peak.position.y-p.y)<.007,"peak "+str(item.id))
  check(not wheel.is_empty() and absf(wheel.position.y-t.height_at(p))<.007,"wheel ground "+str(item.id))
  for f:Array in item.facets:
   var q:=Vector3(float(f[0]),float(f[2]),float(f[1]));var hit:=ray(q,1)
   var err:=absf(hit.position.y-q.y) if not hit.is_empty() else 999.
   check(err<.007,"facet "+str(item.id));rows.append({"id":item.id,"expected":q.y,"actual":hit.position.y if not hit.is_empty() else null,"error":err})
  print("ROOF QA ",item.id," peak=",peak.position.y if not peak.is_empty() else -1)
 if DisplayServer.get_name()!="headless":
  for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
  w.hud.hide();w.controls.hide();w.pause_panel.hide();var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.1;cam.fov=55
  var q:=Vector3(float(items[1].peak_xz[0]),float(items[1].peak),float(items[1].peak_xz[1]));t.prepare_focus(q,q);cam.position=q+Vector3(24,18,26);cam.look_at(q-Vector3.UP*1.5)
  for i in 100:await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png(output.get_basename()+"_roofs.png")
  var details:Node=t.find_child("TomskT7UrbanDetails",true,false)
  if details!=null:
   var stats:Dictionary=details.stats();check(int(stats.physics_nodes)==0,"visual props do not create physics");check(int(stats.active_sectors)>0,"urban details loaded");print("URBAN DETAILS ",stats)
 var ff:=FileAccess.open(output,FileAccess.WRITE);ff.store_string(JSON.stringify({"failures":failures,"facets":rows}));ff.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
 for i in 15:OS.delay_msec(8);await process_frame
 print("ROOF FAILURES ",failures);quit(failures)

