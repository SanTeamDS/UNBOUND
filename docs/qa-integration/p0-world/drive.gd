extends SceneTree
var h
func _initialize():
	run.call_deferred()
func key(code,pressed):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func ticks(n):
	for i in n:await physics_frame
func snap(label):
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	img.resize(960,540)
	img.save_png(ProjectSettings.globalize_path("res://../build/main-p0/world-"+label+".png"))
func run():
	h=load("res://game/World.tscn").instantiate()
	root.add_child(h)
	current_scene=h
	await ticks(60)
	key(KEY_C,true)
	key(KEY_C,false)
	await ticks(270)
	print("state ",h.session.state)
	h.select_map(1)
	await ticks(80)
	h.menu._change(2,"tracks")
	for wet in [0,1]:
		h.menu._change(wet,"weather")
		h.reset()
		await ticks(80)
		key(KEY_UP,true)
		for i in 480:
			await physics_frame
			if h.car.linear_velocity.length()*3.6>=60:break
		key(KEY_UP,false)
		print("entry ",h.car.linear_velocity.length()*3.6," wet ",h.car.road_wetness)
		key(KEY_RIGHT,true)
		var peak=0.
		for i in 180:
			await physics_frame
			peak=maxf(peak,absf(rad_to_deg(h.car.get_telemetry().slip_angle)))
			if i==140:await snap("turn-"+str(wet))
		key(KEY_RIGHT,false)
		print("peak ",peak," exit ",h.car.linear_velocity.length()*3.6)
		key(KEY_DOWN,true)
		for i in 200:
			await physics_frame
			if h.car.linear_velocity.length()<0.1:break
		key(KEY_DOWN,false)
		await ticks(40)
	h.select_map(2)
	await ticks(80)
	h.select_map(0)
	await ticks(80)
	key(KEY_C,true)
	key(KEY_C,false)
	await ticks(215)
	print("return ",h.session.state," grounded ",h.player.grounded)
	h.vehicle_audio.bind_vehicle(null)
	h.queue_free()
	await ticks(20)
	quit()
