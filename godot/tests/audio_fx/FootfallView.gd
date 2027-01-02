extends SceneTree
## Forward+ witness of the actual skinned R4 pose on a footstep event.
## Run with --fixed-fps 60 --script res://tests/audio_fx/FootfallView.gd -- --fx-qa=<path>
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var output := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fx-qa="): output = arg.trim_prefix("--fx-qa=")
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	var world := current_scene
	var mix := root.get_node("CityAudioFX")
	for i in 45: await physics_frame
	world.set_process(false)
	for hud in world.get_children():
		if hud is CanvasLayer: hud.hide()
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.current = true
	cam.fov = 34.
	var p: CharacterBody3D = world.player
	p.set_camera_angles(0., .2)
	var shots := 0
	for i in 145:
		var before: int = mix.counters.get("step", 0)
		p.set_controls(Vector2(0,-.45 if shots<2 else -1.), Vector2.ZERO, shots>=2, false, false, false, false, 0)
		await physics_frame
		if mix.counters.get("step", 0) <= before: continue
		if shots==2 and p.velocity.length()<5.8: continue
		cam.global_position = p.global_position + Vector3(2.6,.59,.35)
		cam.look_at(p.global_position + Vector3.UP*.58)
		print("FOOTFALL ", shots, " phase=", p.rig._gait.phase, " speed=", p.velocity.length(), " surface=", mix.floor_mat)
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		frame.resize(640, 360)
		if frame.save_png(output + str(shots) + ".png") != OK: break
		shots += 1
		if shots==4: break
	world.queue_free()
	await create_timer(.48).timeout
	quit(0 if shots==4 else 1)
