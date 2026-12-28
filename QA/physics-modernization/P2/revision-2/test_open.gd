extends SceneTree
# Diagnostic only; same fixture and actual vehicle method for STOCK and OPEN_ONLY.
const Sport = preload("res://vehicles/unbound/core/Sport.tscn")
func _initialize() -> void:
	run.call_deferred()
func run() -> void:
	var car = Sport.instantiate()
	root.add_child(car)
	car.spec = car.spec.duplicate()
	car.spec.differential_type = 0
	car.spec.diff_preload = 50.0
	car.spec.diff_preload_response = 1.0
	var max_bias := 0.0
	var nonzero := 0
	var n := 0
	for gear: int in [-1, 0, 1, 3]:
		car.gear = gear
		for speeds: Vector2 in [Vector2.ZERO, Vector2(30, 0), Vector2(0, 30)]:
			car.wheels[2].omega = speeds.x
			car.wheels[3].omega = speeds.y
			for limits: Vector2 in [Vector2(3600,3600),Vector2(7000,100),Vector2(0,0)]:
				car.wheels[2].limit_n = limits.x
				car.wheels[3].limit_n = limits.y
				for torque: float in [-1500.0,0.0,1500.0]:
					var result: float = car._differential(torque, 1.0/60, 2)
					max_bias = maxf(max_bias, absf(result))
					nonzero += int(absf(result)>1.0e-9)
					n += 1
	print("OPEN_FAULT ",JSON.stringify({"cases":n,"nonzero_intershaft_bias":nonzero,"max_bias_Nm":max_bias}))
	car.queue_free()
	quit(0)
