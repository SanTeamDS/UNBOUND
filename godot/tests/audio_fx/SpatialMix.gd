extends SceneTree
## Run in real time, without --fixed-fps. Optional -- --record=<absolute path without extension>.
var failures := 0
var checks := 0
var mix: Node
var world: Node
var recording := AudioEffectRecord.new()
var file := ""
var start := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)
	else: print("PASS ", label)

func ticks(n: int) -> void:
	for i in n: await physics_frame

func count(group: String) -> int:
	return mix.counters.get(group, 0)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--record="): file = arg.trim_prefix("--record=")
	mix = root.get_node("CityAudioFX")
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	world = current_scene
	await ticks(60)
	var player: CharacterBody3D = world.player
	var car: RigidBody3D = world.car
	var session: Node = world.session
	var menu: Node = world.menu
	var bus := AudioServer.get_bus_index(mix.MAIN)
	for key in ["master_volume", "equipment_volume", "room_fx"]:
		menu._change(0, key)
		check(menu._config().get_value("lab", key, -1) == 0, "save " + key)
		match key:
			"master_volume": check(AudioServer.is_bus_mute(bus), "master mute")
			"equipment_volume": check(AudioServer.is_bus_mute(AudioServer.get_bus_index(mix.SUB[3])), "gear mute")
			"room_fx": check(not mix.acoustics.enabled, "reflections disabled")
		menu._change(menu._fx_defaults()[key], key)
	var audio: Node = world.vehicle_audio
	for i in 60: audio.set_listener_mix(.12, -.77, 1., 1./60.)
	check(audio._panner.pan < -.7 and audio._listener_gain < .13 and audio._filter.cutoff_hz < 2000, "occluded vehicle")
	for i in 60: audio.set_listener_mix(1., .78, 0., 1./60.)
	check(audio._panner.pan > .7 and audio._listener_gain > .99 and audio._filter.cutoff_hz > 16000, "clear line of sight")
	await ticks(20)
	if not file.is_empty():
		recording.format = AudioStreamWAV.FORMAT_16_BITS
		AudioServer.add_bus_effect(bus, recording)
		recording.set_recording_active(true)
		start = Time.get_ticks_msec()
	# Approach on the driver's side, using the real route and input owner.
	check(player.reset_to(session.exit_floor() - car.global_basis.x * 1.65 + Vector3.UP * .12), "approach spawn")
	await ticks(32)
	var original := count("step")
	var input: Dictionary = world.controls.sample_controls()
	input.vehicle_press = true
	session.submit(input)
	for i in 360:
		await physics_frame
		if session.state == "drive": break
	check(count("step") > original, "approach footsteps")
	check(session.state == "drive", "boarded")
	check(count("open")==1 and count("close")==1 and count("seat")==1, "one of each boarding cue")
	if session.state == "drive":
		world.set_view(world.rig.CABIN)
		await ticks(30)
		check(mix.acoustics.indoor > .85, "muffled cabin")
		car.toggle_engine()
		await ticks(37)
		car.toggle_engine()
		await ticks(61)
		check(count("ignition")==1 and count("starter")==1, "ignition cycle")
		world.toggle_signal(-1)
		await ticks(77)
		check(count("signal")>=2, "indicator edges")
		world.toggle_signal(0)
		menu._change(3, "weather")
		await ticks(108)
		check(count("wiper")>=2, "wiper reversals")
		menu._change(0, "weather")
		world.set_view(0)
		await ticks(30)
		session.try_exit()
		await ticks(190)
		check(session.state=="foot" and count("open")==2 and count("close")==2 and count("seat")==2, "exit sequence")
	await ticks(25)
	if not file.is_empty():
		recording.set_recording_active(false)
		var clip := recording.get_recording()
		check(clip.save_to_wav(file)==OK, "save stereo mix")
		print("CAPTURE ", clip.get_length(), "s / wall ", (Time.get_ticks_msec()-start)*.001)
		AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus)-1)
	print("SPATIAL MIX ", checks-failures, "/", checks, " events ", mix.counters)
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await ticks(24)
	quit(failures)
