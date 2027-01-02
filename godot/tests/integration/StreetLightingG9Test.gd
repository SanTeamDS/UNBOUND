extends SceneTree

var failures := 0
var warmup: WeakRef

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failures += int(not ok)

func _observe_warmup(child: Node) -> void:
	if child is SubViewport and child.get_script() == preload("res://game/services/CityPipelineWarmup.gd"):
		check(warmup == null, "Single lighting warmup")
		warmup = weakref(child)
		check(child.own_world_3d and child.render_target_update_mode == SubViewport.UPDATE_ONCE,
				"Lighting warmup isolated from the city")

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	# World can prepare synchronously or defer construction past the first frame.
	w.child_entered_tree.connect(_observe_warmup)
	root.add_child(w)
	w.vehicle_audio.bind_vehicle(null)
	for i in 20:
		await physics_frame
	w.child_entered_tree.disconnect(_observe_warmup)
	if RenderingServer.get_current_rendering_method() == "forward_plus" and DisplayServer.get_name() != "headless":
		check(warmup != null and warmup.get_ref() == null, "Warmup viewport released after first draw")
		var lit: StandardMaterial3D = w.presentation.lamp_variant
		check(lit != null and lit.emission_enabled and lit != w.city.district.mat.light,
				"Generated lamp variant retained independently of the daytime lamp")
	else:
		check(warmup == null, "No warmup viewport on headless or mobile")
	var d = w.city.district
	var s = d.street
	var tex: Texture2D = s.texture
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var profile = preload("res://game/world/slice_district/LampProfiles.gd")
	check(profile.QUAY.size()==121 and profile.CROSSING.size()==121 and profile.QUAY[0]<profile.CROSSING[0], "Distinct photometric profiles")
	check(s.lit_windows>0 and s.emitters.size()==6 and s.halos.multimesh.instance_count==6, "Occupied shops and six luminaires")
	check(d.lanterns.size()==4 and s.halos.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Bounded light count")
	if DisplayServer.get_name() != "headless":
		var im := tex.get_image()
		check(im.get_pixelv(Vector2i(s._pixel(s.emitters[0]))).r > 0.3 and im.get_pixelv(Vector2i(s._pixel(s.emitters[4]))).r > 0.6, "IES pools")
		check(im.get_pixelv(Vector2i(s._pixel(Vector3(-1.88,0,22)))).r > 0.04, "Market pavement illuminated")
	w.menu.state.merge({"weather":3,"weather_fx":2,"city_detail":2,"night":1,"fog":0},true)
	w.menu._apply()
	for i in 6:
		await process_frame
	var beams: Array = w.presentation._beam_nodes
	check(s.halos.visible and d.mat.setts.next_pass==s.pavement and d.road_finish.get_shader_parameter("street_lit"), "Night receivers")
	print("G30 shop sources ",s.shop_lights.size()," for ",s.lit_windows," occupied panes")
	check((s.shop_lights.size()>0)==forward and s.shop_lights.size()<s.lit_windows, "Cluster nearby panes on Forward+ only")
	for light in s.shop_lights:
		check(light.is_visible_in_tree() and light.distance_fade_enabled and not light.shadow_enabled, "Local shop fill")
	check(beams.size()==2 and beams[0].is_visible_in_tree() and beams[0].multimesh==beams[1].multimesh, "Two shared headlight volumes")
	w.lights()
	for i in 4:
		await process_frame
	check(not beams[0].is_visible_in_tree() and not beams[1].is_visible_in_tree(), "Manual headlight override")
	w.lights()
	d.set_lamps_enabled(false)
	check(s.shop_lights.all(func(light): return not light.visible), "Shop fill follows lamp switch")
	check(not s.halos.visible and d.mat.setts.next_pass==null and not d.road_finish.get_shader_parameter("street_lit"), "Lamp switch")
	d.set_lamps_enabled(true)
	w.menu.state.fog = 1
	w.menu._apply()
	await process_frame
	check(w.presentation.env.volumetric_fog_enabled==forward and beams[0].visible!=forward, "Single scattering path")
	var mist = w.presentation._road_mist
	var rain = w.get_node("Rain")
	check((mist != null and mist.visible) == forward, "Storm mist follows renderer")
	check(rain._fall.material_override.shader == (rain.FALL_LIT if forward else rain.FALL), "Rain lighting path")
	if forward:
		check(w.view.beams[0].light_volumetric_fog_energy > 3.0 and d.lanterns[0].light_volumetric_fog_energy > 1.0, "Wet street scattering")
		check(w.presentation.env.fog_depth_end < 100, "Rain shortens atmospheric range")
	w.select_map(1)
	check(not beams[0].visible, "No city beams on empty map")
	check((not mist or not mist.visible) and rain._fall.material_override.shader == rain.FALL, "No city mist or lit rain on empty map")
	for i in 4:
		await physics_frame
	w.select_map(0)
	for i in 4:
		await physics_frame
	check(w.in_city and d.is_inside_tree() and s.halos.visible, "City relit after map return")
	check(w.presentation._road_mist == mist and (not forward or mist.visible), "Mist reused after map switch")
	w.menu.state.merge({"night":0,"weather":0,"fog":0},true)
	w.menu._apply()
	await process_frame
	check((not mist or not mist.visible) and w.presentation.env.fog_depth_end == 145.0, "Dry visibility restored")
	check(tex==s.texture and not beams[0].visible and not s.halos.visible and d.mat.setts.next_pass==null, "Day and atlas reuse")
	check(s.shop_lights.all(func(light): return not light.visible), "Shop fill off by day")
	var intact: PackedByteArray = s.image.get_data()
	for index in [4, 0, 0, -1, 6, 2, 1, 3]:
		s.extinguish(index)
	check(s.disabled.size() == 5 and not s.disabled.has(5), "Duplicate and invalid impacts ignored")
	check(s.image.get_data() == intact, "Impacts queue one atlas update")
	await process_frame
	var rebuilt := preload("res://game/world/slice_district/StreetLighting.gd").new()
	rebuilt.emitters.assign(s.emitters)
	rebuilt.main_lamps.assign(s.main_lamps)
	rebuilt.disabled = s.disabled.duplicate()
	rebuilt.image = s.windows.duplicate()
	rebuilt._bake_lamps()
	check(s.image.get_data() != intact and s.image.get_data() == rebuilt.image.get_data(), "Batched atlas matches full rebuild byte for byte")
	check(s.halos.multimesh.visible_instance_count == 1, "Only one halo remains")
	if DisplayServer.get_name() != "headless":
		s.halos.show()
		await RenderingServer.frame_post_draw
		var remaining: Vector3 = s.halos.multimesh.get_instance_transform(0).origin
		check(remaining.is_equal_approx(s.emitters[5]), "Intact halo at %s, expected %s" % [remaining, s.emitters[5]])
		check(s.texture.get_image().get_data() == rebuilt.image.get_data(), "Uploaded atlas matches full rebuild")
	rebuilt.halos.free()
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	print("G9 failures ",failures)
	quit(int(failures>0))
