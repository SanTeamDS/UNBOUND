extends SceneTree

const Fixture = preload("res://tests/effects/TestTireEffects.gd")
const Effects = preload("res://vehicles/unbound/view/effects/TireEffects.gd")
const DT := 1.0 / 60.0
var fx := Effects.new()
var car := Fixture.Vehicle.new()
var failed := false

func _initialize():
	run.call_deferred()

func step(w, speed: float, lateral: float, slip: float, angle: float) -> float:
	w.longitudinal = speed
	w.lateral = lateral
	w.slip = slip
	w.slip_angle = angle
	w.velocity = Vector3(lateral,0,-speed)
	w.contact_point += w.velocity * DT
	w.force.y = -signf(lateral) * w.load_n
	fx._physics_process(DT)
	return fx._contacts[car.wheels.find(w)].smoke_emitted

func scenario(label, ticks, speed, lateral, slip, lower, upper, corner := 2):
	fx.clear_tracks()
	var peak := 0.0
	var count := 0
	var w = car.wheels[corner]
	for i in ticks:
		var emitted := step(w,speed,lateral,slip,atan2(lateral,maxf(speed,2.5)))
		peak = maxf(peak,emitted)
		count += int(emitted>0)
	print(label," ticks=",ticks," puffs=",count," peak=",peak)
	if peak < lower or peak > upper or (lower > 0 and count < 5):
		failed = true
		push_error(label)
	for i in 30:
		if step(w,speed,0,0,0) > 0: failed = true

func replay(path: String):
	var file := FileAccess.open(path,FileAccess.READ)
	if not file:
		failed = true
		push_error(path)
		return
	var header := file.get_csv_line()
	var groups := {}
	var last := ""
	var rows := 0
	for key in ["case","kmh","rl_slip","rr_slip","rl_alpha","rr_alpha","contacts"]:
		if not header.has(key):
			failed = true
			push_error(key)
			return
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() != header.size(): continue
		var scenario_name := row[header.find("case")]
		if scenario_name != last:
			fx.clear_tracks()
			last = scenario_name
		var group := scenario_name.get_slice("_",0)
		if group in ["live","small","straight"]: group = scenario_name.trim_suffix("_-1").trim_suffix("_1")
		if not groups.has(group): groups[group] = [0,0,0,0.0]
		var stats = groups[group]
		var speed := absf(float(row[header.find("kmh")]))/3.6
		# Approximate rear velocities from body speed and rear slip angle.
		# CSV lacks corner loads and forces. Use full load and |Fy|/Fz = 1.
		for i in 2:
			var prefix := "rl" if i == 0 else "rr"
			var angle := deg_to_rad(float(row[header.find(prefix+"_alpha")]))
			var w = car.wheels[2+i]
			w.grounded = row[header.find("contacts")] == "4"
			w.longitudinal = speed*cos(angle)
			w.lateral = speed*sin(angle)
			w.velocity = Vector3(w.lateral,0,-w.longitudinal)
			w.contact_point += w.velocity*DT
			w.slip_angle = angle
			w.slip = float(row[header.find(prefix+"_slip")])
			w.force.y = -signf(w.lateral)*w.load_n
		fx._physics_process(DT)
		rows += 1
		for i in [2,3]:
			var density: float = fx._contacts[i].smoke_emitted
			stats[0] += 1
			stats[1] += int(density>0)
			stats[2] += int(density>=0.5)
			stats[3] = maxf(stats[3],density)
	print("CSV rows=",rows," group [rear wheel ticks, puffs, dense, peak]")
	if rows == 0: failed = true
	for group in groups: print(group," ",groups[group])

func run():
	root.add_child(fx)
	fx.bind_vehicle(car)
	scenario("light combined",180,15.0,3.1,0.18,0,0)
	scenario("brief spin",12,15.0,0.0,0.8,0,0.08)
	scenario("brief slide",12,15.0,9.0,0.0,0,0.08)
	# 60 km/h, mild lateral slip must not create visible dry smoke.
	for degrees in [6, 9, 12]:
		var angle := deg_to_rad(degrees)
		scenario("60 km/h %d deg" % degrees,180,60/3.6*cos(angle),60/3.6*sin(angle),0.0,0,0)
	scenario("front scrub",180,15.0,8.0,0.0,0,0,0)
	scenario("front lock",120,15.0,0.0,-1.0,0.9,1,0)
	car.wheels[3].lateral = 6.0
	scenario("front during drift",120,15.0,8.0,0.0,0.9,1,0)
	car.wheels[3].lateral = 0.0
	scenario("drift",120,15.0,8.0,0.0,0.9,1)
	scenario("burnout",120,0.0,0.0,4.0,0.9,1)
	var args := OS.get_cmdline_user_args()
	if args.size(): replay(args[0])
	fx.free()
	car.free()
	print("SmokeEnvelope ", "FAIL" if failed else "PASS")
	quit(int(failed))
