extends RefCounted

const Profiles = preload("LampProfiles.gd")
const SIZE := Vector2i(320, 224)
const BOUNDS := Rect2i(Vector2i.ZERO, SIZE)
const SCALE := 3.0
var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var main_lamps: Array[bool] = []
var disabled: Dictionary = {}
var windows: Image
var emitters: Array[Vector3] = []
var halos := MultiMeshInstance3D.new()
var pavement := ShaderMaterial.new()
var texture: ImageTexture
var lit_windows := 0
var shop_lights: Array[OmniLight3D] = []
var _flush_pending := false
var _dirty_region := Rect2i()

func _pixel(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z) * SCALE + Vector2(SIZE) * 0.5 - Vector2(0.5, 0.5)

func lamp(p: Vector3, main: bool) -> void:
	emitters.append(p)
	main_lamps.append(main)

func extinguish(index: int) -> void:
	if index < 0 or index >= emitters.size() or disabled.has(index):
		return
	disabled[index] = true
	var bounds := _lamp_bounds(_pixel(emitters[index]))
	if _flush_pending:
		_dirty_region = _dirty_region.merge(bounds)
		return
	_dirty_region = bounds
	_flush_pending = true
	_flush_extinguished.call_deferred()

func _flush_extinguished() -> void:
	if not _flush_pending:
		return
	_flush_pending = false
	var region := _dirty_region.intersection(BOUNDS)
	_dirty_region = Rect2i()
	var count := 0
	for i in emitters.size():
		if disabled.has(i): continue
		halos.multimesh.set_instance_transform(count, Transform3D(Basis.IDENTITY, emitters[i]))
		count += 1
	halos.multimesh.visible_instance_count = count
	if region.has_area():
		# Replay overlapping lamps in their original order, including RGBA8
		# rounding at each addition. Pixels outside the damaged area stay valid.
		image.blit_rect(windows, region, region.position)
		_bake_lamps(region)
		texture.update(image)

func _bake_lamps(region := BOUNDS) -> void:
	for i in emitters.size():
		if not disabled.has(i):
			_bake_lamp(emitters[i], main_lamps[i], region)

func _lamp_bounds(center: Vector2) -> Rect2i:
	return Rect2i(Vector2i(center.round()) - Vector2i(35, 35), Vector2i(71, 71))

func _bake_lamp(p: Vector3, main: bool, region: Rect2i) -> void:
	var center := _pixel(p)
	var area := _lamp_bounds(center).intersection(region)
	if not area.has_area():
		return
	var curve: Array = Profiles.QUAY if main else Profiles.CROSSING
	var hue := Color(1.0,0.64,0.32) if main else Color(1.0,0.81,0.58)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var r := center.distance_to(Vector2(x,y)) / SCALE
			if r >= 12.0:
				continue
			var index := int(r*10.0)
			var lux := lerpf(curve[index], curve[index+1], r*10.0-index)
			var weight := lux * 0.029 * (1.0-smoothstep(9.0,12.0,r))
			image.set_pixel(x,y,image.get_pixel(x,y) + hue * weight)

func window(pose: Transform3D, seed_value: float) -> void:
	# Same threshold, temperature and intensity as the occupied shop in G7.
	if seed_value < 0.12:
		return
	lit_windows += 1
	var center := _pixel(pose.origin)
	var width := pose.basis.x.length()
	var axis := Vector2(pose.basis.z.x,pose.basis.z.z)
	var origin := Vector2i((center + axis * 10.0).round())
	var hue := Color(1.0,0.57,0.26).lerp(Color(0.73,0.86,1.0), fposmod(seed_value*7.3,1.0))
	var power := 1.1 + fposmod(seed_value*13.7,1.0)
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		_shop_fill(pose, hue, power)
	hue *= power * 0.42
	for y in range(maxi(0,origin.y-11),mini(SIZE.y,origin.y+12)):
		for x in range(maxi(0,origin.x-11),mini(SIZE.x,origin.x+12)):
			var offset := (Vector2(x,y)-center)/SCALE
			var z := offset.dot(axis)
			if z < 0.0 or z > 7.0:
				continue
			var u := absf(offset.cross(axis))
			var spread := width * 0.5 + z * 0.28
			# Outside the full penumbra the additive contribution is exactly zero.
			if u >= spread + 0.34:
				continue
			var falloff := (1.0-smoothstep(0.0,7.0,z))/(1.0+0.12*z*z)
			var penumbra := 1.0-smoothstep(spread*0.52,spread+0.34,u)
			var mullion := lerpf(0.45,1.0,smoothstep(0.0,0.26+z*0.12,u))
			image.set_pixel(x,y,image.get_pixel(x,y) + hue * falloff * penumbra * mullion)

func _shop_fill(pose: Transform3D, hue: Color, power: float) -> void:
	# Share a diffuse source across adjacent panes. The pavement atlas retains
	# the individual mullion shadows. Keep the source outside the recess.
	var p := pose.origin + pose.basis.z * 0.72 + Vector3.UP * 0.24
	for light in shop_lights:
		if light.position.distance_squared_to(p) < 16.0:
			return
	var light := OmniLight3D.new()
	light.position = p
	light.light_color = hue.linear_to_srgb()
	light.light_energy = power * 1.35
	light.light_specular = 0.12
	light.light_volumetric_fog_energy = 0.2
	light.light_indirect_energy = 0.0
	light.omni_range = 4.6
	light.omni_attenuation = 1.35
	light.distance_fade_enabled = true
	light.distance_fade_begin = 13.0
	light.distance_fade_length = 8.0
	light.visible = false
	shop_lights.append(light)

func finish(parent: Node3D, road: ShaderMaterial, stone: StandardMaterial3D, paint: ShaderMaterial) -> void:
	for light in shop_lights:
		parent.add_child(light)
	windows = image.duplicate()
	_bake_lamps()
	texture = ImageTexture.create_from_image(image)
	pavement.shader = preload("pavement_light.gdshader")
	pavement.set_shader_parameter("tiles",stone.albedo_texture)
	for mat: ShaderMaterial in [road, pavement, paint]:
		if not mat:
			continue
		mat.set_shader_parameter("street_map",texture)
		mat.set_shader_parameter("street_scale", Vector2.ONE * SCALE / Vector2(SIZE))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.45
	var group := MultiMesh.new()
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.mesh = quad
	group.instance_count = emitters.size()
	for i in emitters.size():
		group.set_instance_transform(i,Transform3D(Basis.IDENTITY,emitters[i]))
	halos.multimesh = group
	halos.name = "LampHalos"
	halos.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halos.extra_cull_margin = 1.3
	var glow := ShaderMaterial.new()
	glow.shader = preload("lamp_halo.gdshader")
	halos.material_override = glow
	parent.add_child(halos)

func apply(road: ShaderMaterial, stone: StandardMaterial3D, enabled: bool, effects: bool, rain: float) -> void:
	for light in shop_lights:
		light.visible = enabled and effects
	road.set_shader_parameter("street_lit",enabled)
	stone.next_pass = pavement if enabled else null
	halos.visible = enabled and effects
	halos.material_override.set_shader_parameter("mist",rain)
