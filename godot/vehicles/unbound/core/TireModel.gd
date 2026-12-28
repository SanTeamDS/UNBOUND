extends RefCounted

## Small, deterministic tire model shared by gameplay and telemetry.
## Inputs are SI units. Outputs are normalized factors in [0, 1].
const WATER_DENSITY := 1000.0
const TIRE_WIDTH_M := 0.245

static func combined_slip(longitudinal: float, lateral: float, speed_mps: float) -> float:
	var reference := maxf(absf(speed_mps), 2.5)
	return Vector2(longitudinal / reference, lateral / reference).length()

static func friction_scale(slip: float, peak: float = 0.16, slide: float = 0.78) -> float:
	var x := maxf(slip, 0.0)
	if x <= peak:
		return clampf(x / maxf(peak, 0.001), 0.0, 1.0)
	var excess := x - peak
	return clampf(slide + (1.0 - slide) / (1.0 + 18.0 * excess * excess), slide, 1.0)

## Returns the fraction of tire load lost to water. A worn tire reaches the
## transition sooner because its effective tread depth is smaller.
static func aquaplaning_fraction(speed_mps: float, depth_mm: float, pressure_kpa: float,
		load_n: float, tread_mm: float = 8.0) -> float:
	if speed_mps <= 1.0 or depth_mm <= 0.5 or load_n <= 0.0:
		return 0.0
	var tread := clampf(tread_mm, 1.0, 12.0)
	var pressure := clampf(pressure_kpa, 120.0, 360.0)
	var load := clampf(load_n / 3500.0, 0.4, 1.8)
	# Gameplay calibration based on the wheel load, pressure and available tread.
	var critical := 23.0 * sqrt(pressure / 230.0) * pow(load, 0.12) * sqrt(tread / 8.0)
	var depth_factor := smoothstep(0.5, 6.0 + tread, depth_mm)
	return clampf(depth_factor * smoothstep(0.58, 1.32, speed_mps / critical), 0.0, 1.0)

static func water_drag(speed_mps: float, depth_mm: float, area_m2: float = 0.245) -> float:
	if speed_mps <= 0.0 or depth_mm <= 0.0:
		return 0.0
	return 0.5 * WATER_DENSITY * area_m2 * (depth_mm * 0.001) * 0.43 * speed_mps * speed_mps
