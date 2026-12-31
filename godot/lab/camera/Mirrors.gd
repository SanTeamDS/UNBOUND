extends Node

const DriveCamera = preload("res://lab/camera/DriveCamera.gd")
const WORLD := 1
const CABIN_ONLY := 1 << 18 # Layer 19, shared with the windshield effects.
const HZ := [0, 12, 24]

class Mirror:
	var face := MeshInstance3D.new()
	var viewport := SubViewport.new()
	var camera := Camera3D.new()
	var center: Vector3
	var normal: Vector3
	var side: int
	var remaining := 0.0
	var glass: ShaderMaterial
	var wet := -1.0

var _lab: Node
var _car: Node3D
var _quality := 0
var _active := false
var _mirrors: Array[Mirror] = []
var _layers: Dictionary[GeometryInstance3D, int] = {}

func bind(lab: Node) -> void:
	_lab = lab
	_car = lab.car
	process_priority = 1 # Follow DrivingLab's interpolated eye and orbit.
	set_process(_quality > 0)

func set_quality(level: int) -> void:
	level = clampi(level, 0, 2)
	if level == _quality:
		if level > 0:
			_sync_samples()
		return
	_quality = level
	if level == 0:
		_stop()
	elif _mirrors.is_empty() and is_instance_valid(_car):
		# Extract the exact glass triangles while applying the profile, before
		# the first cabin frame. Targets stay disabled until a face is visible.
		_build()
	else:
		for mirror in _mirrors:
			_configure(mirror)
	if level > 0:
		_sync_samples()
	set_process(level > 0 and is_instance_valid(_car))

# Allocate each enabled Forward+ target at load. Pipeline reuse alone
# doesn't allocate the depth, MSAA and reflection buffers of the side views.
func prepare_target() -> void:
	if not _quality or _mirrors.is_empty() or _active:
		return
	if RenderingServer.frame_post_draw.is_connected(_finish_preparation):
		return
	# Cover the road ahead and both sides in the three allocation draws.
	# The faces stay hidden until _process sets the actual reflected poses.
	var road := _car.global_transform.orthonormalized()
	road.origin += Vector3.UP * 2.5
	for mirror in _mirrors:
		var pose := road.rotated_local(Vector3.UP, mirror.side * PI * 0.5)
		if mirror.side == 0:
			pose = pose.rotated_local(Vector3.RIGHT, -0.3)
		mirror.camera.global_transform = pose
		mirror.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.frame_post_draw.connect(_finish_preparation, CONNECT_ONE_SHOT)

func _finish_preparation() -> void:
	if not _active:
		for mirror in _mirrors:
			mirror.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _sync_samples() -> void:
	# Forward+ can reuse the main view's multisample pipeline variants.
	# Keep Mobile's offscreen targets single-sampled.
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	var samples := get_viewport().msaa_3d
	for mirror in _mirrors:
		if mirror.viewport.msaa_3d != samples:
			mirror.viewport.msaa_3d = samples

func _configure(mirror: Mirror) -> void:
	var size := Vector2i(256, 72) if mirror.side == 0 else Vector2i(128, 80)
	mirror.viewport.size = size * _quality
	mirror.viewport.mesh_lod_threshold = 4.0 if _quality == 1 else 2.0
	mirror.camera.far = 110.0 if _quality == 1 else 200.0
	mirror.remaining = 0.0

func _build() -> void:
	var body := _car.get_node_or_null("VisualBody")
	if not body:
		return
	for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		for surface in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(surface)
			if not material:
				continue
			if material.resource_name.ends_with(" | Silver"):
				_add_mirror(part, part.mesh.surface_get_arrays(surface), 0)
			elif material.resource_name in ["HD_M_Silver_backed_mirrors","TrailSilver"]:
				var arrays := part.mesh.surface_get_arrays(surface)
				for side in [-1,0,1]:
					_add_mirror(part,arrays,side,true)
			elif material.resource_name == "Sport_Steel":
				var arrays := part.mesh.surface_get_arrays(surface)
				_add_mirror(part, arrays, -1)
				_add_mirror(part, arrays, 1)

func _add_mirror(part: MeshInstance3D, arrays: Array, side: int, hatch := false) -> void:
	# The side mirrors share a single surface with other steel trim. Copy only
	# the glass triangles, keeping the original contours and material intact.
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices := PackedVector3Array()
	var bounds := AABB()
	for i in range(0, source.size() if indices.is_empty() else indices.size(), 3):
		var point := source[i if indices.is_empty() else indices[i]]
		if hatch and (0 if absf(point.x)<0.5 else signf(point.x)) != side:
			continue
		if not hatch and side != 0 and (point.x * side < 0.82 or point.y < 1.0 or absf(point.z + 0.36) > 0.10):
			continue
		for j in 3:
			var v := source[i+j if indices.is_empty() else indices[i+j]]
			bounds = AABB(v, Vector3.ZERO) if vertices.is_empty() else bounds.expand(v)
			vertices.append(v)
	if vertices.is_empty() or bounds.size.x < 0.01 or bounds.size.y < 0.01:
		return
	var uv := PackedVector2Array()
	for v in vertices:
		# Rear-facing cameras point along +Z. Flip X for a driver's mirror.
		var p := v - bounds.position
		uv.append(Vector2(1.0 - p.x / bounds.size.x, 1.0 - p.y / bounds.size.y))
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_TEX_UV] = uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	var mirror := Mirror.new()
	mirror.side = side
	var viewport := mirror.viewport
	viewport.name = "RearView" if side == 0 else ("LeftView" if side < 0 else "RightView")
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport.positional_shadow_atlas_size = 0
	viewport.gui_disable_input = true
	viewport.canvas_cull_mask = 0
	add_child(viewport)
	var camera := mirror.camera
	camera.cull_mask = WORLD
	camera.fov = 18.0 if side == 0 else 30.0
	camera.near = 0.2
	viewport.add_child(camera)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://lab/camera/mirror.gdshader")
	mat.set_shader_parameter("reflection", viewport.get_texture())
	mat.set_shader_parameter("convex", side != 0)
	mirror.face.mesh = mesh
	mirror.face.material_override = mat
	mirror.glass = mat
	mirror.face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mirror.face.layers = CABIN_ONLY
	mirror.face.position.z = 0.0008
	mirror.face.hide()
	part.add_child(mirror.face)
	mirror.center = _car.to_local(part.to_global(bounds.get_center()))
	# Aim each mirror for the neutral eye. Reflect the live eye ray around
	# this fixed normal so a lean shifts the view, while a glance alone doesn't.
	var eye: Vector3 = _lab.rig.eye if hatch else DriveCamera.DRIVER_EYE
	var to_eye := (eye - mirror.center).normalized()
	var aim := Vector3(side * 0.34, -0.055 if side == 0 else -0.11, 1.0)
	mirror.normal = (to_eye + aim.normalized()).normalized()
	_configure(mirror)
	_mirrors.append(mirror)

func _exclude(part: GeometryInstance3D) -> void:
	if part and part.layers & WORLD:
		_layers[part] = part.layers
		part.layers = (part.layers & ~WORLD) | CABIN_ONLY

func _start() -> void:
	if _mirrors.is_empty():
		_build()
		_sync_samples()
		if _mirrors.is_empty():
			set_process(false)
			return
	# Keep other bits (notably Night's layer 18) and the main camera intact.
	for part in _car.find_children("*", "GeometryInstance3D", true, false):
		_exclude(part)
	_exclude(_lab.get_node_or_null("Contact"))
	_active = true

func _stop() -> void:
	if not _active:
		return
	for mirror in _mirrors:
		mirror.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if is_instance_valid(mirror.face):
			mirror.face.hide()
		mirror.remaining = 0.0
	for part in _layers:
		if is_instance_valid(part):
			part.layers = _layers[part]
	_layers.clear()
	_active = false

func _process(dt: float) -> void:
	if not _quality or not is_instance_valid(_car) or _lab.camera_mode != DriveCamera.CABIN:
		_stop()
		return
	if not _active:
		_start()
	var pose := _car.get_global_transform_interpolated()
	var eye: Camera3D = _lab.camera
	var interval: float = 1.0 / float(HZ[_quality])
	for mirror in _mirrors:
		var center := pose * mirror.center
		var edge := pose.basis.x * (0.12 if mirror.side == 0 else 0.09)
		if not (eye.is_position_in_frustum(center) or eye.is_position_in_frustum(center - edge)
				or eye.is_position_in_frustum(center + edge)):
			if mirror.face.visible:
				mirror.face.hide()
				mirror.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			mirror.remaining = 0.0
			continue
		# Update immediately on entry, then offset side views by half a period.
		# Preserve fractional frames without catching up after long stalls.
		if mirror.remaining > 0.0:
			mirror.remaining -= dt
			if mirror.remaining > 0.000001:
				continue
			mirror.remaining = interval + clampf(mirror.remaining, -interval * 0.5, 0.0)
		else:
			mirror.remaining = interval * (1.0 if mirror.side == 0 else 1.5)
			mirror.face.show()
		if mirror.side != 0 and "view" in _lab and mirror.wet != _lab.view.rain_rate:
			mirror.wet = _lab.view.rain_rate
			mirror.glass.set_shader_parameter("rain", mirror.wet)
		var ray := (center - eye.global_position).bounce(pose.basis * mirror.normal)
		mirror.camera.look_at_from_position(center, center + ray, pose.basis.y)
		mirror.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _exit_tree() -> void:
	_stop()
	for mirror in _mirrors:
		if is_instance_valid(mirror.face):
			mirror.face.queue_free()
