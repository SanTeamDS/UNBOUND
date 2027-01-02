extends SceneTree
## Actual World building support and optional speculative visual model QA.
var w:Node3D
var t:Node3D
var output:=""
var fixture:Dictionary
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func frames(n:int)->void:
	for i in n:await RenderingServer.frame_post_draw
func pos(a:Array,y:float=0)->Vector3:return Vector3(float(a[0]),y,float(a[1]))
func ray(a:Vector3,b:Vector3,mask:int)->Dictionary:return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,mask))
func check(ok:bool,label:String)->void:
	if not ok:failures+=1;printerr("FAIL ",label)
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path));w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null or not t.buildings.stats().ready:quit(1);return
	w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
	if DisplayServer.get_name()!="headless":
		for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
		w.hud.hide();w.controls.hide();w.pause_panel.hide();var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.15
		for q:Dictionary in fixture.views:
			var p:=pos(q.xz);p.y=t.height_at(p)+1.0;t.prepare_focus(p,p);cam.position=p+Vector3(75,90,90);cam.look_at(p);await frames(120);var image:=root.get_texture().get_image();image.save_png(output.get_basename()+"_"+str(int(q.sector))+".png");print("BUILDING RENDER ",int(q.sector))
	var rows:Array=[];var extra:=OS.get_cmdline_user_args().has("--tomsk-t7-extra-building");var ml:=OS.get_cmdline_user_args().has("--tomsk-t7-ml-buildings")
	var q:Dictionary=fixture.solid;var p:=pos(q.xz);t.prepare_focus(p,p);await ticks(3);var ground:float=t.height_at(p)
	var roof:=ray(p+Vector3.UP*300,p-Vector3.UP*30,1);var wheel:=ray(p+Vector3.UP*300,p-Vector3.UP*30,32);check(not roof.is_empty() and not wheel.is_empty(),"solid building and wheel rays")
	if not roof.is_empty() and not wheel.is_empty():
		check(absf(roof.position.y-(float(q.roof_y) if extra else ground))<.006,"solid roof from streaming pack");check(absf(wheel.position.y-ground)<.006,"building is not wheel support")
		var wall:=ray(pos(q.wall_from,float(q.wall_y)),pos(q.wall_to,float(q.wall_y)),1);check((not wall.is_empty())==extra,"solid building wall toggles with pack")
		rows.append({"type":"solid","roof_y":roof.position.y,"wheel_y":wheel.position.y,"ground_y":ground,"wall_hit":not wall.is_empty(),"expected_roof_y":q.roof_y})
	for x:Dictionary in fixture.visual:
		p=pos(x.xz);t.prepare_focus(p,p);await ticks(3);ground=t.height_at(p);var h:=ray(p+Vector3.UP*300,p-Vector3.UP*30,1);var stats:Dictionary=t.ml_buildings.stats();check(not h.is_empty() and absf(float(h.position.y)-ground)<.006,"visual extra does not obstruct ground");check(stats.physics_nodes==0 and (stats.active_sectors>0 if ml else stats.active_sectors==0),"visual-only extra layer");rows.append({"type":"visual","sector":x.sector,"roof_hit_y":h.position.y if not h.is_empty() else 0,"ground_y":ground,"visual_top_y":x.visual_top_y,"stats":stats})
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"rows":rows,"failures":failures,"solid_enabled":extra,"visual_enabled":ml}));f.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 15:OS.delay_msec(8);await process_frame
	print("BUILDING QA checks=",rows.size()," failures=",failures);quit(failures)
