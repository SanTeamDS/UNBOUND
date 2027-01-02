extends SceneTree
var w:Node3D
var t:Node3D
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func run()->void:
	var path:="";var output:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	var views:Array=JSON.parse_string(FileAccess.get_file_as_string(path))
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null or not t.roads.stats().ready:quit(1);return
	w.set_physics_process(false);w.set_process(false);w.car.freeze=true
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.12;cam.fov=65
	for v:Dictionary in views:
		var p:=Vector3(float(v.xz[0]),0,float(v.xz[1]));p.y=t.height_at(p);var d:=Vector3(float(v.direction[0]),0,float(v.direction[1]));var side:=Vector3(d.z,0,-d.x)
		t.prepare_focus(p,w.car.position);w.player.reset_to(p);w.player.set_controls(Vector2.ZERO,Vector2.ZERO,false,false,false,false,false,0);await ticks(35)
		cam.position=p-d*7+side*2+Vector3.UP*3.4;cam.look_at(p+d*5+Vector3.UP*.65);cam.current=true
		for i in 100:await RenderingServer.frame_post_draw
		var image:=root.get_texture().get_image();image.save_png(output+"_"+str(int(v.edge))+".png");print("PATH RENDER ",int(v.edge)," floor=",w.player.is_on_floor())
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 15:OS.delay_msec(8);await process_frame
	quit(0)
