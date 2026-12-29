extends Resource

@export_range(0,1) var front_drive := 0.0
@export var hatch := false
@export var offroad := false

# Source-space positions share this conversion across the shell, lamps,
# collision shapes and axles. Rolling parts stay circular.
var model_scale: Vector3:
	get:
		return Vector3(0.81, 0.81, 0.91) if offroad else Vector3.ONE

@export var mass_kg := 1450.0
@export var front_share := 0.51
@export var com_height := 0.50
@export var wheelbase := 2.7
@export var front_track := 1.65
@export var rear_track := 1.65
@export var front_radius := 0.34
@export var rear_radius := 0.34
@export var frequency := Vector2(1.8, 1.9)
@export var damping := 0.7
@export var travel := 0.09 # Each direction from static height
@export var anti_roll := 13000.0
@export_range(0.0, 1.0) var front_roll_share := 0.54
@export var grip := 1.16
@export_range(0.0, 0.25) var load_sensitivity := 0.11
@export var relaxation_length := 0.55 # m
@export var wheel_inertia := 1.55
# Effective crank and flywheel inertia in kg m^2. Zero selects free hubs.
@export_range(0.0, 0.5) var crank_inertia := 0.105
@export var coast_torque := 42.0 # Nm at redline, before gearing
@export_range(0.0, 1.0) var coast_grip_share := 0.55
@export_range(0.04, 0.4) var shift_duration := 0.18 # seconds, including clutch ramps
@export_range(0.01, 0.1) var shift_ramp := 0.085
@export_range(0.01, 0.2) var coast_engagement := 0.10 # seconds to engage on lift
@export var diff_preload := 50.0 # Nm
@export_range(0.0, 0.45) var diff_power_lock := 0.26 # fraction of axle torque
@export_range(0.0, 0.45) var diff_coast_lock := 0.08
@export_enum("Open", "Clutch LSD", "Locked") var differential_type := 1
@export_range(0.0, 1.0) var diff_preload_response := 1.0
@export_range(0.5, 2.0) var bump_damping_scale := 1.0
@export_range(0.5, 2.0) var rebound_damping_scale := 1.0
@export_range(0.0, 2.0) var bump_stop_scale := 1.0
@export var steering_deg := 32.0
@export var reverse_kmh := 42.0
@export var handbrake_torque := 3600.0
@export var ratios := PackedFloat32Array([3.35, 3.8, 2.44, 1.74, 1.32, 1.04, 0.84])
@export var final_drive := 3.65
@export var efficiency := 0.90
@export var redline := 6800.0
@export var brake_torque := 4400.0 # Per side
@export var front_bias := 0.64
@export var drag := 0.52
# Sport active aero. Combined front/rear load in N per (m/s)^2 and
# centre of pressure behind the mass centre in metres.
@export var downforce := 1.65
@export var aero_offset := 0.06
@export_range(0.0, 10.0) var tread_mm := 6.5
@export_range(120, 350) var pressure_kpa := 230.0

# Reference load is one quarter of curb weight. A loaded tire still gains
# force, but two equally loaded tires have more grip than an uneven pair.
func tire_limit(load_n: float, surface_grip: float) -> float:
	var reference := mass_kg * 9.81 * 0.25
	var imbalance := (load_n - reference) / (load_n + reference)
	return grip * surface_grip * load_n * (1.0 - 2.0 * load_sensitivity * imbalance)

# Full-load curve. The controller limits torque using actual shaft speed.
func torque(rpm: float) -> float:
	if offroad:
		return minf(lerpf(285,435,smoothstep(800,2150,rpm)),185000.0*60.0/(TAU*maxf(900,rpm)))
	if hatch:
		return minf(lerpf(125,215,smoothstep(900,3100,rpm)),110000.0*60.0/(TAU*maxf(900,rpm)))
	if rpm < 3800.0:
		return lerpf(330.0, 560.0, clampf((rpm - 900.0) / 2900.0, 0, 1))
	return minf(560.0, 330000.0 * 60.0 / (TAU * rpm))

func read_geometry() -> void:
	if offroad:
		# Measured in the assembled cabin-v02 source, including its wheel transforms.
		wheelbase = 3.0 * model_scale.z
		front_track = 2.02 * model_scale.x
		rear_track = 2.02 * model_scale.x
		front_radius = 0.56 * model_scale.y
		rear_radius = 0.56 * model_scale.y
		return
	if hatch:
		wheelbase = 2.505
		front_track = 1.692
		rear_track = 1.692
		front_radius = 0.365
		rear_radius = 0.365
		return
	const PATH := "res://vehicles/unbound/view/geometry.json"
	var data: Variant
	if ResourceLoader.exists(PATH, "JSON"):
		var geometry := ResourceLoader.load(PATH, "JSON") as JSON
		if geometry != null:
			data = geometry.data
	if data == null and FileAccess.file_exists(PATH):
		data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	elif data == null:
		return
	if not data is Dictionary:
		push_warning("Invalid wheel geometry, using defaults")
		return
	for key in ["wheelbase", "front_track", "rear_track", "front_radius", "rear_radius"]:
		var value: Variant = data.get(key)
		var limits := Vector2(0.2, 0.55) if key.ends_with("radius") else Vector2(1, 4)
		if (value is float or value is int) and value >= limits.x and value <= limits.y:
			set(key, value)
		else:
			push_warning("Using default " + key)
