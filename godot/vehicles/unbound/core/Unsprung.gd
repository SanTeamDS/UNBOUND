extends RefCounted

# Short road inputs first deflect the tire, then move the hub. Only
# integrate the part of travel unexplained by the rigid body's motion.
const KG := Vector3(39.0, 33.0, 62.0)
const STIFFNESS := Vector3(224000, 175000, 245000)
var deflection := 0.0
var _speed := 0.0
var _last := 0.0
var _contact := false

# When the road falls away the unsupported wheel extends under the spring.
# This reduced, critically damped hub model is continuous in seconds; it does
# not move the chassis or apply an external force without a real road witness.
var free := false
var free_velocity := 0.0
var _last_hub:=0.0
var _hub_rate:=0.0
var _have_hub:=false
func release(dt:float, from:float, travel:float, sprung_kg:float, freq:float, kind:int)->float:
	var x:=clampf(from+travel,0.0,2.0*travel)
	var w:=TAU*freq*sqrt(sprung_kg/KG[kind])
	if not free:
		free=true
		# A final edge sample also contains the topology change; don't turn
		# that single discrete step into unlimited free-flight hub energy.
		# x*w is the free speed corresponding to the remaining spring mode.
		free_velocity=clampf(_hub_rate,-x*w,x*w) if _have_hub else 0.
	if x<0.00005 and free_velocity<=0.:return -travel
	var decay:=exp(-w*dt)
	var b:=free_velocity+w*x
	var next:float=clampf((x+b*dt)*decay,0.0,2.0*travel)
	free_velocity=(free_velocity-w*b*dt)*decay
	if next<=0.0 or next>=2.0*travel:free_velocity=0.0
	return next-travel
func sample_supported(stroke:float,dt:float)->void:
	if _have_hub and dt>0.0:_hub_rate=(stroke-_last_hub)/dt
	else:_hub_rate=0.0;_have_hub=true
	_last_hub=stroke
func reset() -> void:
	_have_hub=false;_hub_rate=0.
	free=false;free_velocity=0.
	release_contact()
func release_contact() -> void:
	_have_hub=false
	_contact = false
	deflection = 0.0
	_speed = 0.0

func update(dt: float, stroke: float, body_rate: float, kind: int) -> float:
	if not _contact or dt <= 0.0:
		_last = stroke
		_contact = true
		return stroke
	var step := stroke - _last - body_rate * dt
	_last = stroke
	# Absorb numerical noise in the estimate of ground height.
	var input := signf(step) * maxf(0, absf(step) - 0.0007)
	if is_zero_approx(input) and absf(deflection) < 0.00001 and absf(_speed) < 0.001:
		deflection = 0.0
		_speed = 0.0
		return stroke
	var w := sqrt(STIFFNESS[kind] / KG[kind])
	# Closed form of a critically damped hub response at constant road height.
	var x := clampf(deflection + input, -0.012, 0.026)
	var decay := exp(-w * dt)
	var b := _speed + w * x
	deflection = (x + b * dt) * decay
	_speed = (_speed - w * b * dt) * decay
	return stroke - deflection
