extends SceneTree

class Car extends RigidBody3D:
	var wheels := [{"grounded":true, "velocity":Vector3(0,0,-18), "load_n":3100, "surface":"wet", "normal":Vector3.UP, "contact_point":Vector3.ZERO}]

class Lab extends Node3D:
	var car := Car.new()
	var camera := Camera3D.new()
	var rig := {"CABIN":3}
	var camera_mode := 0
	var menu := {"state":{"road_volume":7}}

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var lab := Lab.new()
	root.add_child(lab)
	lab.car.freeze = true
	lab.add_child(lab.car)
	lab.add_child(lab.camera)
	lab.camera.position = Vector3(0,1.3,4)
	var rain := preload("res://lab/weather/Rain.gd").new()
	lab.add_child(rain)
	rain.bind(lab)
	assert(not rain.is_processing() and rain.get_child_count() == 0)
	rain.apply_weather(false,0,1,0)
	await process_frame
	await process_frame
	assert(rain._spray.visible and not rain._sound)
	lab.car.wheels[0].grounded = false
	rain._process(0.5)
	assert(not rain._spray.visible)
	lab.car.wheels[0].grounded = true
	lab.car.wheels[0].velocity = Vector3.ZERO
	rain._process(0.1)
	assert(not rain._spray.visible)
	rain.set_wetness(-0.2)
	assert(not rain.is_processing() and rain._wet == 0.0)
	rain.set_wetness(1.1)
	assert(rain.is_processing() and rain._wet == 1.0 and not rain._fall)
	lab.camera_mode = 3
	for quality in 3:
		rain.apply_weather(quality==1,1,0,quality)
		await process_frame
		assert(rain._fall.visible and rain._glass.visible and rain._sound.playing)
		assert(not rain._spray.visible)
		assert(rain._glass.layers == (1 << 18))
		assert(rain._wipers.layers == rain._glass.layers)
		assert(lab.camera.get_cull_mask_value(19))
		var phase := rain._phase
		var stream := rain._sound.stream
		var drops := rain._glass.multimesh
		rain.set_wetness(0.5)
		assert(is_equal_approx(rain._spray.material_override.get_shader_parameter("strength"), 0.08 if quality == 1 else 0.165))
		rain.set_wetness(0.0)
		assert(rain._sound.playing and rain._sound.stream == stream and rain._phase == phase)
		assert(rain._rain == 1.0 and rain._glass.multimesh == drops and rain.is_processing())
		var storm := rain._rate
		rain.apply_weather(false,0.48,0,quality)
		rain._process(0.1)
		assert(rain._rate > 0.0 and rain._rate < storm)
		rain.set_wiper_mode(2)
		rain._process(0.15)
		var slow := rain._rate
		rain.set_wiper_mode(3)
		rain._process(0.25)
		assert(rain._rate > slow and slow > 0.0 and rain._wipers.visible)
		assert(rain._glass.material_override.get_shader_parameter("wipe") == rain._wipers.material_override.get_shader_parameter("wipe"))
		rain.set_wiper_mode(1)
		rain._process(1.0)
		assert(not rain._wipers.visible and rain._phase == 0.0 and rain._glass.visible)
		rain._process(2.0)
		assert(rain._travel == 0.0)
		rain.set_wiper_mode(0)
	var cabin_gain := rain._sound.volume_linear
	lab.camera_mode = 0
	lab.camera.position.z = -3.0
	rain._process(0.1)
	assert(rain._glass.visible and rain._wipers.visible and rain._sound.volume_linear > cabin_gain)
	lab.camera.position.z = 4.0
	lab.menu.state.road_volume = 0
	await process_frame
	assert(not rain._sound.playing and not rain._glass.visible and not rain._wipers.visible)
	rain.apply_weather(false,0,0,2)
	assert(not rain.is_processing() and not rain._fall.visible and not rain._sound.stream)
	lab.queue_free()
	# Mixer cleanup runs in real time even when --fixed-fps accelerates the tree.
	for i in 24:
		OS.delay_msec(15)
		await process_frame
	print("TestRain PASS")
	quit()
