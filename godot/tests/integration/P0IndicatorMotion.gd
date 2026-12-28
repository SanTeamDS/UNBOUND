extends SceneTree
# Sample at the next physics_frame, after both idle callbacks have completed.
const LAB = preload("res://lab/DrivingLab.tscn")
const OUT := "res://../docs/qa-integration/p0-indicators-"
var lab
var errors := 0
var mismatches := 0
var delay := 0
var peak := 0
var samples := 0
var brake_ticks := 0
var edges := 0
var last_phase := false
var previous_mode := 0
var minimum := INF
var strict := OS.get_cmdline_user_args().has("--strict")

func _initialize():
	run.call_deferred()

func verify(ok: bool, why: String):
	if not ok:
		if errors < 8: push_error(why)
		errors += 1

func sample():
	var lights = lab.road_lights
	var mode: int = lights.signal_mode
	var phase: bool = lights.blink
	var speed: float = lab.car.linear_velocity.length()
	minimum = minf(minimum,speed)
	samples += 1
	var left: bool = phase and mode in [-1,2]
	var right: bool = phase and mode in [1,2]
	verify(lights._left.visible == left and lights._right.visible == right,"group selection")
	if lab.hatch or lab.offroad:
		var mat = lab.view._amber_pass
		verify(mat.get_shader_parameter("left_on") == left and mat.get_shader_parameter("right_on") == right,"amber lenses")
	else:
		for group in [lights._left,lights._right]:
			for strip in group.get_children():
				verify(strip.is_visible_in_tree() == group.visible,"Sport strip")
	verify(lab.hud._blink == lab.dashboard.blink and lab.hud._signal_mode == lab.dashboard.signal_mode,"HUD vs dashboard")
	verify(lab.dashboard.braking == lab.car.braking,"brake data")
	verify((lab.view.rear.emission_energy_multiplier > 1.0) == lab.car.braking,"stop emission")
	if lab.car.braking: brake_ticks += 1
	if phase != last_phase and mode == previous_mode: edges += 1
	if lab.hud._blink != phase or lab.hud._signal_mode != mode:
		mismatches += 1
		delay += 1
		peak = maxi(peak,delay)
		if delay == 1:
			print("  tick=",samples," optics=",mode,"/",phase," HUD=",lab.hud._signal_mode,"/",lab.hud._blink," brake=",lab.car.braking)
	else: delay = 0
	last_phase = phase
	previous_mode = mode

func segment(frames, steer, gas, brake):
	lab.car.set_command(steer,gas,brake,0)
	for t in frames:
		await physics_frame
		sample()

func motion():
	for mode in [-1,1,2]:
		samples = 0
		peak = 0
		delay = 0
		mismatches = 0
		brake_ticks = 0
		edges = 0
		minimum = INF
		lab.toggle_signal(mode)
		verify(lab.hud._signal_mode == mode and lab.hud._blink,"instant activation")
		await segment(13,0,0.28,0)
		await segment(33,0,0,0.22)
		await segment(16,0,0.45,0)
		await segment(24,0.75 if mode != -1 else -0.75,0.35,0)
		verify(lab.road_lights.signal_mode == mode and absf(lab.car.steering)>0.025,"hold while turning")
		await segment(25,0,0.35,0)
		var expected := 2 if mode == 2 else 0
		verify(lab.road_lights.signal_mode == expected and lab.hud._signal_mode == expected,"automatic cancel / hazard retention")
		if mode == 2:
			lab.toggle_signal(2)
			verify(lab.hud._signal_mode == 0 and not lab.road_lights.blink,"manual hazard cancel")
		verify(minimum>0.7 and brake_ticks>20 and edges>=4,"moving, braking and flashing")
		print(lab.car.name," mode=",mode," frames=",samples," min_mps=",snappedf(minimum,0.01)," braking=",brake_ticks," edges=",edges," mismatch=",mismatches," max_frames=",peak)
		verify(peak <= (0 if strict else 4),"HUD lag")

func capture():
	var cam := Camera3D.new()
	lab.car.add_child(cam)
	cam.current = true
	cam.fov = 39
	var i := 0
	for mode in [-1,1,2]:
		lab.menu.state.night = int(mode==2)
		lab.apply_weather()
		lab.toggle_signal(mode)
		lab.car.set_command(0,0,0.24,0)
		for z in [-1,1]:
			var side := -1 if mode == -1 else 1
			var target := Vector3(0,1.35 if lab.offroad else 0.9,0)
			cam.position = target + Vector3(side*3.6,1.1,z*4.5)*(1.26 if lab.offroad else 1.0)
			cam.look_at(lab.car.to_global(target))
			cam.reset_physics_interpolation()
			for t in 5: await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var path := OUT+str(lab.car.name)+"-"+str(i)+".jpg"
			verify(img.save_jpg(path,0.94)==OK,"save frame")
			print(path," mps=",lab.car.linear_velocity.length()," braking=",lab.car.braking," blink=",lab.hud._blink)
			verify(lab.car.linear_velocity.length()>0.7 and lab.car.braking and lab.hud._blink and lab.road_lights.blink and lab.hud._signal_mode==mode,"capture state")
			i += 1
		lab.toggle_signal(mode)

func run():
	print(Engine.get_version_info().string," hz=",Engine.physics_ticks_per_second," strict=",strict)
	for model in ["Sport","Hatch","Offroad"]:
		lab = LAB.instantiate()
		lab.hatch = model=="Hatch"
		lab.offroad = model=="Offroad"
		root.add_child(lab)
		verify(lab.car.name == model,"selected model")
		lab.vehicle_audio.set_levels(0,0,0)
		lab.driver.set_enabled(false)
		lab.menu.state.weather = 0
		lab.menu.state.night = 0
		lab.apply_weather()
		for t in 60: await physics_frame
		lab.car.set_command(0,1,0,0)
		for t in 110: await physics_frame
		if DisplayServer.get_name()=="headless": await motion()
		else: await capture()
		lab.queue_free()
		await process_frame
		await process_frame
	print("P0IndicatorMotion errors=",errors)
	quit(int(errors>0))
