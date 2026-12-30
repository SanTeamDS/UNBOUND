extends Node3D

signal indicators_changed(mode: int, lit: bool)

const HAZARD := 2
const HALF_PERIOD := 1.0 / 3.0
# Lens contours in VisualBody space, mirrored for the driver's left.
const FRONT := [
	Vector3(0.52, 0.620, -2.120), Vector3(0.59, 0.626, -2.095),
	Vector3(0.67, 0.641, -2.050), Vector3(0.75, 0.662, -1.989),
	Vector3(0.805, 0.682, -1.936), Vector3(0.828, 0.701, -1.909),
]
const REAR := [
	Vector3(0.545, 0.865, 1.974), Vector3(0.59, 0.868, 1.960),
	Vector3(0.63, 0.870, 1.940), Vector3(0.69, 0.872, 1.910),
	Vector3(0.74, 0.870, 1.881), Vector3(0.77, 0.862, 1.865),
]

var high: bool:
	get:
		# DrivingLab reads the dashboard before updating low-beam visibility.
		return _lab != null and _lab.headlights and _high_beams.visible
var signal_mode := 0
var blink := false

var _lab: Node
var _car: RigidBody3D
var _high_beams: Node3D
var _left: Node3D
var _right: Node3D
var _phase := 0.0
var _turned := false
var _has_steering := false

func bind(lab: Node) -> void:
	_lab = lab
	_car = lab.car
	_has_steering = "steering" in _car and "steer" in _car
	var body := _car.get_node("VisualBody")
	_high_beams = Node3D.new()
	_left = Node3D.new()
	_right = Node3D.new()
	_high_beams.name = "HighBeams"
	_left.name = "SignalLeft"
	_right.name = "SignalRight"
	for group in [_high_beams, _left, _right]:
		group.hide()
		body.add_child(group)
	var amber := ShaderMaterial.new()
	amber.shader = preload("res://lab/lights/Indicator.gdshader")
	var front := _strip(FRONT, amber)
	var rear := _strip(REAR, amber)
	var tall: bool = "offroad" in lab and lab.offroad
	if tall:
		front = _strip([Vector3(0.955,1.38,-2.284),Vector3(1.04,1.38,-2.27)],amber)
		rear = _strip([Vector3(0.78,1.635,2.153),Vector3(0.99,1.635,2.153)],amber)
	if "hatch" in lab and lab.hatch:
		front = _strip([Vector3(0.83,0.83,-1.884),Vector3(0.94,0.83,-1.827)],amber)
		rear = _strip([Vector3(0.70,1.015,1.852),Vector3(0.873,1.015,1.824)],amber)
	for side in [-1, 1]:
		var beam := SpotLight3D.new()
		beam.position = Vector3(side * 0.62, 0.67, -2.14)
		if tall: beam.position = Vector3(side*0.76,1.39,-2.36)
		beam.rotation_degrees = Vector3(-1.3, -side * 0.75, 0)
		beam.light_color = Color("f5f8ff")
		# This is the additional long throw over the always active low pair.
		# Ramp its contribution up with distance, then let spot_range cut it off.
		beam.light_energy = 0.18
		beam.spot_angle = 10.0
		beam.spot_angle_attenuation = 1.6
		beam.spot_range = 86.0
		beam.shadow_enabled = true
		beam.shadow_blur = 1.05
		beam.light_specular = 0.24
		beam.spot_attenuation = -0.65
		_high_beams.add_child(beam)
		var group := _left if side < 0 else _right
		group.scale.x = side
		for mesh in [front, rear]:
			var lamp := MeshInstance3D.new()
			lamp.mesh = mesh
			lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			group.add_child(lamp)
	# Manual and weather changes can also happen while the game is paused.
	lab.view.beams[0].visibility_changed.connect(_sync_high)
	# Night owns the ambient fill. Reuse its depth-tested lens glow for
	# braking even in daylight, without changing its shared shader material.
	var fill := body.get_node_or_null("Shell/NightFill")
	if fill:
		var stop_glow := Node3D.new()
		stop_glow.name = "StopGlow"
		stop_glow.hide()
		body.add_child(stop_glow)
		lab.view.rear_lamps_changed.connect(func(_lit: bool, braking: bool): stop_glow.visible = braking)
		for halo in fill.get_children():
			if halo is MeshInstance3D:
				halo.visible = lab.view.rear.emission_energy_multiplier > 0.0
				lab.view.rear_lamps_changed.connect(halo.set_visible.unbind(1))
				var glow := MeshInstance3D.new()
				glow.mesh = halo.mesh
				glow.transform = fill.transform * halo.transform
				glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var mat := halo.mesh.material.duplicate() as ShaderMaterial
				mat.set_shader_parameter("strength", 2.1)
				glow.material_override = mat
				stop_glow.add_child(glow)

func _strip(path: Array, material: ShaderMaterial) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	for i in range(path.size() - 1):
		for corner in [0, 1, 2, 2, 1, 3]:
			var j: int = i + (corner >> 1)
			var y: float = (corner & 1) * 2 - 1
			surface.set_uv(Vector2(float(j) / (path.size() - 1), y))
			surface.add_vertex(path[j] + Vector3.UP * y * 0.07)
	return surface.commit()

func toggle_high() -> void:
	if not _lab.headlights:
		_lab.lights()
	_high_beams.visible = _lab.headlights and not high

func _sync_high() -> void:
	if not _lab.headlights:
		_high_beams.hide()

func toggle_signal(value: int) -> void:
	if value not in [-1, 0, 1, HAZARD]:
		return
	signal_mode = 0 if signal_mode == value else value
	_turned = false
	_phase = 0.0
	_show_signals(signal_mode != 0)

func _show_signals(on: bool) -> void:
	blink = on
	_left.visible = on and (signal_mode == -1 or signal_mode == HAZARD)
	_right.visible = on and (signal_mode == 1 or signal_mode == HAZARD)
	indicators_changed.emit(signal_mode, blink)

func _process(dt: float) -> void:
	if signal_mode == 0:
		return
	_phase = fmod(_phase + dt, 2.0 * HALF_PERIOD)
	if blink != (_phase < HALF_PERIOD):
		_show_signals(not blink)

func _physics_process(_dt: float) -> void:
	if signal_mode == 0 or signal_mode == HAZARD or not _has_steering:
		return
	# At speed the steering rack has much less travel for the same input.
	var input: float = _car.steer * signal_mode
	var angle: float = _car.steering * signal_mode
	if not _turned:
		var moving := absf(_car.linear_velocity.dot(_car.global_basis.z)) > 0.7
		_turned = moving and (angle > 0.10 or (angle > 0.0 and input > 0.35))
	elif input < 0.10 and angle < 0.025:
		toggle_signal(0)
