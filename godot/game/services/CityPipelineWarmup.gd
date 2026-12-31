extends SubViewport
## Draw representative surfaces once without adding anything to city cameras,
## reflection probes or shadow maps. Share resources, never mutate live batches.

func prepare(stage: Node) -> void:
	# Allow five mip levels even for half-resolution post-processing.
	size = Vector2i(64, 64)
	own_world_3d = true
	msaa_3d = stage.get_viewport().msaa_3d
	positional_shadow_atlas_size = 0
	render_target_update_mode = UPDATE_ONCE
	gui_disable_input = true
	var camera := Camera3D.new()
	camera.position.z = 3.0
	camera.environment = stage.presentation.env
	add_child(camera)
	var halo := MeshInstance3D.new()
	halo.mesh = stage.get_node("Night").fill.get_child(1).mesh
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)
	var rain = stage.get_node("Rain")
	for source in [rain._fall, rain._spray, rain._glass, rain._wipers]:
		_sample(source.multimesh.mesh, source.material_override, true)
	var district = stage.city.district
	# Rooms and lamps use the same material features, with different uniforms.
	var lit: StandardMaterial3D = district.mat.light.duplicate()
	lit.emission_enabled = true
	stage.presentation.lamp_variant = lit
	_sample(district.geometry.box, lit)
	_sample(district.geometry.box, district.water_map.surface)
	_sample(district.geometry.box, district.street.pavement)
	_sample(district.geometry.box, district.cover.plaza_tiles)
	_sample(district.street.halos.multimesh.mesh, district.street.halos.material_override)
	for beam in stage.presentation._beam_nodes:
		_sample(beam.multimesh.mesh, beam.material_override)
		break
	for mirror in stage.mirrors._mirrors:
		var face := MeshInstance3D.new()
		face.mesh = mirror.face.mesh
		face.material_override = mirror.glass
		add_child(face)
	stage.add_child(self)
	RenderingServer.frame_post_draw.connect(queue_free, CONNECT_ONE_SHOT)

func _sample(mesh: Mesh, material: Material, custom := false) -> void:
	if not material:
		return
	var sample := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.use_custom_data = custom
	batch.instance_count = 1
	batch.set_instance_transform(0, Transform3D.IDENTITY)
	if custom:
		batch.set_instance_custom_data(0, Color(0.5, 0.5, 0.5, 0.5))
	sample.multimesh = batch
	sample.material_override = material
	sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sample)
