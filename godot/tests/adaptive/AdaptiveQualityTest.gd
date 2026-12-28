extends SceneTree

# --headless --script res://tests/adaptive/AdaptiveQualityTest.gd
var lab: Node
var checks := 0
var failures := 0
var samples := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func feed(count: int, wall: float, gpu: float) -> void:
	for i in count:
		lab.adaptive._sample(wall, gpu)
	samples += count

func percent() -> int:
	return roundi(root.scaling_3d_scale * 100.0)

func run() -> void:
	lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	var menu: Node = lab.menu
	menu._defaults()
	menu._profile(4)
	menu.state.vsync = 0
	menu._apply()
	check(not lab.adaptive.is_processing(), "Adaptive must default to off")
	menu._change(1, "adaptive")
	var saved: Dictionary = menu.state.duplicate()
	feed(240, 32, 4)
	feed(120, 25, 0)
	feed(60, 17, 16)
	feed(40, 25, 23)
	check(percent() == 100, "CPU stalls, missing timestamps, jitter or short overload")
	paused = true
	check(not lab.adaptive.can_process(), "Paused")
	paused = false
	feed(100, 25, 23)
	check(percent() == 95, "First 5% step")
	if menu.forward:
		check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR and is_equal_approx(root.fsr_sharpness, 0.5), "FSR below native")
	else:
		check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "Mobile filtering")
	menu._apply()
	check(percent() == 95, "Repeated settings")
	feed(600, 25, 23)
	check(percent() == 80 and saved == menu.state, "Scale floor and unchanged settings")
	feed(200, 16, 8)
	check(percent() == 80, "Delayed recovery")
	feed(1100, 16, 8)
	check(percent() == 100 and root.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "Native recovery")
	menu._change(1, "scale")
	feed(400, 25, 23)
	check(percent() == 70, "Low ceiling")
	menu._change(4, "scale")
	feed(100, 25, 23)
	check(percent() == 120, "Supersampling")
	menu._change(0, "adaptive")
	check(percent() == 125 and not lab.adaptive.is_processing(), "Disable and restore")
	menu._profile(4)
	menu.state.fps = 3
	menu._change(2, "adaptive")
	feed(950, 11, 3)
	check(menu.state.preset == 5 and menu.state.fps == 3 and menu.state.adaptive == 2, "Promotion preserves target and mode")
	feed(560, 25, 23)
	check(menu.state.preset == 4, "Demotion at floor")
	feed(1500, 11, 3)
	check(menu.state.preset == 4, "Avoid repeated failed promotion")
	feed(950, 11, 2)
	check(menu.state.preset == 5, "Retry after load decreases")
	menu._profile(1)
	menu._apply()
	feed(900, 25, 23)
	check(menu.state.preset == 0 and percent() == 70, "Phone minimum")
	feed(1500, 16, 4)
	check(menu.state.preset == 2, "Phone maximum")
	menu._change(0, "adaptive")
	print("AdaptiveQuality: %d checks, %d simulated frames, %d failures" % [checks, samples, failures])
	lab.vehicle_audio.bind_vehicle(null)
	lab.free()
	quit(1 if failures else 0)
