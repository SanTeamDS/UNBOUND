extends RefCounted

# Per tire. Effective heat capacity includes heat lost to the road.
const AMBIENT_C := 20.0
const COLD_BAR := 2.2
const HEAT_CAPACITY_J_K := 20000.0
const WEAR_ENERGY_J := 24000000.0

var cold_bar := COLD_BAR
var temperature_c := AMBIENT_C
var pressure_bar := COLD_BAR
var wear := 0.0
# Preserve the initial thermal slope, soften the loss at extreme temperatures.
# This is a street handling calibration, not measured tire data.
const STREET_THERMAL_LIMIT := 0.04
var street_compound := false
var _thermal_loss := 0.0
var _tread_loss := 0.0
var grip_factor: float:
	get:
		var penalty := _thermal_loss
		if street_compound:
			penalty /= 1.0 + penalty / STREET_THERMAL_LIMIT
		return maxf(0.77, 1.0 - penalty - _tread_loss)


func reset() -> void:
	temperature_c = AMBIENT_C
	pressure_bar = cold_bar
	wear = 0.0
	_thermal_loss = 0.0
	_tread_loss = 0.0


func set_cold_pressure(bar: float) -> void:
	cold_bar = bar
	_refresh_grip()

func update(dt: float, slip_power_w: float, speed_mps: float, wetness: float) -> void:
	if dt <= 0.0:
		return
	var power := maxf(slip_power_w, 0.0)
	var cooling_w_k := 60.0 + 5.0 * absf(speed_mps) + 200.0 * clampf(wetness, 0.0, 1.0)
	# Exact solution for constant power and cooling during this step.
	var equilibrium_c := AMBIENT_C + power / cooling_w_k
	var decay := exp(-cooling_w_k * dt / HEAT_CAPACITY_J_K)
	temperature_c = minf(200.0, lerpf(equilibrium_c, temperature_c, decay))
	wear = minf(1.0, wear + power * dt / WEAR_ENERGY_J)
	_refresh_grip()

func _refresh_grip() -> void:
	# Convert gauge to absolute pressure before applying the Kelvin ratio.
	pressure_bar = (cold_bar + 1.0) * (temperature_c + 273.15) / (AMBIENT_C + 273.15) - 1.0
	# Keep the original handling through warm-up and initial tread wear.
	var heat_loss := 0.12 * smoothstep(75.0, 145.0, temperature_c)
	_tread_loss = 0.10 * smoothstep(0.05, 1.0, wear)
	var pressure_loss := 0.035 * smoothstep(0.55, 1.4, absf(pressure_bar - cold_bar))
	_thermal_loss = heat_loss + pressure_loss
