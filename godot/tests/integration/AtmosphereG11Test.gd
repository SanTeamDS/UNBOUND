extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 12: await physics_frame
	var p = w.presentation
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var cam := w.player.camera as Camera3D
	cam.make_current()
	w.menu._profile(5 if forward else 2)
	w.menu.state.merge({"weather":0,"night":3,"weather_fx":2,
			"color_grade":int(forward),"auto_exposure":int(forward)},true)
	w.menu._apply()
	var manual: float = p.env.tonemap_exposure
	var eye := Vector3(-9,12,16)
	cam.look_at_from_position(eye,eye+p.sun.global_basis.z)
	p._update_atmosphere(0.0)
	var ridges = p.sky.get_shader_parameter("ridges")
	check(ridges.get_width()==2048 and ridges.get_height()==1,"Horizon lookup")
	check(p.env.fog_sun_scatter > 0.3 and p.env.fog_density > 0.25,"Sunset haze")
	check((is_instance_valid(p._glare) and p._glare.visible)==forward,"Only Forward+ uses depth for glare")
	check(p.env.adjustment_enabled==forward,"Grade capability")
	if forward:
		check(cam.attributes==w.display_effects.exposure and cam.attributes.auto_exposure_enabled,"Active camera meter")
		check(p.env.adjustment_saturation < 1 and p.env.adjustment_contrast > 1,"Twilight grade")
	cam.look_at(eye-p.sun.global_basis.z)
	p._update_atmosphere(0.0)
	check(not p._glare or not p._glare.visible,"Looking away")
	cam.look_at(eye+p.sun.global_basis.z)
	w.menu.state.weather = 3
	w.menu._apply()
	p._update_atmosphere(0.0)
	check((not p._glare or not p._glare.visible) and p.env.fog_sun_scatter==0,"Storm occlusion")
	w.menu.state.merge({"weather":0,"night":1},true)
	w.menu._apply()
	cam.look_at(eye+p.sun.global_basis.z)
	p._update_atmosphere(0.0)
	check(not p._glare or not p._glare.visible,"No lunar glare")
	check(is_equal_approx(p.env.tonemap_white,16.0),"Night headlight range")
	if forward:
		check(cam.attributes.auto_exposure_speed < 1.0,"Slower dark adaptation")
	w.menu.state.merge({"night":3,"weather_fx":0,"color_grade":0,"auto_exposure":0},true)
	w.menu._apply()
	cam.look_at(eye+p.sun.global_basis.z)
	p._update_atmosphere(0.0)
	check(not p._glare or not p._glare.visible,"Economy omits glare")
	check(is_equal_approx(p.env.tonemap_white,4.8),"Restore daylight white point")
	check(not cam.attributes and not p.env.adjustment_enabled and p.env.tonemap_exposure==manual,"Manual exposure")
	check(p.sky.get_shader_parameter("ridges")==ridges,"Reuse horizon across settings")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	print("G11 failures ",failures)
	quit(int(failures > 0))
