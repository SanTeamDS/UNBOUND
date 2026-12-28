extends SceneTree
var w
var out: String
var method: String
func _initialize():
	run.call_deferred()

func frames(n):
	for i in n:
		await RenderingServer.frame_post_draw

func capture(label):
	await frames(4)
	var path := out.path_join(method + "-" + label + ".png")
	print("PNG ", path, " ",root.get_texture().get_image().save_png(path))

func run():
	method = RenderingServer.get_current_rendering_method()
	out = OS.get_environment("AUDIT_OUT")
	w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	await frames(30)
	var menu = w.menu
	var d = w.city.district
	var env = w.get_node("World").environment
	print("AUDIT ",method," default=",menu.state.preset," size=",root.size," adaptive=",menu.state.adaptive," camera=",root.get_camera_3d().get_path()," batches=",d.batches)
	var skin = w.player.rig.character_mesh
	for i in skin.mesh.get_surface_count():
		var m = skin.get_active_material(i)
		print("MAT ",m.resource_name," normal=",m.normal_enabled," rough=",m.roughness_texture!=null," scatter=",m.subsurf_scatter_enabled)
	for preset in ([3,4,5,6,8] if menu.forward else [0,1,2]):
		menu._profile(preset)
		menu._apply()
		await frames(26)
		var times = []
		for i in 30:
			await frames(1)
			times.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		times.sort()
		print("PROFILE ",preset," gpu_ms=",times[15]," gpu_p95=",times[28]," draws=",root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)," prim=",root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)," msaa=",root.msaa_3d," scale=",root.scaling_3d_scale," AO/SSR/GI/SSIL/probe/fog/glow/grade=",[env.ssao_enabled,env.ssr_enabled,env.sdfgi_enabled,env.ssil_enabled,w.has_node("LocalReflection"),env.volumetric_fog_enabled,env.glow_enabled,env.adjustment_enabled]," af=",root.anisotropic_filtering_level," city_filter=",d.mat.asphalt.texture_filter," normals=",d.mat.asphalt.normal_enabled)
		if preset in [1,5,8]: await capture(str(preset))
	menu.state.motion_blur=1
	menu.state.auto_exposure=1
	menu.state.fov=5
	menu._apply()
	await frames(6)
	for cam in [w.player.camera,w.camera]:
		print("CAM ",cam.get_path()," current=",cam.current," fov=",cam.fov," exposure=",cam.attributes!=null," blur=",cam.compositor!=null)
	for level in [0,2]:
		menu.state.surface_detail=level
		menu._apply()
		print("DETAIL ",level," city=",d.detail," asphalt=",d.mat.asphalt.normal_scale," car=",w.view.paint.get_shader_parameter("surface_detail")," grid=",w.get_node("Floor/Grid").mesh.material.get_shader_parameter("surface_detail")," grid_visible=",w.get_node("Floor/Grid").is_visible_in_tree())
	menu._profile(4 if menu.forward else 1)
	menu.state.night=3
	menu.state.weather_fx=0
	menu._apply()
	var cam = Camera3D.new()
	w.add_child(cam)
	cam.fov=68
	cam.position=Vector3(6,2.3,10)
	cam.look_at(cam.position+Vector3(-0.15,0.22,-1))
	cam.make_current()
	await frames(14)
	await capture("repeat")
	d.mat.horizon.texture_repeat=false
	await capture("clamp")
	menu.state.weather=3
	menu.state.night=1
	menu._apply()
	w.player.camera.make_current()
	await frames(8)
	print("RAIN distance=",w.get_node("Rain")._fall.global_position.distance_to(w.player.camera.global_position)," local=",d.rain.emitting)
	await capture("night")
	w.queue_free()
	await process_frame
	quit()
