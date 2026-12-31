extends CompositorEffect
const MAX_LIGHTS := 8
const FRAME_BYTES := 2 * 64 + (9 + 3 * MAX_LIGHTS) * 16
var _local_lights := PackedFloat32Array()

# Publish the complete list together. Positions use the same interpolation as casters.
func snapshot_lights(sources: Array[Light3D]) -> void:
	var packed := PackedFloat32Array()
	for light in sources:
		if packed.size() == MAX_LIGHTS * 12: break
		var pose := light.get_global_transform_interpolated()
		var pos := pose.origin
		var axis := -pose.basis.z.normalized()
		var color := light.light_color.srgb_to_linear()
		var radius: float
		var cone := -1.0
		if light is SpotLight3D:
			radius = light.spot_range
			cone = cos(deg_to_rad(light.spot_angle))
		elif light is OmniLight3D:
			radius = light.omni_range
		else:
			continue
		packed.append_array([pos.x,pos.y,pos.z,radius,axis.x,axis.y,axis.z,cone,
			color.r,color.g,color.b,light.light_energy])
	_local_lights = packed

## Static Riverside instances share a BLAS per primitive mesh.
var failed := false
var rtao := false
var ao_quality := 1
var shadows := false
var gi := false
var reflections := false
var sunlight := Vector4.ZERO
var shadow_distance := 55.0
var gi_quality := 1
var shadow_quality := 1
var reflection_quality := 1
var history_epoch := 0
var _history_key := []
var _previous_view := Transform3D.IDENTITY
var _ping := false
var _previous_weather := Vector3.ZERO
var _gi_key := []
var _gi_view := Transform3D.IDENTITY
var _gi_weather := Vector3.ZERO
var _gi_frame := 0

# Apply sunlight before transparent water and rain. Both passes share the
# same acceleration structures and the same frame's skinned vertices.
class LightingPass extends CompositorEffect:
	var render: Callable

	func _init(callback: Callable, temporal: bool) -> void:
		render = callback
		needs_motion_vectors = temporal
		effect_callback_type = EFFECT_CALLBACK_TYPE_POST_SKY
		access_resolved_color = true
		access_resolved_depth = true

	func _render_callback(_type: int, data: RenderData) -> void:
		if render.is_valid(): render.call(data, true)

func lighting_pass() -> CompositorEffect:
	return LightingPass.new(_render, gi)

var actors := preload("WetRoadActors.gd").new()
var _rd: RenderingDevice
var _owned: Array[RID] = []
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _linear: RID
var _signs: RID
var _shops: RID
var _leaves: RID
var _road_roughness: RID
var _road_basins: RID
var _mesh_slots := PackedInt32Array()
var _frame: RID
var _materials: RID
var _tlas: RID
var _meshes: Array[PackedVector3Array] = []
var _instances: Array[RDAccelerationStructureInstance] = []
var _colors := PackedColorArray()
var _roads := PackedFloat32Array()
var _weather := Vector3.ZERO

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_color = true
	access_resolved_depth = true

func capture(stage: Node) -> void:
	var district: Node = stage.city.district
	_signs = district.mat.signage.get_shader_parameter("atlas").get_rid()
	_shops = district.mat.storefront.get_shader_parameter("atlas").get_rid()
	_leaves = district.mat.leaf.albedo_texture.get_rid()
	var roughness_texture: Texture2D = district.mat.asphalt.roughness_texture
	var basin_texture: Texture2D = district.road_finish.get_shader_parameter("basins")
	_road_roughness = roughness_texture.get_rid() if roughness_texture else RID()
	_road_basins = basin_texture.get_rid() if basin_texture else RID()
	var meshes := {}
	var heights := PackedFloat32Array()
	for node: MultiMeshInstance3D in district.reflection_batches:
		var key: String = district.reflection_batches[node]
		var batch := node.multimesh
		if not meshes.has(batch.mesh):
			meshes[batch.mesh] = _meshes.size()
			_meshes.append(batch.mesh.get_faces())
		for i in batch.instance_count:
			var pose := node.global_transform * batch.get_instance_transform(i)
			if key == "asphalt":
				var bounds: AABB = pose * batch.mesh.get_aabb()
				_roads.append_array([bounds.position.x, bounds.position.z, bounds.end.x, bounds.end.z])
				heights.append(bounds.end.y)
				_add_caster(meshes[batch.mesh], pose, Color(0.10,0.10,0.11,0))
				continue
			var item := RDAccelerationStructureInstance.new()
			item.transform = pose
			# Godot 4.8 requires a nonzero range even for inline ray queries.
			# No hit shader is invoked by rayQueryProceedEXT.
			item.hit_sbt_range = 1
			item.mask = 1
			if key in ["storefront","glazing","window","slate","glint"]: item.mask |= 8
			if key in ["metalwork","iron","zinc","copper"]: item.mask |= 16
			item.id = _colors.size()
			_mesh_slots.append(meshes[batch.mesh])
			_instances.append(item)
			var mat := district.mat[key] as StandardMaterial3D
			var tint := mat.albedo_color if mat else Color("896d58")
			if batch.use_colors: tint = batch.get_instance_color(i)
			tint = tint.srgb_to_linear()
			tint.a = 0.0
			if key == "light": tint.a = 1.6
			if key == "room": tint.a = 0.45
			if key in ["storefront", "signage"]:
				var tile := batch.get_instance_custom_data(i)
				# Negative alpha identifies atlas-backed quads in the hit shader.
				tint = Color(tile.r, tile.g, 0, -1 if key == "signage" else -2)
			_colors.append(tint)
	_roads.append_array(heights)
	var leaf_slot := _meshes.size()
	_meshes.append(district.geometry.spray.get_faces())
	for node: MultiMeshInstance3D in district.plant_nodes:
		if node.multimesh.mesh != district.geometry.spray or node.get_meta("rank") != 0: continue
		for i in node.multimesh.instance_count:
			_add_caster(leaf_slot, node.global_transform * node.multimesh.get_instance_transform(i))
			_instances.back().mask = 2
			_instances.back().flags = RenderingDevice.ACCELERATION_STRUCTURE_INSTANCE_FORCE_NO_OPAQUE_BIT
	var yard := stage.city.get_node_or_null("Cell_0_0") as Node3D
	if yard:
		for node in yard.get_children():
			if node is MultiMeshInstance3D:
				var batch: MultiMesh = node.multimesh
				var slot := _meshes.size()
				_meshes.append(batch.mesh.get_faces())
				var mat := batch.mesh.surface_get_material(0) as StandardMaterial3D
				var tint := mat.albedo_color.srgb_to_linear() if mat else Color(0.3,0.27,0.24)
				tint.a = 0.0
				for i in batch.instance_count:
					_add_caster(slot, node.global_transform * batch.get_instance_transform(i), tint)
			elif node is MeshInstance3D and node.name == "PracticeRamp":
				_add_caster(_meshes.size(), node.global_transform)
				_meshes.append(node.mesh.get_faces())
	# Only static geometry can be an intermediate diffuse vertex.
	_static_mesh_count = _meshes.size()
	actors.capture(stage, _meshes, _colors)
	actors.snapshot()
	failed = heights.size() != 4 or _instances.is_empty()

var _static_mesh_count := 0

func _pack_hit_data() -> PackedByteArray:
	# SSBO header, original TLAS tints, static instance offsets, shared BLAS normals.
	var data := PackedColorArray([Color(_colors.size(),0,0,0)])
	data.append_array(_colors)
	var first := data.size()
	data.resize(first + _instances.size() + actors.vehicle_count)
	var offsets := PackedInt32Array()
	for slot in _static_mesh_count:
		var faces := _meshes[slot]
		offsets.append(data.size()-1)
		for i in range(0, faces.size(), 3):
			var n := (faces[i+1]-faces[i]).cross(faces[i+2]-faces[i]).normalized()
			data.append(Color(n.x,n.y,n.z,0))
	for i in _instances.size():
		var mask := _instances[i].mask
		var rough := 0.47 if mask & 16 else (0.18 if _colors[i].a == -2 else 0.27)
		data[first + _instances[i].id] = Color(offsets[_mesh_slots[i]],rough,0,0)
	for i in actors.vehicle_count:
		var start := actors.finish_offsets[i]
		var end := actors.finish_offsets[i+1] if i+1 < actors.vehicle_count else actors.finish_ranges.size()
		data[first + actors.instances[i].id] = Color(data.size()-1+start,end-start,0,0)
	data.append_array(actors.finish_ranges)
	data[0].g = data.size()-1
	var bytes := data.to_byte_array()
	bytes.append_array(actors.finish_data)
	bytes.resize((bytes.size()+15) & ~15)
	actors.finish_data.clear()
	return bytes

func _add_caster(slot: int, pose: Transform3D, tint := Color(0.3,0.28,0.25,0)) -> void:
	var item := RDAccelerationStructureInstance.new()
	item.transform = pose
	item.hit_sbt_range = 1
	item.mask = 4
	item.id = _colors.size()
	_colors.append(tint)
	_mesh_slots.append(slot)
	_instances.append(item)

func set_weather(wet: float, night: bool, lamps: bool) -> void:
	_weather = Vector3(wet, float(night), float(night and lamps))

func _own(rid: RID) -> RID:
	if rid.is_valid(): _owned.append(rid)
	return rid

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		_owned.reverse()
		for rid in _owned: _rd.free_rid(rid)

func _prepare() -> bool:
	_rd = RenderingServer.get_rendering_device()
	var source := RDShaderSource.new()
	source.source_compute = SOURCE
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return false
	_shader = _own(_rd.shader_create_from_spirv(spirv))
	if not _shader.is_valid(): return false
	_pipeline = _rd.compute_pipeline_create(_shader)
	if not _pipeline.is_valid(): return false
	var shapes: Array[RID] = []
	for faces in _meshes:
		var bytes := faces.to_byte_array()
		var geometry := RDAccelerationStructureGeometry.new()
		geometry.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
		geometry.vertex_stride = 12
		geometry.vertex_count = faces.size()
		geometry.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
		geometry.vertex_buffer = _own(_rd.vertex_buffer_create(bytes.size(), bytes,
				RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT))
		var shape := _own(_rd.blas_create([geometry], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT))
		if not shape.is_valid() or _rd.blas_build(shape) != OK: return false
		shapes.append(shape)
	for i in _instances.size():
		_instances[i].blas = shapes[_mesh_slots[i]]
	_tlas = _own(_rd.tlas_create(_instances.size(), RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT))
	if not _tlas.is_valid() or _rd.tlas_build(_tlas, _instances) != OK: return false
	if not actors.prepare(_rd, shapes, _own): return false
	var hit_data := _pack_hit_data()
	_materials = _own(_rd.storage_buffer_create(hit_data.size(), hit_data))
	_frame = _own(_rd.uniform_buffer_create(FRAME_BYTES))
	_sampler = _own(_rd.sampler_create(RDSamplerState.new()))
	var linear := RDSamplerState.new()
	linear.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	linear.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_linear = _own(_rd.sampler_create(linear))
	_signs = RenderingServer.texture_get_rd_texture(_signs, true)
	_shops = RenderingServer.texture_get_rd_texture(_shops, true)
	_leaves = RenderingServer.texture_get_rd_texture(_leaves, false)
	_road_roughness = RenderingServer.texture_get_rd_texture(_road_roughness, false)
	_road_basins = RenderingServer.texture_get_rd_texture(_road_basins, false)
	_instances.clear()
	_mesh_slots.clear()
	_meshes.clear()
	_colors.clear()
	return _materials.is_valid() and _frame.is_valid() and _sampler.is_valid() \
		and _linear.is_valid() and _signs.is_valid() and _shops.is_valid() and _leaves.is_valid() \
		and _road_roughness.is_valid() and _road_basins.is_valid()

func _uniform(slot: int, kind: RenderingDevice.UniformType, rid: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.binding = slot
	uniform.uniform_type = kind
	if kind == RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE:
		uniform.add_id(_sampler if slot == 2 else _linear)
	uniform.add_id(rid)
	return uniform

func _render_callback(_type: int, data: RenderData) -> void:
	_render(data, false)

func _render(data: RenderData, before_transparency: bool) -> void:
	if failed: return
	if not _rd and not _prepare():
		failed = true
		push_error("Riverside RT initialization failed")
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers or buffers.get_view_count() != 1: return
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1: return
	var first_pass := before_transparency or not (shadows or gi or rtao)
	if first_pass and not actors.update(_rd):
		failed = true
		return
	var half_size := (size + Vector2i.ONE) / 2
	var scene := data.get_render_scene_data()
	var view := scene.get_cam_transform()
	var projection := scene.get_cam_projection() * Projection(view.affine_inverse())
	var frame := PackedFloat32Array()
	for matrix: Projection in [projection, projection.inverse()]:
		for i in 4:
			var v: Vector4 = matrix[i]
			frame.append_array([v.x, v.y, v.z, v.w])
	var p := view.origin
	var weather := _weather
	var lights := _local_lights if shadows else PackedFloat32Array()
	frame.append_array([p.x, p.y, p.z, weather.x, weather.y, weather.z, shadow_distance, lights.size() / 12.0])
	frame.append_array(_roads)
	var light := sunlight
	frame.append_array([light.x, light.y, light.z, light.w])
	frame.append_array([float(gi_quality), float(shadow_quality), float(reflection_quality), float(_gi_frame % 16)])
	if first_pass:
		frame.append_array(lights)
		frame.resize(FRAME_BYTES / 4)
		var bytes := frame.to_byte_array()
		if bytes.size() != FRAME_BYTES or _rd.buffer_update(_frame, 0, FRAME_BYTES, bytes) != OK:
			failed = true
			push_error("RT Frame upload failed (%d bytes)" % bytes.size())
			return
	if not buffers.has_texture(&"wet_rt", &"hits"):
		buffers.create_texture(&"wet_rt", &"hits", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				RenderingDevice.TEXTURE_USAGE_STORAGE_BIT, RenderingDevice.TEXTURE_SAMPLES_1, half_size, 1, 1, true, false)
	var hits := buffers.get_texture_slice(&"wet_rt", &"hits", 0, 0, 1, 1)
	# The two effects can run on the same camera. Never reuse their histories.
	var velocity := buffers.get_depth_layer(0)
	var history: Array[RID] = [hits,hits,hits,hits]
	var valid := false
	var last_view := _gi_view if before_transparency else _previous_view
	var previous := last_view.origin
	if not before_transparency or gi:
		var motion := buffers.get_velocity_layer(0)
		if motion.is_valid(): velocity = motion
		var context := &"diffuse_rt" if before_transparency else &"wet_rt"
		var key := [history_epoch, size, hits, reflection_quality, shadows, gi, gi_quality, rtao, ao_quality]
		var last_key := _gi_key if before_transparency else _history_key
		var last_weather := _gi_weather if before_transparency else _previous_weather
		valid = motion.is_valid() and key == last_key and previous.distance_to(p) < 1.0 \
			and view.basis.z.dot(last_view.basis.z) > 0.97 and weather.distance_to(last_weather) < 0.08
		if not motion.is_valid(): key.clear()
		if before_transparency:
			_gi_view = view
			_gi_key = key
			_gi_weather = weather
			_gi_frame += 1
		else:
			_previous_view = view
			_history_key = key
			_previous_weather = weather
			_ping = not _ping
		var swap := (_gi_frame & 1) if before_transparency else int(_ping)
		var names := [&"color_a",&"color_b",&"surface_a",&"surface_b"]
		for i in 4:
			var id: StringName = names[i ^ swap]
			if not buffers.has_texture(context,id):
				valid = false
				buffers.create_texture(context,id,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
					RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,RenderingDevice.TEXTURE_SAMPLES_1,half_size,1,1,true,false)
			history[i] = buffers.get_texture_slice(context,id,0,0,1,1)
	var bindings := UniformSetCacheRD.get_cache(_shader, 0, [
		_uniform(0, RenderingDevice.UNIFORM_TYPE_IMAGE, buffers.get_color_layer(0)),
		_uniform(1, RenderingDevice.UNIFORM_TYPE_IMAGE, hits),
		_uniform(2, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, buffers.get_depth_layer(0)),
		_uniform(3, RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE, _tlas),
		_uniform(4, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, _materials),
		_uniform(5, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, _frame),
		_uniform(6, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, _signs),
		_uniform(7, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, _shops),
		_uniform(8, RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE, actors.tlas),
		_uniform(9, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, _leaves),
		_uniform(10, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, _road_roughness),
		_uniform(11, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, _road_basins),
		_uniform(12, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, velocity),
		_uniform(13, RenderingDevice.UNIFORM_TYPE_IMAGE, history[0]),
		_uniform(14, RenderingDevice.UNIFORM_TYPE_IMAGE, history[1]),
		_uniform(15, RenderingDevice.UNIFORM_TYPE_IMAGE, history[2]),
		_uniform(16, RenderingDevice.UNIFORM_TYPE_IMAGE, history[3])])
	if not bindings.is_valid():
		failed = true
		return
	var cmd := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cmd, _pipeline)
	_rd.compute_list_bind_uniform_set(cmd, bindings, 0)
	var passes := [0, 5, 1]
	if before_transparency:
		passes = []
		if shadows:
			# Reuse hits before GI and AO. Highest quality retains native sampling.
			passes = [2] if shadow_quality >= 2 else [9, 10]
		if gi: passes.append_array([3, 6, 4])
		if rtao: passes.append_array([7, 8])
	for i in passes.size():
		var stage: int = passes[i]
		if i > 0: _rd.compute_list_add_barrier(cmd)
		var extent := half_size if stage in [0, 3, 5, 6, 7, 9] else size
		var params := PackedFloat32Array([previous.x,previous.y,previous.z,float(valid)]).to_byte_array()
		params.append_array(PackedInt32Array([stage, ao_quality if rtao else -1]).to_byte_array())
		_rd.compute_list_set_push_constant(cmd, params, params.size())
		_rd.compute_list_dispatch(cmd, ceili(extent.x / 8.0), ceili(extent.y / 8.0), 1)
	_rd.compute_list_end()

const SOURCE := """
#version 460
#extension GL_EXT_ray_query : require

layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0, rgba16f) uniform image2D scene_color;
layout(set = 0, binding = 1, rgba16f) uniform image2D reflection;
layout(set = 0, binding = 2) uniform sampler2D scene_depth;
layout(set = 0, binding = 3) uniform accelerationStructureEXT district;
layout(set = 0, binding = 4, std430) readonly buffer HitMaterials { vec4 hit_header; vec4 materials[]; };
layout(set = 0, binding = 5, std140) uniform Frame {
	mat4 view_projection;
	mat4 inv_view_projection;
	vec4 camera_wetness;
	vec4 lighting;
	vec4 roads[4];
	vec4 road_heights;
	vec4 sunlight;
	vec4 rt_quality;
	vec4 lights[24];
};
layout(set = 0, binding = 6) uniform sampler2D signs;
layout(set = 0, binding = 7) uniform sampler2D shops;
layout(set = 0, binding = 8) uniform accelerationStructureEXT actors;
layout(set = 0, binding = 9) uniform sampler2D leaves;
layout(set = 0, binding = 10) uniform sampler2D road_roughness;
layout(set = 0, binding = 11) uniform sampler2D road_basins;
layout(set=0,binding=12) uniform sampler2D velocity;
layout(set=0,binding=13,rgba16f) uniform readonly image2D old_color;
layout(set=0,binding=14,rgba16f) uniform image2D filtered;
layout(set=0,binding=15,rgba16f) uniform readonly image2D old_surface;
layout(set=0,binding=16,rgba16f) uniform image2D surface;
layout(push_constant, std430) uniform Pass { vec4 previous; int composite; int ao_quality; };

vec3 world_position(vec2 uv, float depth) {
	vec4 p = inv_view_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return p.xyz / p.w;
}

float road_coverage(vec3 p) {
	float coverage = 0.0;
	for (int i = 0; i < 4; ++i) {
		vec4 road = roads[i];
		vec2 edge = min(p.xz - road.xy, road.zw - p.xz);
		float top = 1.0 - smoothstep(0.005, 0.015, abs(p.y - road_heights[i]));
		coverage = max(coverage, top * smoothstep(0.0, 0.16, min(edge.x, edge.y)));
	}
	return coverage;
}

float road_film(vec2 xz) {
	float basin = textureLod(road_basins, fract(xz / 128.0), 0.0).r;
	float depth_mm = 16.0 * (basin + camera_wetness.w - 1.0);
	return smoothstep(0.0, 0.10, basin) * smoothstep(-1.6, 2.4, depth_mm);
}

vec3 facade(vec4 material, vec2 uv, bool diffuse, vec3 pane_ray) {
	float id = material.x;
	float seed = material.y;
	// Use the same emission as the raster pane, even for an off-screen hit.
	float lamp = lighting.y;
	if (material.a == -1.0) {
		vec2 tile = vec2(mod(id, 2.0), floor(id * 0.5));
		vec3 paint = textureLod(signs, (tile + clamp(uv, 0.012, 0.988)) * vec2(0.5, 0.125), 1.0).rgb;
		float lit = (id >= 7.0 && id <= 9.0) || id == 15.0 ? 0.0 : lamp;
		return paint * (mix(0.47, 0.075, lighting.x) + vec3(1.0, 0.85, 0.66) *
			(0.65 + 0.25 * seed) * (1.0 - 0.65 * uv.y) * lit);
	}
	vec2 tile = vec2(mod(id, 4.0), floor(id * 0.25));
	vec2 sample_uv = uv;
	float transmission = 1.0;
	if (!diffuse) {
		// Follow the reflected ray into the same box as the visible pane.
		vec2 p = uv - 0.5;
		vec2 slope = pane_ray.xy / max(pane_ray.z, 0.02);
		vec2 wall = (0.5 - sign(slope)*p) / max(abs(slope),vec2(0.0001));
		float depth = 1.35 + seed * 0.65;
		float t = min(depth,min(wall.x,wall.y));
		vec2 room_uv = (p+slope*t)/(1.0+vec2(0.28,0.46)*(t/depth));
		sample_uv = 0.5 + mix(p,room_uv,1.0-smoothstep(13.0,36.0,pane_ray.z));
		transmission -= 0.23*smoothstep(0.40,0.50,max(abs(p.x),abs(p.y)));
	}
	vec3 room = textureLod(shops, (tile + clamp(sample_uv, 0.01, 0.99)) * vec2(0.25, 0.5), 1.0).rgb;
	vec3 bulb = mix(vec3(1.0, 0.57, 0.26), vec3(0.73, 0.86, 1.0), fract(seed * 7.3));
	float occupied = step(id < 5.0 ? 0.12 : 0.46, seed);
	// Average a small patch of the shop interior for diffuse transport only.
	if (diffuse && lamp > 0.0 && occupied > 0.0) {
		vec2 center = (tile + vec2(0.5)) * vec2(0.25,0.5);
		vec3 fill = textureLod(shops,center,4.0).rgb;
		room = mix(room,fill,0.32);
		return room * (0.025 + bulb * (1.1 + fract(seed*13.7)) * (id < 5.0 ? 2.8 : 1.4));
	}
	float strip = 1.0-smoothstep(0.0,0.24,abs(sample_uv.y-0.23));
	float pool = 1.0-smoothstep(0.18,0.51,abs(uv.x-0.5));
	float gain = 1.05+pool*(0.52+0.85*strip-0.38*uv.y);
	return room * transmission * (mix(0.28, 0.025, lighting.x) + bulb * occupied * lamp * gain * (1.1 + fract(seed * 13.7)));
}

bool blocked(vec3 origin, vec3 direction);

vec3 hit_color(vec3 point, vec4 material, vec2 local_uv, bool diffuse, vec3 incoming, vec3 pane_ray) {
	// Visible hits borrow the fully shaded raster color. Off-screen or hidden
	// hits use the district instance's diffuse tint and night emission.
	vec3 radiance = material.rgb * mix(0.47, 0.075, lighting.x);
	radiance += material.rgb * material.a * lighting.y;
	if (material.a < 0.0) {
		radiance = facade(material, local_uv, diffuse, pane_ray);
		// Camera-space parallax is wrong for a ray arriving from the road.
		if (!diffuse && material.a == -2.0) return radiance;
		// Use emitter intensity independently of on-screen exposure.
		if (diffuse && lighting.y > 0.0) return radiance;
	}
	if (diffuse && material.a >= 0.0) {
		// Estimate irradiance at hidden surfaces. Reject sunlight behind occluders.
		vec3 sample_point = point - incoming * 0.014;
		float sun = lighting.x > 0.5 || blocked(sample_point, sunlight.xyz) ? 0.0 : sunlight.w;
		radiance = material.rgb * (mix(vec3(0.12,0.15,0.20), vec3(0.009,0.012,0.022), lighting.x) + vec3(1.0,0.91,0.76)*sun*0.32 + material.a * lighting.y);
	}
	vec4 clip = view_projection * vec4(point, 1.0);
	if (clip.w <= 0.0) return radiance;
	vec3 ndc = clip.xyz / clip.w;
	vec2 uv = ndc.xy * 0.5 + 0.5;
	vec2 edge = min(uv, 1.0 - uv);
	float interior = smoothstep(0.0, 0.085, min(edge.x, edge.y));
	if (interior <= 0.0 || ndc.z <= 0.0 || ndc.z > 1.0) return radiance;
	ivec2 pixel = ivec2(uv * vec2(imageSize(scene_color)));
	float depth = texelFetch(scene_depth, pixel, 0).r;
	if (depth <= 0.0) return radiance;
	float mismatch = distance(world_position(uv, depth), point);
	float visible = interior * (1.0 - smoothstep(0.065, 0.32, mismatch));
	vec3 raster = imageLoad(scene_color, pixel).rgb;
	if (diffuse && material.a >= 0.0) {
		// Avoid transferring sharp specular highlights to the receiver.
		float brightness = dot(raster,vec3(0.2126,0.7152,0.0722));
		vec3 pigment = material.rgb / max(0.08,dot(material.rgb,vec3(0.2126,0.7152,0.0722)));
		raster = mix(raster,brightness*pigment,0.36);
		visible *= 0.78;
	}
	return mix(radiance, raster, visible);
}

vec3 neighbor(ivec2 pixel, ivec2 size) {
	pixel = clamp(pixel, ivec2(0), size - 1);
	return world_position((vec2(pixel) + 0.5) / vec2(size), texelFetch(scene_depth, pixel, 0).r);
}

vec3 tangent_at(vec3 p, ivec2 pixel, ivec2 axis, ivec2 size) {
	vec3 a = neighbor(pixel + axis, size) - p;
	vec3 b = p - neighbor(pixel - axis, size);
	return dot(a,a) < dot(b,b) ? a : b;
}

float occluder_distance(vec3 origin, vec3 direction, float reach, bool any_hit) {
	uint flags = any_hit ? gl_RayFlagsTerminateOnFirstHitEXT : gl_RayFlagsNoneEXT;
	rayQueryEXT q;
	rayQueryInitializeEXT(q, district, flags, 255, origin, 0.002, direction, reach);
	while (rayQueryProceedEXT(q)) {
		// Only leaf cards have non-opaque instances. Their cropped geometry
		// retains the original atlas coordinates relative to the card centre.
		vec3 local = rayQueryGetIntersectionObjectRayOriginEXT(q, false) +
			rayQueryGetIntersectionObjectRayDirectionEXT(q, false) * rayQueryGetIntersectionTEXT(q, false);
		vec2 uv = vec2(0.5 + local.x, 0.5 - local.y);
		if (textureLod(leaves, uv, 0.0).a >= 0.43) rayQueryConfirmIntersectionEXT(q);
	}
	if (rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT) {
		reach = rayQueryGetIntersectionTEXT(q,true);
		if (any_hit) return 0.0;
	}
	rayQueryInitializeEXT(q, actors, flags, 255, origin, 0.002, direction, reach);
	while (rayQueryProceedEXT(q)) {}
	if (rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT)
		return any_hit ? 0.0 : rayQueryGetIntersectionTEXT(q,true);
	return reach;
}

bool blocked_to(vec3 origin, vec3 direction, float reach) {
	return occluder_distance(origin,direction,reach,true)<reach;
}

bool blocked(vec3 origin, vec3 direction) {
	return blocked_to(origin,direction,110.0);
}

// Reflection rays see the district. Diffuse rays also see the ground and yard.
vec3 trace_surface(vec3 origin, vec3 direction, bool diffuse, out float distance_to_hit, out bool moving,
		bool extend_path, out vec3 normal, out vec3 pigment) {
	normal = pigment = vec3(0);
	float reach = diffuse ? 15.0 : 55.0;
	rayQueryEXT query;
	float bias = diffuse ? 0.012 : 0.06;
	rayQueryInitializeEXT(query, district, gl_RayFlagsOpaqueEXT, diffuse ? 5 : 1, origin, bias, direction, reach);
	while (rayQueryProceedEXT(query)) {}
	bool static_hit = rayQueryGetIntersectionTypeEXT(query, true) == gl_RayQueryCommittedIntersectionTriangleEXT;
	distance_to_hit = static_hit ? rayQueryGetIntersectionTEXT(query, true) : reach;
	rayQueryEXT actor;
	// Loose props (bit 2) also occlude diffuse rays.
	rayQueryInitializeEXT(actor, actors, gl_RayFlagsOpaqueEXT, diffuse ? 3 : 1, origin, bias, direction, distance_to_hit);
	while (rayQueryProceedEXT(actor)) {}
	moving = rayQueryGetIntersectionTypeEXT(actor, true) == gl_RayQueryCommittedIntersectionTriangleEXT;
	if (!moving && !static_hit) return vec3(0.0);
	if (moving) distance_to_hit = rayQueryGetIntersectionTEXT(actor, true);
	int index = moving ? rayQueryGetIntersectionInstanceCustomIndexEXT(actor, true)
		: rayQueryGetIntersectionInstanceCustomIndexEXT(query, true);
	vec3 hit = origin + direction * distance_to_hit;
	vec2 uv = vec2(0.0);
	vec3 pane_ray = vec3(0.0);
	if (materials[index].a < 0.0) {
		pane_ray = rayQueryGetIntersectionObjectRayDirectionEXT(query,true) * vec3(1,-1,-1) * distance_to_hit;
		vec3 local = rayQueryGetIntersectionWorldToObjectEXT(query, true) * vec4(hit, 1.0);
		uv = local.xy * vec2(1.0, -1.0) + 0.5;
	}
	vec4 mat = materials[index];
	if (extend_path && !moving && mat.a == 0.0 && distance_to_hit < 12.0) {
		int first = int(materials[int(hit_header.x)+index].x);
		vec3 local_n = materials[first+rayQueryGetIntersectionPrimitiveIndexEXT(query,true)].xyz;
		vec3 n = transpose(mat3(rayQueryGetIntersectionWorldToObjectEXT(query,true))) * local_n;
		n *= inversesqrt(max(dot(n,n),1e-18));
		normal = faceforward(n,direction,n);
		pigment = clamp(mat.rgb,vec3(0),vec3(0.85));
	}
	// The actor TLAS has one diffuse tint per part. Sampling the camera's
	// glossy paint and tiny lamp pixels here creates isolated red fireflies.
	if (moving && diffuse) {
		float sun = blocked(hit - direction * 0.014, sunlight.xyz) ? 0.0 : sunlight.w;
		return mat.rgb * (mix(0.17, 0.015, lighting.x) + 0.22 * sun);
	}
	return hit_color(hit, mat, uv, diffuse, direction, pane_ray);
}

vec3 trace_surface(vec3 origin, vec3 direction, bool diffuse, out float travel, out bool moving) {
	vec3 unused_n, unused_rgb;
	return trace_surface(origin,direction,diffuse,travel,moving,false,unused_n,unused_rgb);
}

vec3 secondary_light(vec3 hit, vec3 n, vec2 seed) {
	vec3 t = normalize(cross(abs(n.y)<0.95 ? vec3(0,1,0) : vec3(1,0,0),n));
	float a = 6.2831853 * seed.x;
	vec3 d = sqrt(1.0-seed.y)*n + sqrt(seed.y)*(cos(a)*t + sin(a)*cross(n,t));
	float travel;
	bool actor;
	vec3 light = trace_surface(hit+n*0.018,d,true,travel,actor);
	return min(light,vec3(1.35)) * (1.0-smoothstep(4.0,12.0,travel));
}

vec3 surface_normal(vec3 point, ivec2 pixel, ivec2 size) {
	vec3 dx = tangent_at(point, pixel, ivec2(1,0), size);
	vec3 dy = tangent_at(point, pixel, ivec2(0,1), size);
	vec3 n = cross(dy, dx);
	return n * inversesqrt(max(dot(n,n), 1e-18));
}

// Rotate the hemisphere over a 16-frame cycle, independent of reflection history.
void gather_gi(ivec2 cell, ivec2 pixel, ivec2 size, vec3 point) {
	float dist = distance(point, camera_wetness.xyz);
	if (dist > 42.0) return;
	vec3 n = surface_normal(point, pixel, size);
	if (dot(n,n) < 0.5) return;
	vec3 axis = abs(n.y) < 0.95 ? vec3(0,1,0) : vec3(1,0,0);
	vec3 tangent = normalize(cross(axis, n));
	vec3 bitangent = cross(n, tangent);
	vec3 origin = point + n * max(0.012, dist * 0.0015);
	float rotation = 6.2831853 * fract(rt_quality.w*0.618034 + 52.982 * fract(dot(vec2(cell), vec2(0.06711056, 0.00583715))));
	vec3 sum = vec3(0);
	float enclosure = 0.0;
	int ray_count = 4 + int(rt_quality.x) * 2;
	for (int i = 0; i < 8; ++i) {
		if (i >= ray_count) continue;
		float r2 = (float(i) + 0.5) / float(ray_count);
		float angle = rotation + float(i) * 2.399963;
		vec3 direction = sqrt(1.0-r2)*n + sqrt(r2)*(cos(angle)*tangent + sin(angle)*bitangent);
		float travel;
		bool actor;
		// Stratify over primary rays and compensate for the sampling probability.
		int stride = rt_quality.x > 1.5 ? 2 : 3;
		bool extend_path = rt_quality.x > 0.5 && (i+cell.x+cell.y+int(rt_quality.w))%stride == 0;
		vec3 hit_n, pigment;
		vec3 bounce = trace_surface(origin,direction,true,travel,actor,extend_path,hit_n,pigment);
		float near_hit = 1.0 / (1.0 + travel * travel * 0.38);
		enclosure += near_hit * (1.0 - smoothstep(5.0, 15.0, travel));
		// A cosine-weighted hit already accounts for projected solid angle.
		float gain = 0.68 + 0.42 * near_hit;
		float weight = gain * (1.0 - smoothstep(5.0, 15.0, travel));
		sum += min(bounce, vec3(1.35)) * weight;
		if (dot(hit_n,hit_n)>0.5) {
			vec2 seed = fract(vec2(cell)*mat2(0.754878,0.56984,0.43861,0.32817)
				+ float(i)*vec2(0.41421,0.73205) + rt_quality.w*vec2(0.32472,0.61803));
			vec3 incoming = secondary_light(origin+direction*travel,hit_n,seed);
			sum += pigment * incoming * (float(stride)*weight);
		}
	}
	vec3 base = max(imageLoad(scene_color,pixel).rgb, vec3(0));
	vec3 albedo = clamp(sqrt(base)*mix(1.34,3.2,lighting.x),vec3(0.14),vec3(0.82));
	float cover = clamp(enclosure / float(ray_count),0.0,1.0);
	vec3 irradiance = sum / float(ray_count);
	float luminance = dot(irradiance,vec3(0.2126,0.7152,0.0722));
	// Preserve chroma in indirect light without lifting the whole street.
	irradiance = max(mix(vec3(luminance),irradiance,1.32),vec3(0));
	vec3 indirect = albedo * irradiance * mix(1.18,1.48,lighting.x);
	vec3 loss = min(base * 0.92,albedo * mix(0.36,0.048,lighting.x)) * cover;
	imageStore(surface,cell,vec4(n,dist));
	imageStore(reflection,cell,vec4(indirect-loss,dist));
}

void resolve_gi(ivec2 cell, ivec2 pixel, ivec2 size) {
	vec4 data = imageLoad(surface,cell);
	vec4 value = imageLoad(reflection,cell);
	if (previous.w>0.5 && data.w>0.0) {
		vec2 motion = texelFetch(velocity,pixel,0).xy;
		vec2 uv = (vec2(pixel)+0.5)/vec2(size);
		vec3 point = world_position(uv,texelFetch(scene_depth,pixel,0).r);
		vec2 old = vec2(cell)-motion*vec2(size)*0.5;
		float dist = distance(point,previous.xyz);
		vec3 sum = vec3(0);
		float total = 0.0;
		if (all(lessThan(abs(old-vec2(cell)),vec2(48)))) {
			for(int i=0;i<4;i++) {
				ivec2 q = ivec2(floor(old))+ivec2(i&1,i>>1);
				if(any(lessThan(q,ivec2(0))) || any(greaterThanEqual(q,imageSize(old_color)))) continue;
				vec4 prev = imageLoad(old_surface,q);
				if(abs(prev.w-dist)>max(0.035,0.015*dist) || dot(prev.xyz,data.xyz)<0.93) continue;
				vec2 b = 1.0-abs(vec2(q)-old);
				sum += imageLoad(old_color,q).rgb*b.x*b.y;
				total += b.x*b.y;
			}
		}
		if(total>0.1) {
			vec3 history = sum/total;
			float change = length(history-value.rgb);
			float limit = mix(0.18,0.08,lighting.x)+length(value.rgb);
			float trust = 0.88*total*(1.0-smoothstep(limit,2.0*limit,change));
			value.rgb = mix(value.rgb,history,trust);
		}
	}
	imageStore(filtered,cell,value);
}

// An 8x8 output group reads four half-resolution cells per axis plus a
// three-cell border. Preserve every bilateral tap and its depth weight.
shared vec4 gi_tile[100];
void apply_gi(ivec2 pixel, ivec2 size, vec3 point) {
	float dist = distance(point, camera_wetness.xyz);
	if (dist >= 42.0) return;
	// Reconstruct from the half-resolution light buffer before reflections
	// reuse it. Reject depth discontinuities at silhouettes.
	vec3 sum = vec3(0);
	float weights = 0.0;
	vec2 center = (vec2(pixel) - 1.0) * 0.5;
	for (int y = -3; y <= 3; ++y) {
		for (int x = -3; x <= 3; ++x) {
			ivec2 q = pixel/2 + ivec2(x,y);
			ivec2 tile = ivec2(gl_LocalInvocationID.xy)/2 + ivec2(x+3,y+3);
			vec4 sample_gi = gi_tile[tile.y*10+tile.x];
			vec2 delta = vec2(q) - center;
			float dz = (sample_gi.a - dist) / max(0.055, dist * 0.025);
			float w = exp2(-0.105 * dot(delta,delta) - dz*dz);
			sum += sample_gi.rgb * w;
			weights += w;
		}
	}
	vec4 base = imageLoad(scene_color, pixel);
	vec3 indirect = sum / max(weights, 0.01);
	float fade = 1.0 - smoothstep(28.0, 42.0, dist);
	// RTGI is a fill contribution. Bound both directions so a noisy half-res
	// sample cannot wash out lamps or erase local occlusion in corners.
	vec3 lower = -base.rgb * 0.42;
	vec3 upper = base.rgb * 0.34 + vec3(mix(0.072,0.049,lighting.x));
	base.rgb += clamp(indirect, lower, upper) * fade;
	imageStore(scene_color, pixel, base);
}

// Probe the perimeter first. Only the penumbra needs extra rays.
float disc_shadow(vec3 origin, vec3 axis, float reach, float spread, int probes, int budget) {
	// Rotate +Y to the light direction without switching axes as a headlight
	// crosses the old |z|=0.95 seam. Only the downward pole is singular.
	vec3 u = axis.y < -0.9999 ? normalize(cross(axis,vec3(0,0,1))) :
		vec3(1,0,0) - (axis+vec3(0,1,0))*(axis.x/(1.0+axis.y));
	vec3 v = cross(axis,u);
	float hits = 0.0;
	for (int i=0; i<budget; ++i) {
		if (i==probes && (hits==0.0 || hits==float(probes))) return hits/float(probes);
		float angle = i<probes ? float(i)*6.2831853/float(probes) : float(i)*2.39996323;
		float radius = i<probes ? 0.78 : sqrt((float(i-probes)+0.5)/float(budget-probes));
		vec3 ray = normalize(axis + spread*radius*(u*cos(angle)+v*sin(angle)));
		if (blocked_to(origin,ray,reach)) hits += 1.0;
	}
	return hits/float(budget);
}

// Both the district and interpolated actors occlude this short sky cone.
float ground_contact(vec3 origin, vec3 n, float dist) {
	if (dist>=14.0 || n.y<0.85 || abs(origin.y)>0.16) return 0.0;
	float cover = 0.0;
	for (int i=0; i<5; ++i) {
		float angle = float(i)*1.57079633;
		vec3 ray = normalize(vec3(cos(angle),1.25,sin(angle)));
		// Include static street furniture and loose props on raised sidewalks.
		float hit = occluder_distance(origin,i==4 ? vec3(0,1,0) : ray,0.55,false);
		cover += 1.0 - 0.48*smoothstep(0.018,0.19,hit) - 0.52*smoothstep(0.06,0.55,hit);
	}
	return cover*0.2*(1.0-smoothstep(8.0,14.0,dist));
}

vec3 shadow_visibility(ivec2 pixel, ivec2 size, vec3 point) {
	float dist = distance(point,camera_wetness.xyz);
	if (dist>=lighting.z) return vec3(1);
	vec3 n = surface_normal(point,pixel,size);
	vec3 origin = point + n*clamp(dist*0.00055,0.003,0.035);
	int quality = int(rt_quality.y);
	float sun = sunlight.w*max(dot(n,sunlight.xyz),0.0);
	vec3 total = vec3(sun + mix(0.48,0.09,lighting.x));
	vec3 loss = vec3(0);
	if (sun>0.0)
		loss = sun*vec3(1.05,0.99,0.85)*disc_shadow(origin,sunlight.xyz,110.0,0.011,4,4+4*quality);
	for (int i=0; i<int(lighting.w); ++i) {
		vec4 source = lights[3*i];
		vec4 cone = lights[3*i+1];
		vec4 power = lights[3*i+2];
		vec3 delta = source.xyz-origin;
		float d = length(delta);
		if (d>=source.w || d<0.25) continue;
		vec3 axis = delta/d;
		float gain = max(dot(n,axis),0.0);
		bool spot = cone.w>-1.0;
		if (spot) gain *= smoothstep(cone.w,1.0,dot(-axis,cone.xyz));
		else gain *= 1.0-smoothstep(22.0,30.0,distance(source.xyz,camera_wetness.xyz));
		float falloff = 1.0-d/source.w;
		gain *= power.w*falloff*falloff/(1.0+0.12*d*d);
		if (gain<0.002) continue;
		gain *= smoothstep(0.002,0.006,gain);
		vec3 weight = gain*power.rgb;
		total += weight;
		// Native spots already occlude direct light. Bound the residual
		// contact term so it cannot erase ambient fill behind a vehicle.
		loss += weight*(spot ? 0.12 : 1.0)*disc_shadow(origin,axis,d-(spot ? 0.19 : 0.09),
			(spot ? 0.105 : 0.24)/d,3,4+2*quality);
	}
	// Approximate the direct fraction in combined HDR. Preserve sky and GI fill.
	vec3 visibility = (1.0-min(loss/total,vec3(0.84)))*(1.0-(ao_quality<0 ? 0.68*ground_contact(origin,n,dist) : 0.0));
	return mix(visibility,vec3(1),smoothstep(lighting.z*0.83,lighting.z,dist));
}

// Reconstruct from the four surrounding samples on the same depth layer.
// Re-trace thin foreground details when all four samples missed them.
vec3 resolve_shadow(ivec2 pixel, ivec2 size, vec3 point) {
	float dist = distance(point,camera_wetness.xyz);
	if (dist>=lighting.z) return vec3(1);
	vec2 at = (vec2(pixel)-1.0)*0.5;
	ivec2 lo = ivec2(floor(at));
	vec2 f = fract(at);
	vec3 sum = vec3(0);
	float total = 0.0;
	for (int i=0;i<4;i++) {
		ivec2 offset = ivec2(i&1,i>>1);
		vec4 tap = imageLoad(reflection,clamp(lo+offset,ivec2(0),imageSize(reflection)-1));
		vec2 b = mix(1.0-f,f,vec2(offset));
		float w = b.x*b.y*(1.0-smoothstep(0.006,0.025,abs(tap.a-dist)/max(dist,1.0)));
		sum += tap.rgb*w;
		total += w;
	}
	if (total<0.05) return shadow_visibility(pixel,size,point);
	return sum/total;
}

void shade_shadows(ivec2 pixel, ivec2 size, vec3 point) {
	vec3 visibility = composite==10 ? resolve_shadow(pixel,size,point) : shadow_visibility(pixel,size,point);
	if (all(equal(visibility,vec3(1)))) return;
	vec4 base = imageLoad(scene_color,pixel);
	imageStore(scene_color,pixel,vec4(base.rgb*visibility,base.a));
}

// Surface stores distance, normal.xz and roughness. Zero distance marks
// non-road pixels. Reject dynamic hits because road velocity tracks only
// the receiver, not the reflected actor.
void resolve_road(ivec2 cell, ivec2 source, ivec2 size) {
	vec4 center = imageLoad(reflection, cell);
	vec4 info = imageLoad(surface, cell);
	if (info.x == 0.0) {
		imageStore(filtered, cell, vec4(0));
		return;
	}
	vec4 sum = center * 4.0;
	float total = 4.0;
	vec3 low = center.rgb, high = center.rgb;
	ivec2 limit = imageSize(reflection)-1;
	for (int y=-1; y<=1; ++y) {
		for (int x=-1; x<=1; ++x) {
			if (x==0 && y==0) continue;
			ivec2 q = clamp(cell+ivec2(x,y),ivec2(0),limit);
			vec4 other = imageLoad(surface,q);
			if (abs(other.x-info.x)>0.045*abs(info.x) || abs(other.w-info.w)>0.24) continue;
			if (info.x<0.0 && distance(other.yz,info.yz)>0.075) continue;
			vec4 tap = imageLoad(reflection,q);
			if ((tap.a>0.0)!=(center.a>0.0)) continue;
			float w = (x*y==0 ? 2.0 : 1.0)*mix(0.32,1.0,smoothstep(0.12,0.65,info.w));
			sum += tap*w;
			total += w;
			low = min(low,tap.rgb);
			high = max(high,tap.rgb);
		}
	}
	vec4 result = sum / total;
	if (previous.w > 0.5 && center.a == 0.0) {
		vec2 uv = (vec2(source)+0.5)/vec2(size);
		vec2 motion = texelFetch(velocity,source,0).xy;
		vec2 old = vec2(cell) - motion*vec2(size)*0.5;
		vec3 point = world_position(uv,texelFetch(scene_depth,source,0).r);
		float expected = distance(point,previous.xyz);
		vec3 history = vec3(0);
		float confidence = 0.0;
		if (all(lessThan(abs(old-vec2(cell)),vec2(48)))) {
			for (int i=0;i<4;i++) {
				ivec2 q = ivec2(floor(old))+ivec2(i&1,i>>1);
				if (any(lessThan(q,ivec2(0))) || any(greaterThan(q,limit))) continue;
				vec4 prev = imageLoad(old_surface,q);
				if (abs(prev.x-expected)>0.018*expected || distance(prev.yz,info.yz)>0.012 ||
					abs(prev.w-info.w)>0.15) continue;
				vec4 sample_color = imageLoad(old_color,q);
				if (sample_color.a>0.0) continue;
				vec2 b = 1.0-abs(vec2(q)-old);
				history += sample_color.rgb*b.x*b.y;
				confidence += b.x*b.y;
			}
		}
		if (confidence>0.1) {
			vec3 bounded = clamp(history/confidence,low,high);
			float change = length(bounded-result.rgb)/(0.008+length(result.rgb));
			result.rgb = mix(result.rgb,bounded,0.78*confidence*(1.0-smoothstep(0.2,0.85,change)));
		}
	}
	imageStore(filtered,cell,result);
}

// Cosine-weighted hemisphere, measured against both TLAS, including off-screen casters.
// Reuse the half-resolution scratch image after GI and before wet reflections.
void gather_ao(ivec2 cell, ivec2 pixel, ivec2 size, vec3 point) {
	float dist = distance(point,camera_wetness.xyz);
	vec3 n = surface_normal(point,pixel,size);
	if (dist>36.0 || dot(n,n)<0.5) return;
	vec3 t = normalize(cross(abs(n.y)<0.95 ? vec3(0,1,0) : vec3(1,0,0),n));
	vec3 b = cross(n,t);
	vec3 origin = point+n*clamp(dist*0.001,0.006,0.032);
	float rotation = 6.2831853*fract(52.982*fract(dot(vec2(cell),vec2(0.06711056,0.00583715))));
	int count = 4 << ao_quality;
	float cover = 0.0;
	const float radius = 1.45;
	for (int i=0; i<count; ++i) {
		float r2 = (float(i)+0.5)/float(count);
		float a = rotation+float(i)*2.39996323;
		vec3 ray = sqrt(1.0-r2)*n+sqrt(r2)*(cos(a)*t+sin(a)*b);
		float hit = occluder_distance(origin,ray,radius,false);
		cover += 1.0-smoothstep(0.025,radius,hit);
	}
	// Octahedral normal encoding leaves two channels for obstruction and depth.
	vec2 oct = n.xy/(abs(n.x)+abs(n.y)+abs(n.z));
	if (n.z<0.0) oct = (1.0-abs(oct.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(oct,vec2(0)));
	imageStore(reflection,cell,vec4(cover/float(count),dist,oct));
}

void apply_ao(ivec2 pixel, ivec2 size, vec3 point) {
	float dist = distance(point,camera_wetness.xyz);
	if (dist>=36.0) return;
	vec3 n = surface_normal(point,pixel,size);
	vec2 at = (vec2(pixel)-1.0)*0.5;
	float sum = 0.0, weights = 0.0;
	// Joint bilateral reconstruction rejects samples across silhouettes.
	for (int y=-1; y<=2; ++y) {
		for (int x=-1; x<=2; ++x) {
			ivec2 q = ivec2(floor(at))+ivec2(x,y);
			if (any(lessThan(q,ivec2(0))) || any(greaterThanEqual(q,imageSize(reflection)))) continue;
			vec4 tap = imageLoad(reflection,q);
			if (tap.y<=0.0) continue;
			vec3 m = vec3(tap.zw,1.0-abs(tap.z)-abs(tap.w));
			m.xy -= sign(m.xy)*max(-m.z,0.0);
			float dz = (tap.y-dist)/max(0.045,dist*0.022);
			vec2 delta = vec2(q)-at;
			float w = exp2(-0.65*dot(delta,delta)-dz*dz)*smoothstep(0.62,0.97,dot(n,normalize(m)));
			sum += tap.x*w;
			weights += w;
		}
	}
	float cover = sum/max(weights,0.001);
	if (cover<=0.0) return;
	// Scene color already contains direct light. Bound attenuation on lit surfaces.
	float direct = max(dot(n,sunlight.xyz),0.0)*sunlight.w;
	float strength = mix(0.84,0.61,smoothstep(0.0,1.3,direct));
	float loss = min(0.67,cover*strength)*(1.0-smoothstep(24.0,36.0,dist));
	vec4 base = imageLoad(scene_color,pixel);
	imageStore(scene_color,pixel,vec4(base.rgb*(1.0-loss),base.a));
}

float finish_word(int offset) {
	return materials[int(hit_header.y)+(offset>>2)][offset&3];
}

vec3 finish_normal(int base, int indices, int corner) {
	int vertex = indices<0 ? corner : floatBitsToInt(finish_word(indices+corner));
	int k = base+3*vertex;
	return vec3(finish_word(k),finish_word(k+1),finish_word(k+2));
}

// Receiver bits 8/16 are separate from visibility, shadow and diffuse masks.
// Transparent vehicle windows can be closer than the opaque depth buffer.
bool gloss_receiver(ivec2 cell, vec3 ray, float depth) {
	float range = 12.0+7.0*rt_quality.z;
	float end = min(depth+0.025,range);
	if (end<=0.12) return false;
	vec3 camera = camera_wetness.xyz;
	rayQueryEXT q;
	rayQueryInitializeEXT(q,actors,gl_RayFlagsOpaqueEXT,8,camera,0.12,ray,end);
	while(rayQueryProceedEXT(q)) {}
	bool car = rayQueryGetIntersectionTypeEXT(q,true)==gl_RayQueryCommittedIntersectionTriangleEXT;
	if (!car) {
		if (depth>=range) return false;
		rayQueryInitializeEXT(q,district,gl_RayFlagsOpaqueEXT,24,camera,max(0.01,depth-0.025),ray,end);
		while(rayQueryProceedEXT(q)) {}
		if (rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionTriangleEXT) return false;
	}
	int id = rayQueryGetIntersectionInstanceCustomIndexEXT(q,true);
	vec2 meta = materials[int(hit_header.x)+id].xy;
	int prim = rayQueryGetIntersectionPrimitiveIndexEXT(q,true);
	vec3 local_n;
	float rough = meta.y;
	if (car) {
		int k = int(meta.x);
		int end_range = k+int(meta.y);
		int corner = 3*prim;
		while (k<end_range && materials[k].y<=float(corner)) k+=2;
		if (k>=end_range || float(corner)<materials[k].x) return false;
		corner -= int(materials[k].x);
		rough = materials[k].z;
		int indices = int(materials[k].w), base = int(materials[k+1].x);
		vec2 b = rayQueryGetIntersectionBarycentricsEXT(q,true);
		local_n = finish_normal(base,indices,corner)*(1.0-b.x-b.y)
			+finish_normal(base,indices,corner+1)*b.x+finish_normal(base,indices,corner+2)*b.y;
	} else {
		local_n = materials[int(meta.x)+prim].xyz;
	}
	vec3 n = transpose(mat3(rayQueryGetIntersectionWorldToObjectEXT(q,true)))*local_n;
	if(dot(n,n)<1e-12) return false;
	n = normalize(n);
	n = faceforward(n,ray,n);
	float d = rayQueryGetIntersectionTEXT(q,true);
	vec3 hit = camera+ray*d;
	vec3 dir = reflect(ray,n);
	float fresnel = pow(1.0-clamp(-dot(ray,n),0.0,1.0),5.0);
	float f0 = car ? (rough<0.1 ? 0.105 : (rough<0.2 ? 0.085 : 0.32)) : (rough>0.4 ? 0.28 : 0.115);
	float weight = mix(f0,0.64,fresnel)*(1.0-smoothstep(range*0.65,range,d));
	rough = max(0.04,rough-0.045*camera_wetness.w);
	weight *= 1.0-smoothstep(0.12,0.62,rough);
	if (weight<0.005) return false;
	float travel;
	bool moving;
	vec3 light = trace_surface(hit+n*0.012,dir,false,travel,moving);
	// Preserve the existing environment probe on misses and near the trace limit.
	weight *= 1.0-smoothstep(23.0,55.0,travel);
	vec2 oct = n.xy/(abs(n.x)+abs(n.y)+abs(n.z));
	if (n.z<0.0) oct = (1.0-abs(oct.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(oct,vec2(0)));
	imageStore(surface,cell,vec4(-d,oct,rough));
	imageStore(reflection,cell,vec4(min(light,vec3(3.0))*weight,weight));
	return true;
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(scene_color);
	ivec2 ray_size = imageSize(reflection);
	// All lanes, including the partial group at the viewport edge, must
	// reach the barrier before any per-pixel early return.
	if (composite == 4) {
		ivec2 corner = ivec2(gl_WorkGroupID.xy)*4 - 3;
		for (int k=int(gl_LocalInvocationIndex); k<100; k+=64) {
			ivec2 q = corner + ivec2(k%10,k/10);
			gi_tile[k] = imageLoad(filtered,clamp(q,ivec2(0),ray_size-1));
		}
		barrier();
	}
	bool half_pass = composite == 0 || composite == 3 || composite == 5 || composite == 6 || composite == 7 || composite == 9;
	if (any(greaterThanEqual(pixel, half_pass ? ray_size : size))) return;
	ivec2 source = half_pass ? min(pixel * 2 + 1, size - 1) : pixel;
	if (composite == 6) {
		resolve_gi(pixel,source,size);
		return;
	}
	if (composite == 5) {
		resolve_road(pixel,source,size);
		return;
	}
	if (composite == 0 || composite == 3) imageStore(surface,pixel,vec4(0));
	float depth = texelFetch(scene_depth, source, 0).r;
	if (half_pass) imageStore(reflection, pixel, vec4(0.0));
	if (depth <= 0.0 && composite!=0 && composite!=1) return;
	vec3 point = world_position((vec2(source) + 0.5) / vec2(size), depth);
	if (composite == 7) {
		gather_ao(pixel,source,size,point);
		return;
	}
	if (composite == 8) {
		apply_ao(pixel,size,point);
		return;
	}
	if (composite == 3) {
		gather_gi(pixel, source, size, point);
		return;
	}
	if (composite == 4) {
		apply_gi(pixel, size, point);
		return;
	}
	if (composite == 9) {
		imageStore(reflection,pixel,vec4(shadow_visibility(source,size,point),distance(point,camera_wetness.xyz)));
		return;
	}
	if (composite == 2 || composite == 10) {
		shade_shadows(pixel, size, point);
		return;
	}
	vec3 delta = point-camera_wetness.xyz;
	float dist = length(delta);
	if (composite==0 && gloss_receiver(pixel,delta/max(dist,0.001),dist)) return;
	float coverage = camera_wetness.w>0.0 && depth>0.0 ? road_coverage(point) : 0.0;
	if (composite != 0) {
		float receiver = imageLoad(surface,pixel/2).x;
		if (receiver<0.0) {
			if (-receiver>dist+0.035) return;
			coverage = 1.0;
		} else if (coverage<=0.0) return;
		// Blend the half-resolution pass without pulling light onto adjacent
		// sidewalks, the car, or other geometry above the road.
		// Half-resolution samples originate at 2 * cell + 1.
		vec2 cell = (vec2(pixel) - 1.0) * 0.5;
		ivec2 lo = ivec2(floor(cell));
		vec2 f = fract(cell);
		ivec2 hi = clamp(lo + 1, ivec2(0), ray_size - 1);
		lo = clamp(lo, ivec2(0), ray_size - 1);
		ivec2 ab = ivec2(hi.x,lo.y), ba = ivec2(lo.x,hi.y);
		vec4 a = mix(imageLoad(filtered, lo), imageLoad(filtered, ab), f.x);
		vec4 b = mix(imageLoad(filtered, ba), imageLoad(filtered, hi), f.x);
		vec4 reflected = mix(a, b, f.y) * coverage;
		if ((imageLoad(surface,lo).x<0.0)!=(receiver<0.0) || (imageLoad(surface,ab).x<0.0)!=(receiver<0.0)
			|| (imageLoad(surface,ba).x<0.0)!=(receiver<0.0) || (imageLoad(surface,hi).x<0.0)!=(receiver<0.0))
			reflected = imageLoad(filtered,pixel/2)*coverage;
		vec4 base = imageLoad(scene_color, pixel);
		imageStore(scene_color, pixel, vec4(base.rgb * (1.0 - reflected.a) + reflected.rgb, base.a));
		return;
	}
	if (coverage<=0.0) return;
	vec3 view = camera_wetness.xyz - point;
	float distance_to_camera = length(view);
	float reflection_range = mix(32.0, 45.0, clamp(rt_quality.z / 2.0, 0.0, 1.0));
	if (distance_to_camera >= reflection_range) return;
	view /= max(distance_to_camera, 0.001);
	// Match the raster road's roughness and basin masks. Smooth standing water
	// keeps a tight reflection lobe, while exposed aggregate spreads and dims it.
	vec2 p = point.xz;
	float pool = road_film(p);
	float scan_roughness = textureLod(road_roughness, fract(p * 0.29), 1.0).r;
	float roughness = clamp(mix(scan_roughness, 0.055, pool) + 0.06, 0.055, 0.96);
	float gloss = 1.0 - roughness;
	vec2 slope = sin(p * vec2(15.7, 19.1) + sin(p.yx * 9.2)) * mix(0.011, 0.003, gloss);
	vec3 normal = normalize(vec3(slope.x, 1.0, slope.y));
	vec3 direction = reflect(-view, normal);
	// Rough surfaces have a wider lobe. Keep the perturbation deterministic so
	// neighbouring pixels do not shimmer when the camera is stationary.
	vec2 lobe = sin(p * vec2(4.7, 6.1) + vec2(1.7, 3.2)) * roughness * 0.018;
	direction = normalize(direction + vec3(lobe.x, 0.0, lobe.y));
	if (direction.y <= 0.0) return;
	imageStore(surface,pixel,vec4(distance_to_camera,normal.xz,roughness));
	float distance_to_hit;
	bool moving;
	vec3 radiance = trace_surface(point + vec3(0,0.025,0), direction, false, distance_to_hit, moving);
	// Blend distant hits into a restrained sky approximation. The base
	// material already includes the probe, so only add a residual sky lobe.
	float sky = smoothstep(0.0,0.65,direction.y);
	vec3 environment = mix(mix(vec3(0.11,0.14,0.18),vec3(0.075,0.13,0.21),sky),
		mix(vec3(0.014,0.018,0.028),vec3(0.005,0.009,0.019),sky),lighting.x);
	float horizon = smoothstep(34.0,55.0,distance_to_hit);
	radiance = mix(radiance,environment,horizon);
	float fresnel = 0.035 + 0.66 * pow(1.0 - clamp(view.y, 0.0, 1.0), 5.0);
	float fade = 1.0 - smoothstep(reflection_range * 0.51, reflection_range, distance_to_camera);
	// A nearby actor also occludes the ambient reflection already in the road.
	float lobe_energy = mix(0.48, 1.0, gloss) * mix(0.72, 1.0, pool);
	float weight = coverage * camera_wetness.w * fresnel * fade * lobe_energy;
	// At short range the car or shoe masks the environment already reflected
	// by the road. Fade by hit distance, retaining more gloss in deep puddles.
	float contact = moving ? (1.0-smoothstep(0.12,1.35,distance_to_hit)) * mix(1.0,0.42,pool) : 0.0;
	float mask = moving ? weight*(1.0-horizon) : 0.0;
	mask += (1.0-mask)*0.46*contact*camera_wetness.w*fade;
	vec3 reflected_light = min(radiance,vec3(5.0))*weight*(1.0-0.38*contact);
	imageStore(reflection,pixel,vec4(reflected_light,mask));
}
"""
