extends SceneTree

const Effects := preload("res://vehicles/unbound/view/effects/TireEffects.gd")
const DT := 1.0/60.0

class Wheel:
	var grounded := true
	var load_n := 3200.0
	var surface := "dry"
	var road_wetness := 0.0
	var forward := Vector3.FORWARD
	var right := Vector3.RIGHT
	var contact_point := Vector3.ZERO
	var normal := Vector3.UP
	var velocity := Vector3.FORWARD*15
	var slip := 0.02
	var slip_angle := 0.01
	var longitudinal := 15.0
	var lateral := 0.0
	var force := Vector2.ZERO

class Vehicle extends RigidBody3D:
	var wheels := [Wheel.new(),Wheel.new(),Wheel.new(),Wheel.new()]
	var road_wetness := 0.0
	var braking := false
	var gear := 1

var car := Vehicle.new()
var fx := Effects.new()

func _initialize() -> void:
	run.call_deferred()

func advance(steps: int) -> void:
	for n in steps:
		for w in car.wheels:
			w.contact_point += w.velocity*DT
		fx._physics_process(DT)

func run() -> void:
	root.add_child(fx)
	fx.bind_vehicle(car)
	advance(60)
	assert(not fx._trails and not fx._plumes)
	var w: Wheel = car.wheels[2]
	w.lateral = 3.1
	w.slip_angle = 0.25
	w.force.y = -3000
	advance(180)
	assert(fx._trails and not fx._plumes)
	w.lateral = 6.0
	w.slip_angle = 0.4
	advance(24)
	assert(fx._plumes and fx._plumes.visible)
	fx.set_quality(0)
	fx.set_quality(2)
	w.lateral = 0.0
	w.slip_angle = 0.01
	w.force = Vector2.ZERO
	w.slip = 0.62
	w.grounded = false
	advance(5)
	assert(not fx._trails)
	w.grounded = true
	advance(4)
	assert(fx._trails.next==3 and fx._plumes.next>0)
	assert(fx.is_processing() and fx._noise != null)
	assert(fx._plumes.material.get_shader_parameter("economy") == fx._mobile)
	w.contact_point += Vector3.RIGHT*50
	advance(1)
	assert(fx._trails.next==3)
	w.grounded = false
	advance(8)
	w.grounded = true
	advance(1)
	assert(fx._trails.next==3)
	w.slip = -1
	advance(2)
	assert(fx._trails.next==5)
	w.slip = 0
	w.lateral = 6
	w.slip_angle = 0.35
	advance(2)
	assert(fx._trails.next==7)
	fx.clear_tracks()
	assert(not fx._trails.visible and not fx._plumes.visible)
	assert(not fx.is_processing())
	w.normal = Vector3(0,1,0.15).normalized()
	w.velocity = Vector3(0,2.25,-15)
	advance(3)
	assert(fx._trails.next==2)
	assert(absf(fx._contacts[2].span.dot(w.normal))<0.0001)
	# The headless dummy renderer returns identity for all instance transforms.
	if DisplayServer.get_name() != "headless":
		var segment := fx._trails.multimesh.get_instance_transform(1)
		assert(absf(segment.basis.z.dot(w.normal))<0.0001)
		assert(absf(segment.basis.x.dot(w.normal))<0.0001)
		assert((segment.origin+segment.basis.z).distance_to(w.contact_point+w.normal*0.006)<0.0001)
	w.grounded = false
	fx._physics_process(16)
	w.grounded = true
	assert(not fx._trails.visible)
	w.surface = "ice"
	advance(10)
	assert(not fx._trails.visible and not fx._plumes.visible)
	w.lateral = 0
	w.slip_angle = 0
	for kind in ["wet","gravel","grass"]:
		fx.clear_tracks()
		w.surface = kind
		advance(5)
		assert(fx._plumes.visible == (kind != "wet"))
		assert(fx._trails.visible == (kind != "wet"))
	fx.clear_tracks()
	w.surface = "wet"
	w.slip = -1.0
	advance(6)
	assert(fx._trails.next == 5 and not fx._plumes.visible)
	w.surface = "dry"
	w.road_wetness = 0.6
	advance(1)
	assert(fx._trails.next == 5 and not fx._plumes.visible)
	w.road_wetness = 0.0
	w.velocity = -w.velocity
	w.longitudinal = -15.0
	advance(1)
	assert(fx._trails.next == 5)
	advance(2)
	assert(fx._trails.next == 7 and fx._plumes.visible)
	w.slip = 0.0
	advance(2)
	assert(fx._trails.next == 9)
	for i in car.wheels.size():
		car.wheels[i] = Wheel.new()
	advance(1)
	assert(not fx._trails.visible and not fx._plumes.visible)
	w = car.wheels[2]
	w.velocity = Vector3.ZERO
	w.longitudinal = 0.0
	w.slip = 3.0
	advance(12)
	assert(not fx._trails.visible and fx._plumes.visible)
	# Weather may change one physics tick before the wheels report wet contact.
	car.road_wetness = 0.5
	advance(1)
	assert(not fx._plumes.visible and not fx.is_processing())
	advance(12)
	assert(fx._plumes.next == 0)
	car.road_wetness = 0.0
	w.velocity = Vector3.FORWARD * 15
	w.longitudinal = 15.0
	for tire in car.wheels:
		tire.slip = 0.55
		tire.surface = "dry"
	for level in [2,1]:
		fx.set_quality(level)
		fx.clear_tracks()
		var start := Time.get_ticks_usec()
		advance(3600)
		print("quality ",level," us/tick ",(Time.get_ticks_usec()-start)/3600.0)
		var cap := (1024 if level == 2 else 512) if fx._mobile else (2048 if level == 2 else 768)
		assert(fx._trails.multimesh.visible_instance_count == cap)
		assert(not fx._plumes if level==1 else fx._plumes.multimesh.visible_instance_count == (64 if fx._mobile else 96))
	fx.set_quality(0)
	assert(not fx.is_physics_processing() and not fx._trails and not fx._plumes)
	fx.set_quality(2)
	advance(3)
	assert(fx._trails.visible and fx._plumes.visible)
	car.freeze = true
	root.add_child(car)
	car.global_transform = Transform3D(Basis(Vector3.UP, PI/2), Vector3(8,0,9))
	car.reset_physics_interpolation()
	car.linear_velocity = Vector3.LEFT * 16.0
	car.angular_velocity = Vector3.UP * 0.8
	car.braking = true
	fx._process(DT)
	var mat := fx._plumes.material
	var hull: Transform3D = mat.get_shader_parameter("world_to_car")
	assert((hull * car.global_position).length() < 0.001)
	var flow: Vector3 = mat.get_shader_parameter("car_flow")
	assert(flow.is_equal_approx(Vector3.FORWARD * 16.0))
	assert(is_equal_approx(mat.get_shader_parameter("yaw_rate"), 0.8))
	var red: Vector3 = mat.get_shader_parameter("rear_light")
	assert(red.x == 1.0 and red.z < 0.05)
	car.gear = -1
	fx._process(DT)
	assert(mat.get_shader_parameter("rear_light").z > 0.5)
	car.braking = false
	car.gear = 1
	fx._process(DT)
	assert(mat.get_shader_parameter("rear_light") == Vector3.ZERO)
	fx.bind_vehicle(null)
	assert(not fx.is_physics_processing() and not fx._trails.visible)
	car.free()
	fx.free()
	print("TireEffects PASS")
	quit()
