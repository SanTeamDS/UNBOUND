extends SceneTree
## Exercise the actual World menu and the inherited one-shot probe.
var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	# Don't start the idle loop during the graphics-only warmup.
	world.vehicle_audio.bind_vehicle(null)
	for i in 30: await physics_frame
	var env: Environment = world.get_node("World").environment
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var menu = world.menu
	menu.state.merge({"gi":1,"ssil":1,"ao":2,"ssr":1,"probe":1,"fog":1,"night":1,"weather":3,"lod":3},true)
	menu._apply()
	await process_frame
	var probe := world.get_node_or_null("LocalReflection") as ReflectionProbe
	check(env.sdfgi_enabled == forward and env.ssil_enabled == forward, "indirect lighting support")
	check(env.ssao_enabled == forward and env.ssr_enabled == forward, "screen effects support")
	check(env.volumetric_fog_enabled == forward, "fog support")
	check(world.city.district.mat.light.emission_enabled and world.headlights, "night lighting")
	for lamp in world.city.district.lanterns:
		check(lamp.visible and lamp.omni_range >= 9.0 and lamp.light_energy > 1.25, "street coverage")
	if forward:
		check(is_equal_approx(env.sdfgi_energy, 1.22) and env.sdfgi_read_sky_light, "daylight bounce")
		check(is_equal_approx(env.ssil_intensity, 0.32), "SSIL with GI")
		check(is_equal_approx(env.ssao_intensity, 2.15) and is_equal_approx(env.ssao_light_affect,0.38), "high AO")
		check(env.ssr_max_steps == 64 and is_equal_approx(env.ssr_depth_tolerance, 0.12), "SSR")
		check(probe != null and probe.update_mode == ReflectionProbe.UPDATE_ONCE and is_equal_approx(probe.intensity, 0.88), "local reflection")
		menu.state.merge({"gi":0,"ao":1,"lod":1},true)
		menu._apply()
		check(not env.sdfgi_enabled and is_equal_approx(env.ssil_intensity,0.52), "standalone SSIL")
		check(is_equal_approx(env.ssao_intensity,1.35) and is_equal_approx(env.ssao_light_affect,0.24) and env.ssr_max_steps == 40, "lighter profile")
		check(world.get_node_or_null("LocalReflection") == probe, "reuse probe")
	else:
		check(probe == null, "Mobile sky fallback")
	menu.state.merge({"gi":0,"ssil":0,"ao":0,"ssr":0,"probe":0,"fog":0,"night":0,"weather":0},true)
	menu._apply()
	await process_frame
	check(not env.sdfgi_enabled and not env.ssil_enabled and not env.ssao_enabled and not env.ssr_enabled and not env.volumetric_fog_enabled, "effects off")
	check(not world.has_node("LocalReflection") and not world.city.district.mat.light.emission_enabled, "restore day")
	world.queue_free()
	await process_frame
	quit(int(failures > 0))
