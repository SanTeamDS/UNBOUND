extends SceneTree

# godot --headless --path godot --script res://tests/course/TestCourseTest.gd
const COURSE := preload("res://lab/course/TestCourse.tscn")
var floor_body := StaticBody3D.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func probe(x: float, z: float, surface := "", height := 0.0, grade := 0.0) -> void:
	var start := Vector3(x, height + 0.6, z)
	var query := PhysicsRayQueryParameters3D.create(start, Vector3(x, -0.15, z), 1)
	var hit := root.world_3d.direct_space_state.intersect_ray(query)
	var at_point := str(Vector2(x, z))
	if hit.is_empty():
		check(false, "No hit at " + at_point)
		return
	if surface.is_empty():
		check(hit.collider == floor_body, "Expected base floor at " + at_point)
		return
	check(hit.collider != floor_body and hit.collider.get_meta("surface", "") == surface,
		"Expected " + surface + " at " + at_point)
	check(absf(hit.position.y - height) < 0.001, "Height at " + at_point + ": " + str(hit.position.y))
	check(hit.normal.distance_to(Vector3(0, 1, grade).normalized()) < 0.001, "Normal at " + at_point)

func check_signs(course: Node, arm_length: float) -> void:
	# DrivingLab's near and far spring arm at rest.
	var camera := Camera3D.new()
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.fov = 47
	camera.rotation.x = -0.30
	camera.position = Vector3.UP * 0.62 + camera.basis.z * arm_length
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	viewport.add_child(camera)
	var screen := viewport.get_visible_rect()
	var previous_right := 0.0
	var count := 0
	for label: Label3D in course.find_children("*", "Label3D", true, false):
		var board := label.get_parent() as MultiMeshInstance3D
		var center := board.to_global(board.custom_aabb.get_center())
		check(center.is_equal_approx(label.to_global(label.custom_aabb.get_center())), label.text + " bounds")
		check(board.visibility_range_begin == label.visibility_range_begin and
			board.visibility_range_end == label.visibility_range_end, label.text + " ranges")
		var approach := Vector3(center.x + 3.7, 0, center.z) + camera.position
		check(approach.distance_to(center) < board.visibility_range_begin, label.text + " close view")
		if absf(center.x) > 16:
			continue
		var distance := camera.position.distance_to(center)
		check(distance > board.visibility_range_begin and distance < board.visibility_range_end,
			label.text + " hidden at spawn")
		var left := camera.unproject_position(center + Vector3(-3.7, 0.62, 0))
		var right := camera.unproject_position(center + Vector3(3.7, -0.78, 0))
		check(screen.has_point(left) and screen.has_point(right), label.text + " outside view")
		check(left.x > previous_right, label.text + " overlaps another sign")
		previous_right = right.x
		count += 1
	check(count == 5, "Expected five road signs")
	viewport.free()

func run() -> void:
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Expected Jolt")
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000, 1, 2000)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	floor_body.position.y = -0.5
	floor_body.set_meta("surface", "dry")
	floor_body.add_child(collision)
	root.add_child(floor_body)
	# Account for project autoloads, including ControlProfile.
	var initial_children := root.get_children()
	for cycle in 2:
		var course := COURSE.instantiate()
		root.add_child(course)
		await physics_frame
		await physics_frame
		var bodies := course.find_children("*", "StaticBody3D", true, false)
		check_signs(course, 6.55)
		check_signs(course, 8.1)
		check(bodies.size() == 16, "Unexpected collider count " + str(bodies.size()))
		for body in bodies:
			check(body.collision_layer == 1 and body.has_meta("surface"), "Invalid body " + body.name)
		for x in [-2, 0, 2]:
			for z in [-5, 0, 5]:
				probe(x, z)
		var lanes := {-16: "wet", -8: "gravel", 8: "grass", 16: "ice"}
		for z in [-36.1, -140, -275.9]:
			for x in lanes:
				for offset in [-0.8, 0.8]:
					probe(x + offset, z, lanes[x], 0.006)
			probe(-0.8, z, "dry", 0.006)
			probe(0.8, z, "ice", 0.006)
			probe(4, z)
		probe(0, -35.9)
		probe(0, -276.1)
		probe(26, -65, "dry", 1.25, 0.25)
		probe(36, -70, "dry", 1.5, 0.15)
		probe(36, -85, "dry", 3)
		probe(36, -100, "dry", 1.5, -0.15)
		for i in 3:
			probe(46 + i * 10, -63, "dry", 0.05 * (i + 1))
		probe(76, -60.4, "dry", 0.05, 0.125)
		probe(76, -61.2, "dry", 0.05, -0.125)
		probe(86, -95, "dry", 3)
		course.queue_free()
		await physics_frame
		await physics_frame
		check(root.get_children() == initial_children, "Course left nodes in tree")
		for x in [-16, -8, 0, 8, 16, 26, 36, 46, 56, 66]:
			probe(x, -64)
		probe(76, -60.4)
		probe(86, -95)
	print("TestCourse: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
