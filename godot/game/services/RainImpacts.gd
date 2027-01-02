extends MultiMeshInstance3D
## Short-lived crowns at actual surface hits. One draw call, no particle
## colliders. Cast only in front of the current camera, including on slopes.
const COUNT := 56
var _rng := RandomNumberGenerator.new()
var _ray := PhysicsRayQueryParameters3D.create(Vector3.UP,Vector3.ZERO,1)
var _clock := 0.0
var _budget := 0.0
var _rate := 0.0
var _cursor := 0

func _ready() -> void:
	_rng.seed = 28519
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = COUNT
	multimesh.visible_instance_count = 0
	var mat := ShaderMaterial.new()
	mat.shader = preload("rain_impacts.gdshader")
	material_override = mat

func configure(rain: float, detail: int, night: bool, roofs: Texture2D) -> void:
	var mobile := RenderingServer.get_current_rendering_method() == "mobile"
	_rate = rain * ([0,32,63] if mobile else [0,65,136])[detail]
	material_override.set_shader_parameter("strength",.31 if night else .62)
	material_override.set_shader_parameter("roofs",roofs)
	visible = _rate > 0.0
	set_physics_process(visible)
	if not visible:
		multimesh.visible_instance_count = 0
		_cursor = 0
		_budget = 0

func _physics_process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if not cam: return
	_clock += dt
	material_override.set_shader_parameter("clock",_clock)
	_budget += _rate*dt
	if _budget < 1.0: return
	var eye := cam.global_position
	if custom_aabb.size.x == 0.0 or custom_aabb.get_center().distance_squared_to(eye)>64:
		custom_aabb = AABB(eye-Vector3.ONE*24,Vector3.ONE*48)
	var ahead := -cam.global_basis.z.slide(Vector3.UP).normalized()
	var right := ahead.cross(Vector3.UP)
	var space := get_world_3d().direct_space_state
	var count := mini(3,int(_budget))
	_budget -= floorf(_budget)
	for i in count:
		var distance := _rng.randf_range(1.3,9.0)
		var point := eye + distance*(ahead+right*_rng.randf_range(-.96,.96))
		_ray.from = point + Vector3.UP*7
		_ray.to = point - Vector3.UP*10
		var hit := space.intersect_ray(_ray)
		if hit.is_empty() or hit.normal.y < .64 or hit.position.y > eye.y+.8: continue
		multimesh.set_instance_transform(_cursor,Transform3D(Basis.IDENTITY,hit.position))
		multimesh.set_instance_custom_data(_cursor,Color(_clock,_rng.randf(),_rng.randf(),1))
		multimesh.visible_instance_count = maxi(multimesh.visible_instance_count,_cursor+1)
		_cursor = (_cursor+1)%COUNT
