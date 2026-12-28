extends SceneTree

const Links = preload("res://vehicles/unbound/core/SuspensionLinks.gd")
const Hub = preload("res://vehicles/unbound/core/Unsprung.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _init() -> void:
	for kind in 3:
		for front in [true,false]:
			var right := Links.geometry(kind, front, 1, 1)
			check(right.x < 0 and absf(right.x) <= deg_to_rad(1.5), "Inward camber")
			check(right == -Links.geometry(kind,front,-1,1), "Mirrored geometry")
			check(Links.geometry(kind,front,1,0) == Vector2.ZERO, "Neutral alignment")
		for hz in [30,60,120]:
			var hub := Hub.new()
			var dt := 1.0 / float(hz)
			hub.update(dt,0,0,kind)
			var last := 0.0
			for i in hz:
				var pos := hub.update(dt,0.07,0,kind)
				if i == 0: check(pos < 0.07, "Tire compliance")
				check(pos >= last and pos <= 0.07, "No hub overshoot")
				last = pos
			check(absf(last-0.07)<0.0001, "Hub recovery")
			hub.reset()
			check(hub.update(dt,0.03,0,kind) == 0.03, "New contact")
		var wheels := []
		for i in 4:
			wheels.append({"tire_kind":kind, "grounded":true, "force":Vector2(-1500,0),
					"normal":Vector3.UP, "load_n":3500.0})
		Links.pitch_support(wheels,0.5,2.7,20.0)
		check(wheels[0].load_n > 3500 and is_equal_approx(wheels[0].load_n + wheels[2].load_n,7000), "Balanced anti-dive")
		var last: float = wheels[0].load_n
		wheels[2].grounded = false
		Links.pitch_support(wheels,0.5,2.7,20.0)
		check(last == wheels[0].load_n, "No support with lost contact")
	print("Suspension link failures ", failures)
	quit(1 if failures else 0)
