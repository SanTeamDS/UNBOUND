extends RefCounted
## Experimental force envelope, not the Chrono solver. Input = signed UNBOUND
## elastic demands (dimensionless); force = demand * limit_n * result.x.
## Each wheel already owns load/heat/water, camber, relaxation and low-speed adhesion.
## Angles below are radians, not degrees. Values are hypotheses, not rig data.

# Peak longitudinal slip ratio and effective lateral angle at nominal load.
const PEAKS := [Vector2(0.152, 0.195), Vector2(0.166, 0.209), Vector2(0.185, 0.230)]
# Slip at the onset of a fully developed slide.
const SLIDES := [Vector2(0.48, 0.54), Vector2(0.50, 0.57), Vector2(0.57, 0.64)]
# Friction plateau as a fraction of directional peak, x/y independently.
const PLATEAUS := [Vector2(0.82, 0.78), Vector2(0.85, 0.82), Vector2(0.86, 0.85)]
const LATERAL_PEAK := [0.98, 0.99, 0.97]

var peak: Vector2
var slide: Vector2
var plateau: Vector2
var lat_max: float

func configure(kind: int, load_n: float, reference_n: float, corner_stiffness: float) -> void:
	var idx := clampi(kind, 0, PEAKS.size()-1)
	var bias := (load_n-reference_n)/(load_n+reference_n) if reference_n > 0.0 and load_n >= 0.0 else 0.0
	# Shift landmark demands slightly under load; capacity remains owned by VehicleSpec.
	var multiplier := 1.0 + 0.10*bias
	var to_demand := Vector2(10.0, corner_stiffness)
	peak = PEAKS[idx] * to_demand * multiplier
	slide = SLIDES[idx] * to_demand * multiplier
	plateau = PLATEAUS[idx]
	lat_max = LATERAL_PEAK[idx]

func factors(demand: Vector2, mag: float) -> Vector2:
	if mag < 0.00000001:
		return Vector2.ONE
	var wx := clampf(demand.x*demand.x/(mag*mag), 0.0, 1.0)
	var cap := lerpf(lat_max, 1.0, wx)
	# C1 Hermite rising branch in our elastic-demand convention. Clamp the
	# landmark, not the force: slope stays in [0,1] up to the peak (cap peak
	# on Wheel.tire's low-speed stiffness remains valid).
	var at_peak := clampf(lerpf(peak.y, peak.x, wx), 1.5*cap, 2.8*cap)
	if mag <= at_peak:
		var t := mag/at_peak
		var scale := (1.0-t)*(1.0-t) + cap/at_peak*t*(3.0-2.0*t)
		return Vector2(scale, 1.0)
	var at_slide := maxf(at_peak+0.001, lerpf(slide.y, slide.x, wx))
	var residual := cap * lerpf(plateau.y, plateau.x, wx)
	var force_norm := lerpf(cap, residual, smoothstep(at_peak, at_slide, mag))
	return Vector2(force_norm/mag, force_norm)
