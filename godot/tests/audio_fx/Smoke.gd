extends SceneTree
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
var f
var w
var report:Dictionary={"checks":{},"phases":{}}
var failures:=0
var out:=""
var cap:AudioEffectCapture
var world_cap:AudioEffectCapture
var interface_cap:AudioEffectCapture
var recording:FileAccess
var pcm_frames:=0
var overall_peak:=0.
var pcm_sq:=0.
var bad_float:=0
var on:bool
var samples:=PackedFloat64Array()
func _initialize()->void:run.call_deferred()
func ck(k:String,ok:bool)->void:
	report.checks[k]=ok
	if not ok:failures+=1;print("FAIL ",k)
func ticks(n:int)->void:
	for i in n:await physics_frame
func capture()->float:
	if cap==null:return 0.
	var n:=cap.get_frames_available()
	if n==0:return 0.
	var data:=cap.get_buffer(n);var peak:=0.;var bytes:=PackedByteArray();bytes.resize(n*4)
	for i in n:
		var v:=data[i]
		if not v.is_finite():bad_float+=1;continue
		peak=maxf(peak,maxf(abs(v.x),abs(v.y)));pcm_sq+=v.length_squared()
		bytes.encode_s16(i*4,roundi(clampf(v.x,-1,1)*32767));bytes.encode_s16(i*4+2,roundi(clampf(v.y,-1,1)*32767))
	if recording:recording.store_buffer(bytes)
	pcm_frames+=n;overall_peak=maxf(overall_peak,peak);return peak
func phase(k:String,n:int)->void:
	var high:=0.
	for i in n:
		await physics_frame
		if i%6==0:
			OS.delay_msec(8);high=maxf(high,capture())
	report.phases[k]=high
# Fixed FPS advances gameplay time without waiting for the real audio mixer.
# Pause-opening UI clicks and an old buffered block are valid tail, not ongoing sound.
func drain_bus(cap0:AudioEffectCapture)->float:
	var hi:=0.
	for v in cap0.get_buffer(cap0.get_frames_available()):
		hi=maxf(hi,maxf(abs(v.x),abs(v.y)))
	return hi
func held_wall_phase(key:String)->void:
	var settle:=Time.get_ticks_msec()
	var peak:=0.;var field:=0.;var ui:=0.
	while Time.get_ticks_msec()-settle<550:
		await physics_frame
		OS.delay_msec(15)
		peak=maxf(peak,capture());field=maxf(field,drain_bus(world_cap));ui=maxf(ui,drain_bus(interface_cap))
	report.phases[key+"_settle_main"]=peak
	report.phases[key+"_settle_field"]=field
	report.phases[key+"_settle_ui"]=ui
	cap.clear_buffer();world_cap.clear_buffer();interface_cap.clear_buffer()
	var start:=Time.get_ticks_msec();var begin:=pcm_frames
	var count_field:=0;var count_ui:=0
	peak=0.;field=0.;ui=0.
	while Time.get_ticks_msec()-start<325:
		await physics_frame
		OS.delay_msec(15)
		peak=maxf(peak,capture())
		count_field+=world_cap.get_frames_available();field=maxf(field,drain_bus(world_cap))
		count_ui+=interface_cap.get_frames_available();ui=maxf(ui,drain_bus(interface_cap))
	report.phases[key]=peak
	report.phases[key+"_field"]=field
	report.phases[key+"_ui"]=ui
	report.phases[key+"_frames"]=pcm_frames-begin
	report.phases[key+"_field_frames"]=count_field
	report.phases[key+"_ui_frames"]=count_ui
	report.phases[key+"_wall_ms"]=Time.get_ticks_msec()-start

func held_is_quiet(key:String)->bool:
	return report.phases[key]<.001 and report.phases[key+"_field"]<.001 and report.phases[key+"_ui"]<.001 and report.phases[key+"_frames"]>0 and report.phases[key+"_field_frames"]>0 and report.phases[key+"_ui_frames"]>0

func run()->void:
	for a:String in RuntimeFlags.args():
		if a.begins_with("--fx-qa="):out=a.trim_prefix("--fx-qa=")
	on=RuntimeFlags.args().has("--unbound-audio-fx")
	f=root.get_node("CityAudioFX");ck("expected_flag",f.enabled==on)
	ck("main_menu_entry",change_scene_to_file("res://game/ui/shell/MainMenu.tscn")==OK);await ticks(7)
	var shell:=current_scene;shell._show_home();await ticks(2)
	if on:
		ck("67_streams",f.bank.size()==67)
		cap=AudioEffectCapture.new();cap.buffer_length=2.
		AudioServer.add_bus_effect(AudioServer.get_bus_index(f.MAIN),cap)
		world_cap=AudioEffectCapture.new();world_cap.buffer_length=2.
		interface_cap=AudioEffectCapture.new();interface_cap.buffer_length=2.
		AudioServer.add_bus_effect(AudioServer.get_bus_index(f.FIELD),world_cap)
		AudioServer.add_bus_effect(AudioServer.get_bus_index(f.SUB[2]),interface_cap)
		recording=FileAccess.open(out+".pcm",FileAccess.WRITE)
	var start:Button=shell.home.get_child(0);start.pressed.emit()
	for i in 1800:
		await process_frame
		if current_scene!=null and current_scene.scene_file_path=="res://game/World.tscn":break
	w=current_scene
	if w==null or w.scene_file_path!="res://game/World.tscn":ck("world",false);finish();return
	await ticks(55);ck("world",true)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110)
	ck("map_tomsk",w.tomsk!=null and w.map_index==3)
	if not on:
		ck("no_audio_bus",AudioServer.get_bus_index("UF Mix")==-1)
		ck("no_ui_or_saved_keys",not w.menu.controls.has("foley_volume") and not w.menu.state.has("foley_volume"));finish();return
	ck("sound_controls",w.menu.controls.has("foley_volume") and w.menu.controls.has("field_fx"))
	ck("ui_actual",f.counters.get("confirm",0)>0)
	var p:CharacterBody3D=w.player
	var start_pos:=p.position
	w.set_physics_process(false);w.car.freeze=true
	# Existing player's controls, R4 animation and Jolt remain active.
	var caps:=PackedStringArray()
	for i in 160:
		p.set_controls(Vector2(0,-.52),Vector2.ZERO,false,i==65,false,false,false,0)
		await physics_frame
		if not caps.has(f.floor_mat):caps.append(f.floor_mat)
		if i%6==0:OS.delay_msec(8);capture()
	p.clear_controls();await ticks(15)
	report["distance_m"]=p.position.distance_to(start_pos);report["walk_surfaces"]=caps
	ck("walk_actual",p.position.distance_to(start_pos)>1. and f.counters.get("step",0)>0)
	ck("takeoff_landing",f.counters.get("jump",0)>0 and f.counters.get("land",0)>0)
	var witness={}
	var changes=0;var prior=""
	for z in range(-120,121,2):
		for x in range(-120,121,2):
			var q:=Vector3(x,0,z);var typ:String=f.atlas.material_at(q)
			if not witness.has(typ):witness[typ]=[x,z]
	ck("mapped_surface_kinds",witness.size()>=3)
	report["atlas_near_spawn"]=witness
	if witness.has("grass") and witness.has("hard"):
		var loc:Vector3=Vector3(witness.grass[0],0,witness.grass[1]);loc.y=w.tomsk.height_at(loc)
		w.tomsk.prepare_focus(loc,w.car.position);p.reset_to(loc+Vector3.UP*.15)
		await ticks(25)
		var sampled:String=f.floor_mat;report["at_grass_fixture"]=sampled
		ck("physical_grass_lookup",sampled=="grass")
	var e:Vector3=p.position
	var t:Node=w.tomsk
	var tree_witness:Vector3=Vector3.INF
	for z in range(-130,131,12):
		if tree_witness.is_finite():break
		for x in range(-130,131,12):
			var q:=Vector3(x,0,z);q.y=t.height_at(q)
			var near_tree:Vector3=f.atlas.canopy_near(q)
			if not near_tree.is_finite():continue
			f._probe(q)
			if f.desired.y>.015:tree_witness=q;break
	ck("actual_canopy_anchors",tree_witness.is_finite() and f.tree_at.is_finite())
	var water_witness:=false
	for point:Vector2 in t.ISLAND.wet_probes:
		var q:=Vector3(point.x,0,point.y);q.y=t.water_height_at(q)
		if not q.is_finite():continue
		f._probe(q);water_witness=f.water_at.is_finite() and f.desired.z>.15
		if water_witness:break
	ck("actual_mapped_water",water_witness)
	var orig_weather:int=w.menu.state.weather
	w.menu._change(3,"weather");f._probe(e);ck("wet_weather",f.wet_floor)
	w.menu._change(orig_weather,"weather");f._probe(e)
	var prev:Vector3=f.gain;f._mix_beds(e,1./60.,false)
	ck("bounded_crossfade",prev.distance_to(f.gain)<.02)
	var orig_move:float=f.event_clock
	var picks:Array[int]=[]
	for j in 14:picks.append(f._variant("test-no-repeat",4))
	var same:=0
	for j in range(1,picks.size()):same+=int(picks[j]==picks[j-1])
	ck("no_repeating_neighbor_variants",same==0)
	for ch in f.pool:ch.stop()
	f.last_event.clear()
	var accepted:=0
	for j in 60:
		if f.cue("gravel",e,.65,"step"):accepted+=1
	ck("spam_same_tick",accepted==1)
	f._particles(e,"wet",.8,true);ck("particle_pool",f.fx.emitters.size()==4 and f.fx.count>0)
	var c:int=f.fx.count;w.menu._change(0,"field_fx");f._particles(e,"wet",1.,true)
	ck("disable_particles",f.fx.count==c)
	w.menu._change(0,"foley_volume");ck("live_mute",AudioServer.is_bus_mute(AudioServer.get_bus_index("UF Foley")))
	w.menu._change(8,"foley_volume");w.menu._change(1,"field_fx")
	var cfg:ConfigFile=w.menu._config();ck("save_keys",cfg.get_value("lab","foley_volume",-1)==8 and cfg.get_value("lab","field_fx",-1)==1)
	var oldfx=f.fx
	cap.clear_buffer();world_cap.clear_buffer();interface_cap.clear_buffer()
	w.open_pause();await phase("pause_tail",48);await held_wall_phase("pause_held")
	ck("paused",f.paused_fx and AudioServer.is_bus_mute(AudioServer.get_bus_index(f.FIELD)) and not f.cue("wet",e,.8,"step"))
	w._resume();await phase("resumed",35);ck("resume",not f.paused_fx and f.air.playing)
	# Isolated actual bus capture after weather/vehicle decay. Spatial distance of a measured one-shot.
	w.vehicle_audio.bind_vehicle(null);w.menu._change(0,"ambience_volume")
	await phase("quiet",75)
	var camera:Camera3D=w.get_viewport().get_camera_3d();var near:Vector3=camera.global_position-camera.global_basis.z*2.0
	for ch in f.pool:ch.stop()
	f.set_physics_process(false);f.air.stop();f.river.stop();f.foliage.stop()
	await phase("silence_before_near",80);cap.clear_buffer()
	f.last_event.clear();f.cue("hard",near,1.,"step");await phase("near",55)
	await phase("tail",80);cap.clear_buffer()
	f.last_event.clear();f.cue("hard",near+camera.global_basis.x*45,1.,"step");await phase("out_of_range",60)
	f.set_physics_process(true);w.menu._change(7,"ambience_volume")
	ck("distance_cutoff",report.phases.near>.001 and report.phases.out_of_range<report.phases.near*.40)
	ck("sustained_pause_quiet",held_is_quiet("pause_held"))
	# Time only the actual observer (no GPU/whole-frame FPS claims); normal and an expensive full map probe.
	p.clear_controls();await ticks(4)
	for i in 600:
		var begin:=Time.get_ticks_usec();f._physics_process(1./60.);samples.append(Time.get_ticks_usec()-begin)
	samples.sort();report["observer_us"]={"p50":samples[300],"p95":samples[570],"p99":samples[594],"max":samples[-1]}
	report["voices_peak"]=f.max_voices;report["events"]=f.counters.duplicate();report["fx_bursts"]=f.fx.count
	ck("limited_voices",f.max_voices<=f.pool.size());ck("bank_cache_cap",f.atlas.cache.size()<=8)
	# Exercise the existing player-controlled car and actual storm, not decorative traffic.
	w.set_physics_process(true);w.car.freeze=false;w.vehicle_audio.bind_vehicle(w.car)
	w.reset_player();await ticks(90)
	var feet:Vector3=w.session.exit_floor()
	if feet.is_finite():
		w.tomsk.prepare_focus(feet,w.car.position);p.reset_to(feet+Vector3.UP*.08);await ticks(50)
	report["seat_preconditions"]={"foot":str(p.position),"door":str(feet),"near":w.session.near_door(),"grounded":p.grounded,"can_board":w.session.can_board(),"door_clear":w.session.door_clear(),"modal":w.session.modal}
	if w.session.can_board() and feet.is_finite():w.session.enter()
	var seat_states:PackedStringArray=PackedStringArray([w.session.state])
	for k in 360:
		await physics_frame
		if not seat_states.has(w.session.state):seat_states.append(w.session.state)
		if w.session.state=="drive":break
	report["seat_transitions"]=seat_states
	report["storm_seat_state"]=w.session.state;ck("existing_vehicle_boarding",w.session.state=="drive")
	w.menu._change(3,"weather");await phase("engine_rain_active",120)
	var rain_active:=false
	for rain in [w.get_node_or_null("Rain"),w.presentation.rain_module]:
		if is_instance_valid(rain) and "_sound" in rain and is_instance_valid(rain._sound):
			if rain._sound.playing and rain._sound.bus==StringName(f.SUB[0]):rain_active=true
	var nengine:=0
	for ch in w.vehicle_audio._voices:
		if ch.playing:nengine+=1
	report["rain_playback_observed"]=rain_active;report["vehicle_playing_voices"]=nengine
	ck("vehicle_routed",nengine>0 and AudioServer.get_bus_send(AudioServer.get_bus_index(w.vehicle_audio._bus))==StringName(f.FIELD))
	if DisplayServer.get_name()!="headless":ck("rain_routed",rain_active)
	cap.clear_buffer();world_cap.clear_buffer();interface_cap.clear_buffer()
	w.open_pause();await phase("storm_pause_decay",60);await held_wall_phase("storm_pause_held")
	ck("storm_pause_silent",held_is_quiet("storm_pause_held") and AudioServer.is_bus_mute(AudioServer.get_bus_index(f.FIELD)))
	w._resume();await phase("storm_resumed",50)
	ck("storm_resumption",report.phases.storm_resumed>.001)
	w._return_home();await ticks(12);ck("return_cleanup",current_scene.scene_file_path.ends_with("MainMenu.tscn") and f.world_key==-1 and not f.air.playing)
	# The final focus click plays on the real audio clock, not the fixed
	# physics clock. Drain it and detach our captures before engine shutdown.
	var until:=Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	for name:String in [f.MAIN,f.FIELD,f.SUB[2]]:
		var idx:=AudioServer.get_bus_index(name)
		for slot in range(AudioServer.get_bus_effect_count(idx)-1,-1,-1):
			if AudioServer.get_bus_effect(idx,slot) in [cap,world_cap,interface_cap]:
				AudioServer.remove_bus_effect(idx,slot)
	ck("mix_below_ceiling",pcm_frames>0 and overall_peak>.001 and overall_peak<.84 and bad_float==0)
	finish()
func finish()->void:
	if recording:recording.close()
	report["capture_frames"]=pcm_frames;report["sample_rate"]=AudioServer.get_mix_rate();report["capture_peak"]=overall_peak;report["failures"]=failures
	print("FX_QA ",JSON.stringify(report))
	if not out.is_empty():
		var file:=FileAccess.open(out+".json",FileAccess.WRITE)
		if file:file.store_string(JSON.stringify(report,"  "));file.close()
	quit(1 if failures>0 else 0)
