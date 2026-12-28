extends SceneTree

const Stock := preload("StockWheel.gd")
const Experiment := preload("Wheel.gd")
var failures := 0
var checks := 0
var max_delta := 0.0
var changed := 0
var peak_ratio := 0.0

func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 8: print("FAIL ", msg)

func _initialize() -> void:
	var optin := OS.get_cmdline_user_args().has("--unbound-p1-tires")
	# Grounded wheel kernel comparison only, not a stand-in for Jolt/world testing.
	for kind in 3:
		for speed: float in [0.0,-0.5,2.0,3.8,15.0,-15.0]:
			for load: float in [0.0,1600.0,3900.0,6800.0]:
				for mu: float in [0.15,0.72,1.0]:
					var radius: float = [0.4317,0.365,0.4536][kind]
					var inertia: float = [1.55,1.18,3.05][kind]
					var n1 := Node3D.new()
					var n2 := Node3D.new()
					var a := Stock.new(n1,Vector3.UP*radius,RID(),32)
					var b := Experiment.new(n2,Vector3.UP*radius,RID(),32)
					check((b._p1_curve != null) == optin,"debug opt-in")
					for w in [a,b]:
						w.grounded = load > 0
						w.load_n = load
						w.reference_n = 3900.0
						w.camber_rad = 0.035
						w.tire_kind = kind
						w.omega = speed/radius
						w.velocity = Vector3(0,0,-speed)
					for i in 72:
						for w in [a,b]:
							w.velocity.x = signf(speed)*[0.0,1.4,-2.8][int(i/24.0)]
							w.prepare_contact(1.0/60,load*mu,0.55)
						var drive: float = [650.0,-120.0,0.0][int(i/24.0)]
						var brake := 330.0 if i >= 48 else 0.0
						var fa := a.tire(1.0/60,drive,brake,inertia,true)
						var fb := b.tire(1.0/60,drive,brake,inertia,true)
						check(fb.is_finite() and is_finite(b.omega) and is_finite(b.condition.temperature_c),"finite")
						var d := fb.distance_to(fa)
						max_delta = maxf(max_delta,d)
						if d > 0.1: changed += 1
						if not optin or absf(speed) <= 2.5 or load == 0.0:
							check(fa == fb and a.omega == b.omega and a.abs_active == b.abs_active,"legacy parity / low-speed / airborne")
						if b.limit_n > 0.0:
							peak_ratio = maxf(peak_ratio,fb.length()/b.limit_n)
							check(fb.length() <= b.limit_n*1.00001,"combined cap")
					n1.free()
					n2.free()
	check((changed > 0) == optin,"opt-in produces rolling differences")
	print("P1_WHEEL_JSON ",JSON.stringify({"mode":"candidate" if optin else "control","checks":checks,"failed":failures,"max_vector_delta_n":max_delta,"changed_states":changed,"peak_force_to_limit":peak_ratio}))
	quit(1 if failures else 0)
