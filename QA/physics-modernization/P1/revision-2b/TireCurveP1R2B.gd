extends RefCounted
## Conservative combined-slip experiment. Keep the existing elastic/peak
## branch (including ABS equilibrium), demand direction and friction budget.
## R2B hypothesis: gradual mixed-slip postpeak shear retention, diminished in rain. No extra peak, yaw moment or driver aid. Parameters are not tire-rig data.
## Load sensitivity and wet grip capacity remain owned by VehicleSpec.

const MIXED_LOSS := [-0.012, -0.008, -0.006]
const MIXED_FALLOFF := [-0.12, -0.10, -0.08]
const WET_LOSS := [0.035, 0.025, 0.018]
const LOAD_LOSS := [0.012, 0.010, 0.008]
var bias: float
var wetness: float
var idx: int
var curve: Vector4

func configure(kind: int, load_n: float, reference_n: float, surface_name: String, grip_mu: float, stock_curve: Vector4) -> void:
	idx = clampi(kind, 0, MIXED_LOSS.size() - 1)
	bias = (load_n-reference_n)/(load_n+reference_n) if reference_n > 0.0 and load_n > 0.0 else 0.0
	# Dedicated wet pads use 0.72 even with no rain. Do not treat loose/ice
	# surfaces as rain or duplicate hydroplaning losses already in limit_n.
	wetness = clampf((1.0-grip_mu)/0.28, 0.0, 1.0) if surface_name == "wet" else 0.0
	curve = stock_curve

func sliding_fraction(demand: Vector2, mag: float) -> float:
	# Called only beyond the original peak. First derivative is zero here
	# on both branches. All force components share the same sliding scale.
	var wx := clampf(demand.x*demand.x/(mag*mag), 0.0, 1.0)
	var mixed := 4.0*wx*(1.0-wx)
	var residual := clampf(curve.y - MIXED_LOSS[idx]*mixed*(1.0-0.65*wetness) - WET_LOSS[idx]*wetness*(0.6+0.4*(1.0-wx)) - LOAD_LOSS[idx]*bias, 0.70, 0.95)
	var falloff: float = curve.z * (1.0 + MIXED_FALLOFF[idx]*mixed*(1.0-0.65*wetness) + 0.20*wetness + 0.10*bias)
	var x := mag - curve.x
	# Smooth asymptote, no hard shoulder at the onset of a fully developed slide.
	return residual + (1.0-residual)/(1.0+x*x*falloff)
