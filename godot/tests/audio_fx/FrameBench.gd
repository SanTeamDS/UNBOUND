extends SceneTree
# Desktop renderer A/B witness. Same simulation tick count and fixed camera; wall-clock frame times, not engine-declared FPS.
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func run()->void:
	var out:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fx-qa="):out=a.trim_prefix("--fx-qa=")
	var w:Node=load("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110)
	w.menu._change(0,"weather");w.menu.state.weather_cycle=0
	Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in 100:await process_frame
	var f:Node=root.get_node("CityAudioFX")
	var times:=PackedFloat64Array();var start:=Time.get_ticks_usec();var last:=start
	for i in 240:
		if i%22==0 and f.enabled:
			# Stress the real bounded effect pool at the listener; PCM is mixed on Dummy, never system speakers.
			var off:Vector3=w.player.global_position+Vector3(.1,0.,-.1)
			f.cue("gravel",off,.7,"bench");f._particles(off,"gravel",.76,true)
		await process_frame
		var now:=Time.get_ticks_usec();times.append((now-last)/1000.);last=now
	var elapsed:=Time.get_ticks_usec()-start;times.sort()
	var result:Dictionary={"audio_fx":f.enabled,"renderer":RenderingServer.get_current_rendering_method(),"device":RenderingServer.get_video_adapter_name(),"frames":times.size(),"fps_wall":float(times.size())*1000000./elapsed,"ms_p50":times[120],"ms_p95":times[228],"ms_p99":times[237],"resolution":str(root.size),"map":w.map_index}
	print("FX_FRAME_QA ",JSON.stringify(result))
	if not out.is_empty():
		var file:=FileAccess.open(out+".json",FileAccess.WRITE);file.store_string(JSON.stringify(result,"  "));file.close()
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	await ticks(10);quit()
