extends SceneTree
const B := preload("res://vehicles/unbound/core/NormalCornerBudget.gd")
func _initialize() -> void:
	var checks := 0
	var errors := 0
	var r := RandomNumberGenerator.new()
	r.seed = 6203
	for i in 12000:
		var s := r.randf_range(0,40)
		var d := r.randf()
		var p := r.randf_range(-.6,.6)
		var beta := r.randf_range(-.8,.8)
		var yaw_error := r.randf_range(-1,1)
		var alpha := r.randf_range(-.8,.8)
		var g := B.gain(s,d,p,beta,yaw_error,alpha)
		var old := r.randf_range(.66,.98)
		var side := r.randf_range(0,4)
		var selected := B.lateral_reserve(old,side,g)
		var ok := g >= 0 and g <= 1 and absf(g - B.gain(s,d,p,-beta,-yaw_error,-alpha)) < 1e-8
		if s <= .5 or s >= 14 or absf(yaw_error) >= .42 or absf(alpha) >= .29 or p <= .04:
			ok = ok and g == 0.0
		ok = ok and B.advance(.4,0,1.0/60) == 0.0 and B.advance(0,1,1.0/60) <= .050001
		ok = ok and .81 * old - 1e-8 <= selected and selected <= old + 1e-8 and B.lateral_reserve(old,side,0) == old
		checks += 4
		if not ok:
			errors += 1
	print("NORMAL_BUDGET_SCALAR ",checks," failures ",errors)
	quit(1 if errors else 0)
