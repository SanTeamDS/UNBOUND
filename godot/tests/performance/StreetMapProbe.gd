extends SceneTree

# Replay the exact emitters and window transforms, without timing the rest of World.
class Recorder extends "res://game/world/slice_district/StreetLighting.gd":
	var sources: Array = []
	func lamp(pos: Vector3, main: bool) -> void:
		sources.append([pos,main])
	func window(pose: Transform3D, seed_value: float) -> void:
		sources.append([pose,seed_value])

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var district = load("res://game/world/slice_district/district.gd").new()
	var recorder := Recorder.new()
	district.street.halos.free()
	district.street = recorder
	root.add_child(district)
	district.setup(district)
	var models := [load("res://game/world/slice_district/StreetLighting.gd").new()]
	var reference := OS.get_environment("CITY_REFERENCE")
	if not reference.is_empty():
		models.append(load(reference).new())
	var expected := ""
	var valid := true
	for step in 24 * models.size():
		var batch := floori(float(step) / models.size())
		var index := (step + batch) % models.size()
		var lighting = models[index]
		lighting.image.fill(Color(0,0,0,0))
		lighting.emitters.clear()
		lighting.lit_windows = 0
		var start := Time.get_ticks_usec()
		for source in recorder.sources:
			if source[0] is Vector3:
				lighting.lamp(source[0],source[1])
			else:
				lighting.window(source[0],source[1])
		var elapsed := Time.get_ticks_usec()-start
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(lighting.image.get_data())
		var actual := digest.finish().hex_encode()
		if expected.is_empty():
			expected = actual
		valid = valid and actual == expected and lighting.emitters.size() == 6 and lighting.lit_windows == 30
		print("BAKE ",batch," ",elapsed," ",lighting.emitters.size()," ",lighting.lit_windows," ",actual," ",index)
	for model in models:
		model.halos.free()
	quit(0 if valid else 1)
