extends SceneTree
## Actual World + raw touch + accepted cosmetic events + realtime mixer capture.
## This witness does not call an action emitter or modify action mechanics.
var world
var actor
var ctrl
var bridge
var audio_node
var effect: AudioEffectCapture
var master_effect: AudioEffectCapture
var file: FileAccess
var report_path: String
var failures:=0
var events: Array = []
var cues: Array = []
var rows: Array = []
var label: String = "setup"
var start_usec := 0
var ev_start := 0
var cue_start := 0
func _initialize()->void:run.call_deferred()
func check(ok:bool,msg:String)->void:
	if not ok:
		failures+=1;printerr("FAIL ",label," ",msg)
func sec(s:float)->void:await create_timer(s,true).timeout
func touch(id:int,at:Vector2,down:bool)->void:
	var e:=InputEventScreenTouch.new();e.index=id;e.position=at;e.pressed=down
	# Toolbar buttons use DrivingLab's mouse emulation on primary touch.
	if id==18:
		e.index=0
		e.position=root.get_final_transform()*at
		Input.parse_input_event(e)
	else:root.push_input(e,true)
func tap(name:String,held:=.045,id:=17)->void:
	var at:Vector2=ctrl.buttons[name]
	touch(id,at,true);await sec(held);touch(id,at,false)
func tap_button(button:Button,duration:=.04)->void:
	var at:Vector2=button.get_global_rect().get_center()
	touch(18,at,true);await sec(duration);touch(18,at,false)
func visible_button(parent:Node,text:String)->Button:
	for b in parent.find_children("*","Button",true,false):
		if (b.text==text or b.tooltip_text==text) and b.is_visible_in_tree():return b
	return null
func key_press(code:Key)->void:
	var e:=InputEventKey.new();e.keycode=code;e.physical_keycode=code;e.pressed=true;root.push_input(e,true)
	await process_frame;e.pressed=false;root.push_input(e,true)
func on_accepted(mode:int)->void:
	events.append({"case":label,"mode":mode,"usec":Time.get_ticks_usec(),"physics_frame":Engine.get_physics_frames(),"render_frame":Engine.get_process_frames(),"grounded":actor.grounded,"action":actor.action,"phase":actor.attack_phase})
func on_cue(cue:StringName,variant:int,path:String,voice:int)->void:
	cues.append({"case":label,"cue":str(cue),"variant":variant,"path":path,"voice":voice,"usec":Time.get_ticks_usec(),"physics_frame":Engine.get_physics_frames(),"render_frame":Engine.get_process_frames(),"grounded":actor.grounded,"action":actor.action,"phase":actor.attack_phase})
func begin(case_name:String)->void:
	label=case_name;effect.clear_buffer();master_effect.clear_buffer();start_usec=Time.get_ticks_usec();ev_start=events.size();cue_start=cues.size()
func finish(expected_cues:int,expected_accepted:int=-1,wants_silence:=false)->void:
	var samples:=effect.get_buffer(effect.get_frames_available());var peak:=0.;var tail:=0.;var clip:=0;var first:=-1
	for i in samples.size():
		var p:=maxf(absf(samples[i].x),absf(samples[i].y));peak=maxf(peak,p);clip+=int(p>=.999)
		if p>.00010 and first<0:first=i
		if i>=samples.size()-roundi(AudioServer.get_mix_rate()*.04):tail=maxf(tail,p)
	var master:=master_effect.get_buffer(master_effect.get_frames_available());var master_peak:=0.;var master_clipped:=0
	for x in master:
		var p:=maxf(absf(x.x),absf(x.y));master_peak=maxf(master_peak,p);master_clipped+=int(p>=.999)
	var evs:=events.slice(ev_start);var cs:=cues.slice(cue_start);var latency:Array=[]
	for c in cs:
		var a:Dictionary={}
		for e in evs:
			if e.usec<=c.usec:a=e
		check(not a.is_empty(),"audio without prior accepted event")
		if not a.is_empty():
			latency.append({"ms":float(c.usec-a.usec)/1000.,"physics_delta":c.physics_frame-a.physics_frame,"render_delta":c.render_frame-a.render_frame})
			check(c.cue==("compact" if a.mode==1 else "long" if a.mode==2 else "mechanical"),"wrong cue for accepted visible mode")
			check(c.action in ["idle","free"] and c.phase>0.,"audio outside accepted ordinary presentation")
	var offset:=file.get_position();file.store_buffer(samples.to_byte_array())
	var debug:Dictionary=bridge.get_debug_state()
	var row:Dictionary={"case":label,"start_usec":start_usec,"end_usec":Time.get_ticks_usec(),"events":evs,"cues":cs,"latency":latency,"mix_rate":AudioServer.get_mix_rate(),"frames":samples.size(),"byte_offset":offset,"peak":peak,"tail_peak":tail,"clipped":clip,"master_peak":master_peak,"master_clipped":master_clipped,"onset_ms":float(first)/AudioServer.get_mix_rate()*1000. if first>=0 else null,"discarded_total":effect.get_discarded_frames(),"debug":debug}
	rows.append(row);print("WORLD_AUDIO ",JSON.stringify(row))
	check(cs.size()==expected_cues,"cue count expected "+str(expected_cues)+" got "+str(cs.size()))
	if expected_accepted>=0:check(evs.size()==expected_accepted,"accepted edge count expected "+str(expected_accepted)+" got "+str(evs.size()))
	check(clip==0 and master_clipped==0,"equipment or complete Master mixer clipped")
	if wants_silence:check(peak<.00010,"phantom audible sample")
	elif expected_cues>0:check(peak>.00010,"no audio mixer output")
	check(tail<.001,"non-silent tail after observation")
func mode(n:int)->void:
	for i in 4:
		if ctrl.weapon_mode==n:break
		await tap("weapon");await sec(.12)
	await sec(.65)
	check(actor.weapon_mode==n and ctrl.weapon_mode==n,"actual gear selected")
func hold(case_name:String,n:int)->void:
	await mode(n);begin(case_name)
	await tap("attack",.58);await sec(.58)
	finish(1 if n in [1,2] else 0,1,n==0)
func run()->void:
	var args:=OS.get_cmdline_user_args();var prefix:String=args[0]
	file=FileAccess.open(prefix+"-pcm.bin",FileAccess.WRITE);root.size=Vector2i(1280,720)
	set_meta("resume_map",2)
	world=load("res://game/World.tscn").instantiate();root.add_child(world)
	await sec(.8);actor=world.player;ctrl=world.controls;ctrl.show();await sec(.25)
	bridge=actor.get_node_or_null("EquipmentPresentation")
	if bridge==null:check(false,"actual equipment bridge missing");quit(2);return
	audio_node=bridge.get_node_or_null("EquipmentSfx")
	if audio_node==null:check(false,"actual equipment sound node missing");quit(2);return
	check(root.get_camera_3d()!=null and root.audio_listener_enable_3d,"actual current camera/listener")
	actor.attack_started.connect(on_accepted);audio_node.cue_played.connect(on_cue)
	## Test-only routing of the real four audio voices to a capture bus.
	## The original World has ambient/vehicle sound on Master; isolating
	## the actual equipment mixer lets us detect phantom audio exactly.
	var bus_index:=AudioServer.get_bus_count();AudioServer.add_bus();AudioServer.set_bus_name(bus_index,&"EquipmentWitness");AudioServer.set_bus_send(bus_index,&"Master")
	for voice in audio_node.get_children():
		if voice is AudioStreamPlayer3D:voice.bus=&"EquipmentWitness"
	effect=AudioEffectCapture.new();effect.buffer_length=3.;AudioServer.add_bus_effect(bus_index,effect)
	master_effect=AudioEffectCapture.new();master_effect.buffer_length=3.;AudioServer.add_bus_effect(0,master_effect)
	await sec(.20)
	await hold("empty_hand",0)
	await hold("compact_held",1)
	begin("compact_two_raw_edges")
	await tap("attack",.035);await tap("attack",.035);await sec(.68)
	finish(1,1)
	await hold("long_held",2)
	# Jump is a true touch-driven special state, never a forged event.
	await tap("jump",.05)
	for i in 16:
		if not actor.grounded:break
		await physics_frame
	check(not actor.grounded,"actual jump airborne")
	begin("airborne_action")
	await tap("attack",.05);await sec(1.40)
	finish(0,-1,true)
	check(actor.grounded,"returned to real floor before next ordinary event")
	# Modal cancellation during an already accepted cosmetic sound.
	begin("open_modal_during_audio")
	await tap("attack",.035)
	for i in 6:
		if cues.size()>cue_start:break
		await process_frame
	await sec(.07)
	var pause_button:=visible_button(world.hud,"Пауза и настройки")
	check(is_instance_valid(pause_button),"actual HUD pause button")
	if is_instance_valid(pause_button):await tap_button(pause_button)
	await sec(.65)
	finish(1,1)
	check(world.modal and world.pause_panel.visible,"actual pause modal opened")
	check(audio_node.get_debug_state().active_voices==0,"modal stopped sound")
	begin("action_in_modal")
	await tap("attack",.05);await sec(.55)
	finish(0,0,true)
	check(world.modal and world.pause_panel.visible,"modal still open")
	var resume:=visible_button(world.pause_panel,"Продолжить")
	check(is_instance_valid(resume),"actual pause resume button")
	if is_instance_valid(resume):await tap_button(resume)
	await sec(.25)
	if world.modal:await key_press(KEY_ESCAPE)
	await sec(.4);ctrl.show()
	check(not world.modal,"actual raw resume")
	begin("resume_no_ghost")
	await sec(.55);finish(0,0,true)
	# Existing reset path driven by actual touch menu. No new actions may
	# emerge from stale accepted/pending presentation after returning.
	begin("actual_toolbar_reset")
	var reset_at:Vector2=world.hud.reset_button.get_global_rect().get_center()
	var reset_seen:=false
	# Reset lasts two physics ticks and may finish between rendered frames.
	touch(18,reset_at,true)
	var hold_start:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-hold_start<1250:
		await physics_frame
		reset_seen=reset_seen or world.resetting
	touch(18,reset_at,false);await sec(1.1);ctrl.show()
	finish(0,0,true)
	rows[-1]["actual_resetting_observed"]=reset_seen
	check(reset_seen,"actual toolbar reset state was observed")
	check(audio_node.get_debug_state().active_voices==0 and bridge.get_debug_state().pending_mode<0,"reset leaves no active/pending cue")
	check(not world.modal and not world.resetting,"reset complete and ordinary controls returned")
	await hold("compact_after_reset",1)
	check(bridge.get_debug_state().sound_count==cues.size() and audio_node.get_debug_state().plays==cues.size(),"one-to-one actual presentation and pooled playback counters")
	var vcompact:Array=[];var vlong:Array=[]
	for c in cues:
		if c.cue=="compact":vcompact.append(c.variant)
		elif c.cue=="long":vlong.append(c.variant)
	check(vcompact==[0,1,2] and vlong==[0,1],"accepted events preserve deterministic original clip variants")
	file.close()
	var f:=FileAccess.open(prefix+"-report.json",FileAccess.WRITE);f.store_string(JSON.stringify({"failures":failures,"cases":rows,"events":events,"cues":cues},"  "));f.close()
	print("RC11 WORLD AUDIO cases=",rows.size()," accepted=",events.size()," cues=",cues.size()," failures=",failures)
	quit(0 if failures==0 else 1)
