extends SceneTree

# --headless --fixed-fps 60 --script res://tests/brakes/BrakeSystemTest.gd
const Brakes := preload("res://vehicles/unbound/core/BrakeSystem.gd")
const DT := 1.0 / 60.0
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	var brakes := Brakes.new()
	for mode in 3:
		for speed in [-10.0, 0.0, 0.5, 5.0, 28.0, 60.0]:
			brakes.reset()
			check(brakes.pressure == 0 and brakes.parking == 0 and brakes.bias(0.64) == 0.64, "Reset")
			brakes.update(DT, 1, 1, speed, 0, mode)
			check(brakes.pressure >= 0.35 and brakes.pressure < 1 and brakes.parking == 1, "First tick")
			brakes.update(DT, 1, 1, speed, 0, mode)
			check(brakes.pressure >= 0.75, "Second tick")
			brakes.update(DT, 1, 1, speed, 0, mode)
			check(brakes.pressure == 1 and brakes.bias(0.64) == (0.36 if speed < 0 else 0.64), "Full braking")
			for i in 300:
				brakes.update(DT, 0.25, 0.8, speed, -0.5, mode)
			check(brakes.pressure == 0.25 and brakes.parking >= 0.24, "Held commands")
			if mode == 2 or speed < 3:
				check(brakes.parking == 0.8, "Drift or slope")
			elif speed >= 7:
				check(brakes.parking < 0.8, "Slide assistance")
			brakes.update(DT, 0, 0, speed, 0, mode)
			check(brakes.pressure == 0 and brakes.parking == 0, "Immediate release")
	brakes.update(0.1, 2, 2, 0, 0, 0)
	check(brakes.pressure == 1 and brakes.parking == 1, "Clamp high")
	brakes.update(DT, -1, -1, 0, 0, 0)
	check(brakes.pressure == 0 and brakes.parking == 0, "Clamp low")
	for side in [-1, 1]:
		for cancel in ["lift", "coast", "reverse", "neutral", "disable", "reset", "brake", "timeout"]:
			brakes.reset()
			brakes.update(DT, 0, 1, 7, 0, 2)
			brakes.drift_entry(DT, 7, 0, side, 1, 1, 1)
			brakes.update(DT, 0, 0, 7, 0, 2)
			brakes.drift_entry(DT, 7, 0, side, 1, 1, 1)
			check(brakes.parking > 0 and brakes.parking < 1, "FWD pressure fade")
			if cancel == "reset":
				brakes.reset()
			var turn: int = 0 if cancel == "neutral" else (-side if cancel == "reverse" else side)
			for i in (22 if cancel == "timeout" else 1):
				brakes.update(DT, float(cancel == "brake"), 0, 7, 0, 2)
				var gas := 0.1 if cancel == "coast" else float(cancel != "lift")
				brakes.drift_entry(DT, 7, 0, turn, gas, 1, float(cancel != "disable"))
			check(brakes.parking == 0, "Cancel " + cancel)
			brakes.update(DT, 0, 0, 7, 0, 2)
			brakes.drift_entry(DT, 7, 0, side, 1, 1, 1)
			check(brakes.parking == 0, "No reapplication after " + cancel)
		brakes.update(DT, 0, 1, 7, side * 0.4, 2)
		brakes.drift_entry(DT, 7, side * 0.4, side, 1, 0, 1)
		check(brakes.parking < 0.1, "RWD reversal")
		brakes.update(DT, 0, 1, 7, side * 0.4, 2)
		brakes.drift_entry(DT, 7, side * 0.4, side, 1, 0, 0)
		check(brakes.parking == 1, "RWD disabled")
	print("BrakeSystem: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
