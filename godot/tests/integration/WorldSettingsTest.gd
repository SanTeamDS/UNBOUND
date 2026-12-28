extends SceneTree

class Presentation extends "res://game/services/WorldPresentation.gd":
	var saves := 0

	func save_settings() -> Error:
		saves += 1
		return OK

var failed := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		push_error(label)

func tap(button: JoyButton, device := 9) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func run() -> void:
	var service := Presentation.new()
	service.forward = true
	service.renderer = "forward_plus"
	var menu := preload("res://game/ui/WorldSettings.gd").new()
	root.add_child(menu)
	menu.bind_service(service)
	menu.open_menu(9)
	var before := service.settings_snapshot()
	tap(JOY_BUTTON_A)
	tap(JOY_BUTTON_DPAD_UP)
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	tap(JOY_BUTTON_A, 8)
	check(menu.page == 0 and menu.pending == 3 and service.state == before and service.saves == 0, "Highlight only")
	tap(JOY_BUTTON_B)
	check(menu.visible and menu.options.is_empty() and service.saves == 0, "Cancel list")
	for lower in 3:
		service.apply_settings({"fog":true,"motion_blur":true,"auto_exposure":true,"adaptive":true,"filter":"fsr2"})
		tap(JOY_BUTTON_A)
		for i in 4:
			if menu.pending == 3: break
			tap(JOY_BUTTON_DPAD_UP)
		tap(JOY_BUTTON_A)
		var state := service.settings_snapshot()
		check(state.finish == 2 and state.coat, "Ultra+ finish")
		check(state.scale == 1.0 and state.aa == "msaa4" and state.filter == "bilinear" and state.detail == 2, "Native MSAA")
		check(state.ssr and state.ssao and state.probe and state.af == 4 and state.shadow == 4096 and state.cascades == 4, "Ultra+ effects")
		check(not state.fog and not state.motion_blur and not state.auto_exposure and not state.adaptive, "Ultra+ exclusions")
		tap(JOY_BUTTON_A)
		for i in lower+1:
			tap(JOY_BUTTON_DPAD_DOWN)
		tap(JOY_BUTTON_A)
		check(menu.profile == lower and not service.state.ssr and not service.state.ssao and not service.state.probe, "Downgrade %d" % lower)
	check(service.saves == 6, "One save per acceptance")
	tap(JOY_BUTTON_B)
	check(not menu.visible, "Close menu")
	service.forward = false
	service.mobile = true
	service.renderer = "mobile"
	menu.open_menu()
	tap(JOY_BUTTON_A)
	check(menu.options == [0,1,2], "No mobile Ultra+")
	tap(JOY_BUTTON_B)
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_A)
	check(menu.options == [0,1,2,3,4], "Mobile resolution cap")
	menu.free()
	service.free()
	print("World settings failures ", failed)
	quit(failed)
