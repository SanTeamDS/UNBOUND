extends SceneTree

class MenuStub extends RefCounted:
	var opened := false
	func open() -> void:
		opened = true

class DriverStub extends Node:
	var buttons := Control.new()
	var regions: Array[Rect2] = []
	var left_handed := false
	func _init() -> void:
		add_child(buttons)

class LabStub extends Node:
	var rc12_physics := false
	var camera_mode := 0
	var driver := DriverStub.new()
	var menu := MenuStub.new()
	var calls: Array[String] = []
	func _init() -> void:
		add_child(driver)
	func open_radial() -> void: calls.append("radial")
	func cycle_mode() -> void: calls.append("mode")
	func toggle_course() -> void: calls.append("course")
	func lights() -> void: calls.append("lights")
	func change_view() -> void: calls.append("view")
	func toggle_high() -> void: calls.append("high")
	func toggle_signal(value: int) -> void: calls.append("signal:%d" % value)
	func cycle_wipers() -> void: calls.append("wipers")

var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.size = Vector2i(1280,720)
	var host := LabStub.new()
	root.add_child(host)
	host.driver.buttons.visible = true
	host.driver.regions = [Rect2(40,560,130,130),Rect2(185,560,130,130),
		Rect2(1010,490,140,210),Rect2(850,560,130,130),Rect2(850,420,130,110)]
	var hud := preload("res://lab/Hud.gd").new()
	hud.bind(host)
	root.add_child(hud)
	await process_frame
	hud.display({"speed_kmh":128,"rpm":5360,"gear":4,"abs":true,"tcs":true,
		"esc":false,"headlights":true,"high":true,"blink":true,
		"signal_mode":-1,"wipers":2},false)
	check(hud.speed == 128 and hud.gear == "4", "speed and gear API")
	check(hud._rpm_value == 5360 and hud._assists == 3, "rpm and assist indicators")
	check(hud._signal_mode == -1 and hud._high and hud._wipers == 2, "lamp telemetry")
	for button in hud.find_children("*", "Button", true, false):
		check(hud.get_global_rect().encloses(button.get_global_rect()), "offscreen button " + button.text)
	check(host.calls.is_empty(), "no lab call during initialization")
	hud.mode_button.pressed.emit()
	check(host.calls == ["radial"] and hud._toolbar.size() == 4, "compact toolbar")
	host.camera_mode = 3
	root.size = Vector2i(1280,720)
	hud._layout()
	check(hud._cabin and hud._dash.size.y <= 60, "cabin uses compact strip")
	host.driver.left_handed = true
	root.size = Vector2i(960,720)
	hud._layout()
	check(hud._dash.position.y + hud._dash.size.y <= hud.size.y, "narrow strip stays onscreen")
	print("HudTest failures: ", failures)
	hud.queue_free()
	host.queue_free()
	await process_frame
	quit(1 if failures else 0)
