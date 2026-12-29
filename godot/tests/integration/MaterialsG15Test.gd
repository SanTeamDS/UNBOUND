extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 45: await physics_frame
	var display: Node3D = w.player.rig.body.get_node_or_null("DenimDisplay")
	if not display or not display.is_visible_in_tree():
		push_error("Missing visible Denim display")
		quit(1)
		return
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var found := {}
	for mesh: MeshInstance3D in display.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree(): continue
		for i in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(i) as StandardMaterial3D
			if not source or source.resource_name not in ["Skin","Indigo","Navy","Check"]: continue
			var key := source.resource_name
			var mat := mesh.get_active_material(i) as StandardMaterial3D
			check(mat != null and mat != source, key+" local override")
			if not mat: continue
			found[key] = true
			check(mat.albedo_texture == source.albedo_texture and mat.normal_enabled and mat.normal_texture != null and mat.roughness_texture != null,key+" PBR")
			if key == "Skin":
				check(mat.subsurf_scatter_enabled == forward and not mat.anisotropy_enabled,"Skin renderer")
				if forward:
					check(mat.subsurf_scatter_skin_mode and mat.subsurf_scatter_strength > 0.0,"Skin scattering")
				else:
					check(mat.backlight_enabled and mat.backlight.r > mat.backlight.b,"Warm backlight")
			else:
				check(mat.anisotropy_enabled and absf(mat.anisotropy)>0.1 and not mat.subsurf_scatter_enabled,key+" fiber direction")
	check(found.size()==4,"Visible skin, denim, flannel and jersey")
	for level in [0,2]:
		w.menu.state.merge({"finish":level,"coat":int(level>0)},true)
		w.menu._apply()
		var paint: ShaderMaterial = w.view.paint
		check(paint.get_shader_parameter("surface_detail")==level and (paint.get_shader_parameter("coat")>0.0)==(level>0),"Paint profile %d"%level)
		var glass: StandardMaterial3D = w.view._glass
		check(glass.uv1_triplanar==(level==2) and (glass.roughness_texture!=null)==(level==2),"Glass detail %d"%level)
		for lens in [w.view.front,w.view.rear,w.view.reverse]:
			check((lens.emission_texture != null) == (level > 0) and lens.uv1_triplanar == (level > 0),"Lamp profile %d"%level)
			if level > 0:
				check(lens.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY and lens.emission_texture == w.view.front.emission_texture,"Shared prism preserves lamp colour")
		var count := 0
		for material in w.view._finishes:
			if material.shader == preload("res://vehicles/unbound/view/hardware.gdshader") and material.get_shader_parameter("metal")>0.5:
				count += 1
				check(material.get_shader_parameter("surface_detail")==level,"Metal profile %d"%level)
		check(count>0,"Metal attached")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	print("G15 failures ",failures)
	quit(int(failures > 0))
