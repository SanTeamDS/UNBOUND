extends SceneTree
## Actual Godot mixer/audio playback witness for original fictional cues only.
## No player input, no event timing simulation, no real-world action details.
## Run realtime: --headless --audio-driver Dummy --max-fps 60 (NOT fixed-fps).
const SFX := preload("res://game/player/equipment/audio/EquipmentSfx.gd")
var failures := 0
var events: Array = []
var records: Array = []
var out: FileAccess
var effect: AudioEffectCapture
var node: Node3D
func _initialize() -> void: run.call_deferred()
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)
func on_cue(cue: StringName, variant: int, stream_path: String, voice_index: int) -> void:
	events.append({"cue": str(cue), "variant": variant, "path": stream_path, "voice":voice_index})
func record_clip(cue: StringName, expected_variant: int) -> void:
	effect.clear_buffer()
	var before: int = events.size()
	node.play_action(cue)
	await create_timer(.56).timeout
	check(events.size() == before + 1, "one accepted cue callback " + str(cue))
	if events.size() == before: return
	var e: Dictionary = events[-1]
	check(e.variant == expected_variant, "round-robin " + str(e))
	var samples := effect.get_buffer(effect.get_frames_available())
	var peak := 0.
	var squares := 0.
	var over := 0
	for s in samples:
		var p := maxf(absf(s.x), absf(s.y)); peak = maxf(peak, p)
		squares += s.length_squared() * .5
		over += int(p >= .999)
	var start := out.get_position()
	out.store_buffer(samples.to_byte_array())
	var tail_peak := 0.
	var last := maxi(0, samples.size() - roundi(AudioServer.get_mix_rate() * .05))
	for i in range(last, samples.size()): tail_peak = maxf(tail_peak, maxf(absf(samples[i].x), absf(samples[i].y)))
	var samples_rms := sqrt(squares / float(maxi(1,samples.size())))
	var row := {"event":e,"frames":samples.size(),"mix_rate":AudioServer.get_mix_rate(),"peak":peak,"rms":samples_rms,"clipped":over,"silent_tail_peak":tail_peak,"byte_offset":start,"discarded_total":effect.get_discarded_frames()}
	records.append(row)
	check(samples.size() > roundi(AudioServer.get_mix_rate()*.34), "realtime mix duration " + str(cue))
	check(peak>.0001 and peak<.999 and over==0, "audible unclipped mixer cue " + str(cue))
	check(tail_peak < .001, "no persistent tail/loop " + str(cue))
	check(node.get_debug_state().active_voices == 0, "voice ended before next isolated cue")
func run() -> void:
	var args:=OS.get_cmdline_user_args()
	var prefix:String=args[0]
	out=FileAccess.open(prefix+"-pcm.bin",FileAccess.WRITE)
	root.audio_listener_enable_3d = true
	var camera := Camera3D.new();root.add_child(camera);camera.position=Vector3(0.,0.,3.);camera.make_current()
	var listener := AudioListener3D.new();camera.add_child(listener);listener.make_current()
	check(root.get_camera_3d()==camera and root.audio_listener_enable_3d, "active viewport camera/audio listener")
	effect = AudioEffectCapture.new();effect.buffer_length=1.5;AudioServer.add_bus_effect(0,effect)
	node = SFX.new();root.add_child(node);node.cue_played.connect(on_cue)
	await create_timer(.20).timeout
	check(not node.is_processing() and not node.is_physics_processing(), "no per-frame audio process")
	check(node.get_child_count()==4 and node.get_debug_state().voice_count==4,"exact bounded pool")
	var distinct := {}
	for bank in [SFX.COMPACT_BANK,SFX.LONG_BANK,SFX.MECHANICAL_BANK,SFX.EQUIP_BANK]:
		for clip in bank:
			check(clip is AudioStreamWAV,"imported WAV resource")
			check(clip.mix_rate == 32000 and not clip.stereo and clip.loop_mode == AudioStreamWAV.LOOP_DISABLED, "mono32kHz/no loop")
			distinct[clip.resource_path]=true
	check(distinct.size()==14,"all original variants distinct")
	for cue: StringName in [&"compact",&"long",&"mechanical",&"equip"]:
		var count:=4 if cue in [&"compact",&"long"] else 3
		for variant in count:await record_clip(cue,variant)
	await record_clip(&"compact",0)
	await record_clip(&"long",0)
	var prior: int=events.size();node.play_action(&"unsupported")
	check(events.size()==prior and node.get_debug_state().rejected==1,"invalid cue cannot play")
	# Deliberately abnormal cosmetic burst; only check bounded memory/voices
	# and reset, not gameplay event cadence. Immediately cancel afterwards.
	for i in 20:node.play_action(&"compact")
	check(node.get_child_count()==4 and node.get_debug_state().active_voices<=4,"no dynamic voice growth")
	node.cancel();await create_timer(.45).timeout
	check(node.get_debug_state().active_voices==0,"cancel stops pooled playback")
	out.close()
	var report:Dictionary={"failures":failures,"mix_rate":AudioServer.get_mix_rate(),"isolated":records,"events":events,"debug":node.get_debug_state()}
	var f:=FileAccess.open(prefix+"-report.json",FileAccess.WRITE);f.store_string(JSON.stringify(report,"  "));f.close()
	print("RC11 SFX actual realtime mixer isolated=",records.size()," events=",events.size()," failures=",failures)
	quit(0 if failures==0 else 1)
