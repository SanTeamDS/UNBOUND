extends SceneTree

const MAIN_MENU := preload("res://game/ui/shell/MainMenu.tscn")
const WORLD := "res://game/World.tscn"
const ROOT_LABELS := ["Запуск", "Настройки", "Моды (скоро)", "Лаборатория (скоро)", "Авторы", "Выход"]
const ROOT_DISABLED := [false, false, true, true, false, false]

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var menu = MAIN_MENU.instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame

	var navigator = menu.navigator
	var before_skip: Control = navigator.current_screen()
	var initial_focus := root.gui_get_focus_owner()
	var main_focused := (before_skip != null and before_skip.is_visible_in_tree() and initial_focus != null
		and _labels(_buttons(before_skip)) == ROOT_LABELS and before_skip.is_ancestor_of(initial_focus))
	_check(not main_focused, "Main menu actions have no focus during the splash")
	await _press_key(KEY_ESCAPE)

	var main: Control = navigator.current_screen()
	if not _check(main is VBoxContainer and main.is_visible_in_tree() and navigator.depth() == 1,
			"Escape skips the splash and opens the main menu"):
		quit(1)
		return

	var buttons := _buttons(main)
	if not _check(_labels(buttons) == ROOT_LABELS, "Main menu actions have the expected labels and order"):
		quit(1)
		return
	_check(buttons.map(func(button: Button) -> bool: return button.disabled) == ROOT_DISABLED,
		"Mods and Laboratory are disabled")
	_check(buttons[0].has_focus(), "Splash skip hands focus to Launch")

	await _press_key(KEY_DOWN)
	_check(buttons[1].has_focus(), "Down moves focus from Launch to Settings")
	await _press_key(KEY_UP)
	_check(buttons[0].has_focus(), "Up moves focus back to Launch")
	await _press_key(KEY_DOWN)
	await _press_key(KEY_ENTER)
	_check(menu.loading and not navigator.visible and not menu.controls.is_processing_input(),
		"Loading hides the menu and locks menu navigation")
	await _press_key(KEY_ESCAPE)
	if not _check(await _wait_for_scene(WORLD) and current_scene.preview_settings,
			"Enter opens World in settings preview mode"):
		quit(1)
		return
	var settings = current_scene.menu
	var focused := root.gui_get_focus_owner()
	_check(settings.is_visible_in_tree() and focused != null and settings.is_ancestor_of(focused),
		"Full-screen Settings owns focus")
	await _press_key(KEY_ESCAPE)
	if not _check(await _wait_for_scene(MAIN_MENU.resource_path),
			"Escape returns from unchanged Settings without confirmation"):
		quit(1)
		return
	menu = current_scene
	navigator = menu.navigator
	main = navigator.current_screen()
	if not _check(main != null and navigator.depth() == 1 and _labels(_buttons(main)) == ROOT_LABELS,
			"Returning from Settings restores the main menu without the splash"):
		quit(1)
		return
	buttons = _buttons(main)
	_check(buttons[1].has_focus(), "Escape restores focus to Settings")
	_check(buttons.map(func(button: Button) -> bool: return button.disabled) == ROOT_DISABLED,
		"Returning from Settings preserves disabled actions")

	await _press_key(KEY_DOWN)
	_check(buttons[4].has_focus(), "Down skips both disabled actions and focuses Credits")
	await _press_key(KEY_ENTER)
	var credits: Control = navigator.current_screen()
	_check(_subscreen_has_focus(credits, main) and navigator.depth() == 2,
		"Enter opens Credits with focus inside the screen")
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == main and navigator.depth() == 1 and buttons[4].has_focus(),
		"Escape dismisses Credits and restores focus to its main menu action")

	await _press_key(KEY_DOWN)
	_check(buttons[5].has_focus(), "Down moves focus from Credits to Exit")
	await _press_key(KEY_ENTER)
	var exit_confirmation: Control = navigator.current_screen()
	_check(_subscreen_has_focus(exit_confirmation, main) and exit_confirmation != credits
		and navigator.depth() == 2,
		"Enter opens the Exit confirmation with focus inside the screen")
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == main and navigator.depth() == 1 and buttons[5].has_focus(),
		"Escape cancels Exit and restores focus to its main menu action")

	await _press_key(KEY_UP)
	await _press_key(KEY_UP)
	await _press_key(KEY_UP)
	_check(buttons[0].has_focus(), "Up returns to Launch across disabled actions")
	await _press_key(KEY_ENTER)
	_check(await _wait_for_scene(WORLD) and not current_scene.preview_settings and not current_scene.menu.visible,
		"Launch transfers input to World with Settings closed")
	if current_scene:
		if current_scene.scene_file_path == WORLD:
			current_scene.vehicle_audio.bind_vehicle(null)
		current_scene.queue_free()
	# Mixer callbacks follow wall time even with fixed simulation ticks.
	var deadline := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(8)
		await process_frame
	quit(0 if failures == 0 else 1)


func _wait_for_scene(path: String) -> bool:
	# Threaded resource loading follows wall time, even at a fixed simulation FPS.
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		OS.delay_msec(10)
		await process_frame
	return false


func _subscreen_has_focus(screen: Control, main: Control) -> bool:
	var focused := root.gui_get_focus_owner()
	return (screen is VBoxContainer and screen != main and screen.is_visible_in_tree()
		and focused != null and screen.is_ancestor_of(focused))


func _buttons(screen: Control) -> Array[Button]:
	var buttons: Array[Button] = []
	for child in screen.get_children():
		if child is Button:
			buttons.append(child)
	return buttons


func _labels(buttons: Array[Button]) -> Array:
	return buttons.map(func(button: Button) -> String: return button.text)


func _press_key(code: Key) -> void:
	var pressed := InputEventKey.new()
	pressed.keycode = code
	pressed.pressed = true
	root.push_input(pressed)
	await process_frame
	var released := InputEventKey.new()
	released.keycode = code
	root.push_input(released)
	await process_frame


func _check(condition: bool, label: String) -> bool:
	print("PASS " if condition else "FAIL ", label)
	if not condition:
		failures += 1
	return condition
