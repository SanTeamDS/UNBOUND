extends SceneTree
## Run from the isolated test profile after importing the project.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 90: await physics_frame
	w.controls.vehicle_near = false
	var p: Vector3 = w.player.global_position + Vector3.UP
	var hits := 0
	for batch in 10:
		var start := Time.get_ticks_usec()
		for i in 5000: w._update_action()
		var middle := Time.get_ticks_usec()
		for i in 5000:
			if not w.player._ray(p, p - Vector3.UP * 3.0).is_empty(): hits += 1
		var end := Time.get_ticks_usec()
		for i in 5000: w._follow(1.0/60.0)
		var camera_end := Time.get_ticks_usec()
		print("PROBE ",batch," ",middle-start," ",end-middle," ",hits," ",w.hud.interaction.disabled," ",camera_end-end)
	quit(0 if hits == 50000 and w.hud.interaction.disabled else 1)
