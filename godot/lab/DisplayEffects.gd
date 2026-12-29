extends RefCounted

var exposure := CameraAttributesPractical.new()
var compositor: Compositor
var grade: GradientTexture1D

static func grade_curve() -> GradientTexture1D:
	var lut := GradientTexture1D.new()
	lut.width = 256
	lut.use_hdr = true
	var curve := Gradient.new()
	curve.offsets = PackedFloat32Array([0.0,0.12,0.45,0.78,1.0])
	curve.colors = PackedColorArray([
		Color(0.0,0.002,0.005),Color(0.108,0.116,0.125),Color(0.46,0.455,0.448),
		Color(0.802,0.79,0.776),Color.WHITE])
	lut.gradient = curve
	return lut

static func configure_meter(meter: CameraAttributesPractical) -> void:
	# Leave headroom for sunlit paint and markings while adapting to shade.
	meter.auto_exposure_min_sensitivity = 60.0
	meter.auto_exposure_max_sensitivity = 260.0
	meter.auto_exposure_speed = 1.4
	meter.auto_exposure_scale = 0.245
	meter.auto_exposure_enabled = true

func apply(lab: Node, state: Dictionary) -> void:
	var cameras: Array[Camera3D] = _effect_cameras(lab)
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	lab.get_viewport().anisotropic_filtering_level = clampi(state.get("af",2),0,4)
	var env: Environment = lab.get_node("World").environment
	var grading := forward and bool(state.get("color_grade",0))
	if grading and not grade: grade = grade_curve()
	env.adjustment_enabled = grading
	env.adjustment_color_correction = grade if grading else null
	var adapt := forward and bool(state.get("auto_exposure",0))
	var blur := forward and bool(state.get("motion_blur",0))
	if blur and not compositor:
		compositor = Compositor.new()
		compositor.compositor_effects = [preload("res://lab/VelocityBlur.gd").new()]
	for camera in cameras:
		if adapt:
			configure_meter(exposure)
			camera.attributes = exposure
		elif camera.attributes == exposure:
			camera.attributes = null
		if blur: camera.compositor = compositor
		elif camera.compositor == compositor: camera.compositor = null
	var grid: ShaderMaterial = lab.get_node("Floor/Grid").mesh.material
	grid.set_shader_parameter("surface_detail",state.get("surface_detail",1))
	lab.view.apply_finish(state.get("finish",1),state.get("dirt",0)/3.0)

static func _effect_cameras(lab: Node) -> Array[Camera3D]:
	var result: Array[Camera3D] = []
	var active := lab.get_viewport().get_camera_3d()
	if is_instance_valid(active): result.append(active)
	var car_camera := lab.get("camera") as Camera3D
	if is_instance_valid(car_camera) and not result.has(car_camera): result.append(car_camera)
	var player := lab.get("player") as Node
	if is_instance_valid(player):
		var foot_camera := player.get_node_or_null("ThirdPersonCamera") as Camera3D
		if is_instance_valid(foot_camera) and not result.has(foot_camera): result.append(foot_camera)
	return result

