extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
const HZ := 60
const TURN := 0.55
var car: Controller
var road := StaticBody3D.new()
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func ticks(count: int) -> void:
	for i in count:
		await physics_frame

func run() -> void:
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	check_tires()
	await coast()
	await arc()
	await arc(true)
	await wet_abs()
	await lane_change()
	await wet_turn(0)
	await wet_turn(1)
	await recover()
	await powered_drift(1)
	await powered_drift(-1)
	await split_drive()
	print("Maneuver failures ", failures)
	quit(1 if failures else 0)

# Identical rolling start, independent of launch and shift calibration.
func start(speed := 20.0, mode := 0, wetness := 0.0) -> void:
	car.set_drive_mode(mode)
	car.set_road_wetness(wetness)
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP * 0.15))
	await ticks(90)
	car.linear_velocity = Vector3.FORWARD * speed
	car.gear = 2 if speed >= 18 else 1
	for wheel in car.wheels:
		wheel.omega = speed / wheel.rest.y
	await ticks(6)

func beta() -> float:
	var v := car.global_basis.inverse() * car.linear_velocity
	return rad_to_deg(atan2(v.x, absf(v.z)))

func check_tires() -> void:
	var reference := car.mass * 9.81 / 4
	var light := car.spec.tire_limit(reference * 0.5, 1)
	var nominal := car.spec.tire_limit(reference, 1)
	var heavy := car.spec.tire_limit(reference * 1.5, 1)
	check(car.spec.tire_limit(0, 1) == 0, "Grip without load")
	check(light < nominal and heavy > nominal and light + heavy < 2 * nominal, "Tire load sensitivity")
	check(light > nominal * 0.5 and heavy < nominal * 1.5, "Tire friction coefficient")
	var previous := 0.0
	for i in range(1, 1001):
		var demand := float(i) / 100.0
		var fraction := demand * Controller.Wheel.traction_scale(demand)
		check(fraction <= 1.00001 and absf(previous - fraction) < 0.011, "Discontinuous tire force")
		check(fraction >= previous if demand <= Controller.Wheel.PEAK else fraction <= previous, "Tire peak")
		previous = fraction
	check(previous > 0.75 and previous < 0.9, "Sliding friction")

func coast() -> void:
	await start()
	var speed := car.linear_velocity.length()
	await ticks(HZ * 2)
	var decel := (speed - car.linear_velocity.length()) / 2
	print("Coast m/s2 %.3f rear slip %.4f" % [decel, car.wheels[2].slip])
	check(decel > 0.4 and decel < 1.5 and not car.braking, "Coast deceleration")
	for i in 4:
		var wheel := car.wheels[i]
		check(wheel.brake_request_nm == 0.0, "Service brake on lift")
		check(wheel.axle_torque_nm == 0.0 if i < 2 else wheel.axle_torque_nm < 0.0, "RWD engine braking")

func arc(braking := false) -> void:
	await start()
	var yaw := 0.0
	var outside := 0.0
	var inside := 0.0
	var normal := 0.0
	var downforce := 0.0
	for i in 3 * HZ:
		var gas := clampf(0.06 + (20.0 - car.linear_velocity.length()) * 0.6, 0, 0.4)
		car.set_command(TURN, gas, 0, 0)
		await physics_frame
		if i >= 2 * HZ:
			yaw += -car.angular_velocity.y / HZ
			outside += (car.wheels[0].load_n + car.wheels[2].load_n) / HZ
			inside += (car.wheels[1].load_n + car.wheels[3].load_n) / HZ
			normal += car.acceleration.x / HZ
			var forward := -car.linear_velocity.dot(car.global_basis.z)
			downforce += car.spec.downforce * forward * forward * smoothstep(16, 23, forward) / HZ
	var speed := car.linear_velocity.length()
	if not braking:
		print("Turn %.3f m/s yaw %.3f rad/s ay %.3f m/s2 outer %.0f inner %.0f N beta %.2f deg" % [speed, yaw, normal, outside, inside, beta()])
		var track := 0.5 * (car.spec.front_track + car.spec.rear_track)
		var transfer := car.mass * normal * car.spec.com_height / track
		check(absf(speed - 20) < 0.2 and yaw > 0.2 and yaw < 0.4 and absf(beta()) < 4, "Steady arc")
		check(absf(normal - speed * yaw) < 0.3, "Steady lateral acceleration")
		check(absf(outside + inside - car.mass * 9.81 - downforce) < 100, "Total wheel load")
		check(absf(0.5 * (outside - inside) / transfer - 1.0) < 0.15, "Lateral weight transfer")
	var peak := 0.0
	var rear := 0.0
	var assist := 0
	var front_load := 0.0
	var heading := 0.0
	var combined := 0
	var max_use := 0.0
	for i in HZ:
		car.set_command(TURN, float(not braking), float(braking), 0)
		await physics_frame
		var active := car.traction_control
		if braking:
			active = false
		for wheel in car.wheels:
			if braking:
				active = active or wheel.abs_active
			var use := wheel.force / maxf(1.0, wheel.limit_n)
			max_use = maxf(max_use, use.length())
			if absf(use.x) > 0.5 and absf(use.y) > 0.15:
				combined += 1
		assist += int(active)
		peak = maxf(peak, absf(beta()))
		rear = maxf(rear, maxf(absf(car.wheels[2].slip), absf(car.wheels[3].slip)))
		front_load += (car.wheels[0].load_n + car.wheels[1].load_n) / HZ
		heading += -car.angular_velocity.y / HZ
	print("%s arc dv %.3f heading %.2f deg peak beta %.2f rear slip %.3f assist %d front %.0f N" % [
		"Brake" if braking else "Power", car.linear_velocity.length() - speed, rad_to_deg(heading), peak, rear, assist, front_load])
	check(assist > 20 and rear < 0.23, "ABS/TCS slip control")
	check(heading > 0.15 and heading < 0.45 and peak < 5, "Lost steering in arc")
	check(max_use > 0.9 and max_use <= 1.0001 and combined > HZ / 2, "Combined grip budget")
	var delta := car.linear_velocity.length() - speed
	if braking:
		check(delta < -8 and delta > -12 and front_load > 9000, "Brake load transfer")
	else:
		check(delta > 2.5 and delta < 6 and front_load < 6800, "Power load transfer")

func wet_abs() -> void:
	for enabled in [true, false]:
		await start(20.0, 0, 1.0)
		car.abs_enabled = enabled
		car.set_command(0, 0, 1, 0)
		var slip := 0.0
		var regulated := false
		for i in HZ:
			await physics_frame
			for wheel in car.wheels:
				slip = maxf(slip, -wheel.slip)
				regulated = regulated or wheel.abs_active
		print("Wet ABS %s peak braking slip %.3f" % [enabled, slip])
		check(regulated == enabled, "ABS switch")
		check(slip < 0.18 if enabled else slip > 0.95, "Wet brake lock")

func lane_change() -> void:
	await start(22.0)
	var peak := 0.0
	var yaw := 0.0
	for i in 3 * HZ:
		car.set_command(1 if i < 30 else (-1 if i < 60 else 0), 0.05, 0, 0)
		await physics_frame
		peak = maxf(peak, absf(beta()))
		yaw = maxf(yaw, absf(car.angular_velocity.y))
	print("Lane x %.3f m peak beta %.3f deg yaw %.3f end yaw %.4f" % [car.position.x, peak, yaw, car.angular_velocity.y])
	check(car.position.x > 2 and car.position.x < 4 and peak < 6 and yaw < 0.7, "Lane change")
	check(absf(car.angular_velocity.y) < 0.02 and absf(beta()) < 0.5, "Lane change recovery")

func wet_turn(mode: int) -> void:
	await start(20.0, mode, 1.0)
	var peak := 0.0
	var esc := 0
	for i in 5 * HZ:
		car.set_command(float(i < 180), float(i < 145), 0, 0)
		await physics_frame
		peak = maxf(peak, absf(beta()))
		esc += int(absf(car.stability) > 0.01)
	print("Wet mode %d peak beta %.2f deg ESC ticks %d exit %.2f m/s" % [mode, peak, esc, car.linear_velocity.length()])
	check(car.wheels[0].surface == "wet" and esc > 0, "Wet reset and ESC")
	check(peak < (7.0 if mode == 0 else 15.0) and car.linear_velocity.length() > 12, "Wet full throttle turn")
	check(absf(beta()) < 1 and absf(car.angular_velocity.y) < 0.05, "Wet turn recovery")

func recover() -> void:
	await start(16.0, 2)
	car.set_command(TURN, 0, 0, 0)
	await ticks(36)
	var peak := 0.0
	var rebound := 0.0
	var last := 0
	for i in 3 * HZ:
		var pull := i < 15
		var counter := clampf(deg_to_rad(beta()) * 2.7 + car.angular_velocity.y * 0.4, -1, 1)
		car.set_command(TURN if pull else counter, 0, 0, float(pull))
		await physics_frame
		peak = maxf(peak, -beta())
		rebound = maxf(rebound, beta())
		if absf(beta()) > 2.0 or absf(car.angular_velocity.y) > 0.1:
			last = i + 1
	print("Catch peak %.2f deg rebound %.2f deg recovery %.3f s exit %.2f m/s" % [peak, rebound, float(last - 15) / HZ, car.linear_velocity.length()])
	check(peak > 15 and peak < 35 and rebound < 5, "Countersteer overshoot")
	check(last - 15 < 1.4 * HZ and car.linear_velocity.length() > 8, "Catch time and exit speed")

# Fixed button timings through the same filter as keys and touch. No
# feedback from yaw/slip to the test driver during the powered slide.
func powered_drift(direction: int) -> void:
	# Historical fixed-button sequence explicitly opted into the slide aids.
	car.set_assists({"aid_drift":2, "aid_split":2, "aid_start":2})
	await start(18.0, 2)
	var driver = preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
	var held := 0
	var peak := 0.0
	var rebound := 0.0
	var heading := 0.0
	var assisted := false
	var shifts := 0
	for i in range(-29, 330):
		var turn := 1.0 if i < 7 else (-1.0 if i < 28 else 0.0)
		if i >= 210 and i < 216:
			turn = -1.0
		var gas := i >= 12 and i < 210
		driver.steer = driver._digital_steer(turn * direction, 1.0 / HZ)
		car.set_command(driver.steer, float(gas), 0, float(i >= 0 and i < 12))
		await physics_frame
		var angle := -beta() * direction
		peak = maxf(peak, angle)
		rebound = maxf(rebound, -angle)
		assisted = assisted or car.traction_control or not is_zero_approx(car.stability)
		if gas:
			held += int(angle >= 12 and angle <= 32)
			heading -= direction * car.angular_velocity.y / HZ
			shifts += int(car.shift_time > 0 and (car.spec.front_drive == 0 or angle >= 12))
	driver.free()
	car.set_assists({})
	print("Digital drift %d time in 12..32 deg %.3f s peak %.2f rebound %.2f heading %.2f exit %.2f m/s" % [
		direction, float(held) / HZ, peak, rebound, rad_to_deg(heading), car.linear_velocity.length()])
	check(not assisted and shifts == 0, "Power interrupted during drift")
	if car.spec.front_drive == 0:
		check(held > 2.4 * HZ and peak < 40 and heading > 0.65, "Sustained drift")
	else:
		check(held > (0.55 if car.spec.offroad else 0.3) * HZ and peak < 40, "Controlled slide")
	check(rebound < 6 and absf(beta()) < 1 and absf(car.angular_velocity.y) < 0.05, "Drift exit")
	check(car.linear_velocity.length() > 15, "Lost speed during drift")

func split_drive() -> void:
	var strip := CollisionShape3D.new()
	strip.shape = BoxShape3D.new()
	strip.shape.size = Vector3(20, 1, 200)
	strip.position = Vector3(10, -0.499, 0)
	strip.set_meta("surface", "ice")
	road.add_child(strip)
	await start(10.0)
	var speed := car.linear_velocity.length()
	var peak := 0.0
	var bias := 0.0
	var active := false
	check(car.wheels[2].surface == "dry" and car.wheels[3].surface == "ice", "Split setup")
	car.set_command(0, 1, 0, 0)
	for i in HZ:
		await physics_frame
		peak = maxf(peak, car.wheels[3].slip)
		bias += (car.wheels[2].axle_torque_nm - car.wheels[3].axle_torque_nm) / HZ
		active = active or car.traction_control
		check(car.wheels[0].axle_torque_nm == 0 and car.wheels[1].axle_torque_nm == 0, "Front wheel drive")
	print("Split drive dv %.3f peak ice slip %.3f yaw %.3f x %.3f" % [
		car.linear_velocity.length() - speed, peak, car.angular_velocity.y, car.position.x])
	check(active and peak < 0.35 and bias > 50, "LSD / TCS on split grip")
	check(car.linear_velocity.length() - speed > 1.9 and absf(car.position.x) < 0.38, "Split drive progress")
	strip.queue_free()
