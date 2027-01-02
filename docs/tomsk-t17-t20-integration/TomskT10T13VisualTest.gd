extends SceneTree
var w:Node3D
var t:Node3D
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
 for i in n:await physics_frame
func check(ok:bool,label:String)->void:
 if not ok:failures+=1;printerr("FAIL ",label)
func ray(q:Vector3,mask:int)->Dictionary:return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(q+Vector3.UP*4.,q-Vector3.UP*4.,mask))
func run()->void:
 var fixture:=""
 var output:=""
 for a:String in OS.get_cmdline_user_args():
  if a.begins_with("--fixture="):fixture=a.trim_prefix("--fixture=")
  if a.begins_with("--output="):output=a.trim_prefix("--output=")
 var items:Array=JSON.parse_string(FileAccess.get_file_as_string(fixture))
 var city:=preload("res://game/world/tomsk/TomskRuntimeFlags.gd").args().has("--tomsk-t7-city-materials")
 w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
 if t==null or not t.roads.stats().ready:quit(1);return
 w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
 for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
 w.hud.hide();w.controls.hide();w.pause_panel.hide();var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.1;cam.fov=65;cam.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
 Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
 var rows:Array=[]
 for item:Dictionary in items:
  var q:=Vector3(float(item.xz[0]),0,float(item.xz[1]));q.y=t.height_at(q)
  t.prepare_focus(q,q);await ticks(5)
  var a:=ray(q,1);var b:=ray(q,32)
  var ea:=absf(a.position.y-q.y) if not a.is_empty() else 999.
  var eb:=absf(b.position.y-q.y) if not b.is_empty() else 999.
  check(ea<.015 and eb<.015,"actual ground "+str(item.name))
  var dir:=Basis(Vector3.UP,float(item.yaw))*Vector3.FORWARD
  var target:=q+dir*float(item.get("target_distance",14.));target.y=t.height_at(target)+float(item.get("target_height",.5))
  if item.has("target"):
   var tar:Array=item.target;target=Vector3(float(tar[0]),0.,float(tar[1]));target.y=t.height_at(target)+.5
  if item.has("camera_xyz") and item.has("target_xyz"):
   var a0:Array=item.camera_xyz;var b0:Array=item.target_xyz;cam.position=Vector3(float(a0[0]),float(a0[1]),float(a0[2]));cam.look_at(Vector3(float(b0[0]),float(b0[1]),float(b0[2])))
  else:cam.position=q+Vector3.UP*float(item.camera_height);cam.look_at(target)
  for i in 100:await RenderingServer.frame_post_draw
  for i in 300:
   var pend:int=t.urban_fill.stats().pending
   if is_instance_valid(t.late_layers):
    for st:Dictionary in t.late_layers.stats().layers.values():pend+=int(st.get("pending",st.get("queue",0)))
   if pend<=0:break
   await RenderingServer.frame_post_draw
  for i in 30:await RenderingServer.frame_post_draw
  var details:Dictionary=t.urban_fill.stats()
  var late:Dictionary=t.late_layers.stats() if is_instance_valid(t.late_layers) else {"errors":1,"layers":{}}
  check(int(late.errors)==0 and late.layers.size()==6 and not late.layers.has("pedestrians"),"T10 T11 T15 T18 layers active; no pedestrians")
  for key:String in late.layers:
   var st:Dictionary=late.layers[key]
   check(int(st.get("errors",0))==0 and int(st.get("physical_nodes",0))==0,"visual-only "+key)
  check(t.buildings._t12_skin!=null and t.buildings._t14_detail!=null,"T12/T14 citywide building skin opened")
  check(t._t20_visual_slots!=null,"T20 terrain incremental slots active")
  if str(item.name).begins_with("t18_"):check(late.layers.yards_detail.active>0 and late.layers.yards_detail.triangles>0,"T18 yard detail present")
  check(t.urban_fill._t17_plants!=null,"T17 vegetation active")
  check(t.urban_fill.asset_mesh.size()==10,"T19 near/far furniture assets active")
  var styled:=0
  for n:Node in t.buildings.find_children("*","MeshInstance3D",true,false):
   if n is MeshInstance3D and n.mesh!=null:
    for i in n.mesh.get_surface_count():
     var m:Material=n.mesh.surface_get_material(i)
     if m is ShaderMaterial and "T14" in m.shader.resource_path:styled+=1
  print("INTEGRATED LAYERS ",item.name," ",late," styled_building_surfaces=",styled)

  check(details.ready and details.source_cells>0 and details.errors==0 and details.physics_nodes==0 and details.licensed_furniture_meshes>=5,"T9 streaming and authorized visual assets")
  if item.name=="verified_walk_61182":check(details.visual_objects>0 and details.grass_clumps>0,"marked verge actually populated")
  print("T9 STATS ",item.name," ",details)
  var road_mats:=0
  for n:Node in t.roads.get_children():
   if n is MeshInstance3D and n.mesh!=null:
    for j in n.mesh.get_surface_count():
     var mat:Material=n.mesh.surface_get_material(j)
     if mat is ShaderMaterial and mat.shader.resource_path.ends_with("TomskT15CityRoad.gdshader"):road_mats+=1
  if city and str(item.kind)=="road":check(road_mats>0,"city road shader "+str(item.name))
  var terrain_shader:String=t._material.shader.resource_path
  if city:check(t._material.get_shader_parameter("city_surface_mask") is Texture2D and t._material.get_shader_parameter("city_t9_green") is Texture2D,"T9 masks loaded")
  if city:check(terrain_shader.ends_with("TomskT9CityRelief.gdshader"),"city terrain shader active")
  var frame_times:Array=[]
  var last:=Time.get_ticks_usec()
  for i in 120:
   await RenderingServer.frame_post_draw
   var now:=Time.get_ticks_usec();frame_times.append((now-last)/1000.);last=now
  frame_times.sort()
  root.get_texture().get_image().save_png(output.get_basename()+"_"+str(item.name)+".png")
  rows.append({"name":item.name,"kind":item.kind,"world_y":q.y,"static_error":ea,"wheel_error":eb,"road_mats":road_mats,"terrain_shader":terrain_shader,"p95_ms":frame_times[113],"p50_ms":frame_times[59],"fill":details,"late_layers":late,"styled_building_surfaces":styled})
  print("CITY MATERIAL ",item.name," road material count=",road_mats)
 var out:=FileAccess.open(output,FileAccess.WRITE);out.store_string(JSON.stringify({"failures":failures,"city":city,"device":RenderingServer.get_video_adapter_name(),"viewport":[root.size.x,root.size.y],"rows":rows}));out.close()
 w.vehicle_audio.bind_vehicle(null);w.queue_free()
 for i in 15:OS.delay_msec(8);await process_frame
 print("CITY MATERIAL QA ",failures);quit(failures)




