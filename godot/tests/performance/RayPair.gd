extends SceneTree
## Interleave the original and reused queries inside the same World.
func _initialize() -> void:
	run.call_deferred()

func original(player, a: Vector3, b: Vector3, mask: int) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(a,b,mask,[player.get_rid()])
	query.collide_with_bodies = true
	query.collide_with_areas = (mask & player.TARGET_MASK) != 0
	return player.get_world_3d().direct_space_state.intersect_ray(query)

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	for i in 90: await physics_frame
	var actor = world.player
	var a: Vector3 = actor.global_position + Vector3.UP
	var b := a - Vector3.UP*3.0
	for mask in [1, actor.TARGET_MASK, 1]:
		for end in [b,a+Vector3.UP]:
			if original(actor,a,end,mask) != actor._ray(a,end,mask):
				quit(1)
				return
	var before := original.bind(actor,a,b,1)
	var after := Callable(actor,"_ray").bind(a,b,1)
	for batch in 21:
		var times := [0,0]
		for index in [batch%2,1-batch%2]:
			var query := before if index == 0 else after
			var start := Time.get_ticks_usec()
			for i in 2000: query.call()
			times[index] = Time.get_ticks_usec()-start
		print("PAIR ",batch," ",times[0]," ",times[1])
	quit()
