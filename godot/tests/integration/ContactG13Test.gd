extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 100: await physics_frame
	var cover = w.city.district.cover
	var street: Texture2D = cover.tiles.get_shader_parameter("contacts")
	var yard: Texture2D = cover.runway.get_shader_parameter("contacts")
	var a := street.get_image()
	var b := yard.get_image()
	check(a.has_mipmaps() and a.get_format()==Image.FORMAT_R8,"Mipmapped R8 street map")
	check(a.get_pixel(404,427).r>0.9 and a.get_pixel(384,418).r<0.01,"Tree and open sidewalk")
	check(a.get_pixel(382,444).r>0.45,"Building plinth")
	check(b.get_pixel(469,309).r>0.9,"Yard tree")
	for wet in [0.0,1.0,0.0]:
		cover.apply(wet,1)
		check(cover.paving[0].material_override==cover.tiles and
				cover.tiles.get_shader_parameter("contacts")==street,"Persistent contact in rain and sun")
	for body in [w.car,w.parking.cars.Hatch.body,w.parking.cars.Offroad.body]:
		var shade := body.get_node("ChassisOcclusion") as MeshInstance3D
		check(shade.visible and shade.global_position.distance_to(body.wheels[0].contact_point)<2.2 and
				shade.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"Grounded "+str(body.name))
		var wheel = body.wheels[0]
		var original = wheel.grounded
		wheel.grounded = false
		shade._physics_process(0.0)
		check(not shade.visible,"Unsupported "+str(body.name))
		wheel.grounded = original
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	print("G13 failures ",failures)
	quit(int(failures > 0))
