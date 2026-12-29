extends SceneTree

const MAIN_MENU := preload("res://game/ui/shell/MainMenu.tscn")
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
	var settings: Control = navigator.current_screen()
	_check(_subscreen_has_focus(settings, main) and navigator.depth() == 2,
		"Enter opens Settings with focus inside the screen")
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == main and navigator.depth() == 1 and buttons[1].has_focus(),
		"Escape dismisses Settings and restores focus to its main menu action")
	_check(_buttons(main) == buttons and buttons.map(func(button: Button) -> bool: return button.disabled) == ROOT_DISABLED,
		"Dismissing Settings leaves the main menu actions unchanged")

	await _press_key(KEY_DOWN)
	_check(buttons[4].has_focus(), "Down skips both disabled actions and focuses Credits")
	await _press_key(KEY_ENTER)
	var credits: Control = navigator.current_screen()
	_check(_subscreen_has_focus(credits, main) and credits != settings and navigator.depth() == 2,
		"Enter opens Credits with focus inside the screen")
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == main and navigator.depth() == 1 and buttons[4].has_focus(),
		"Escape dismisses Credits and restores focus to its main menu action")

	await _press_key(KEY_DOWN)
	_check(buttons[5].has_focus(), "Down moves focus from Credits to Exit")
	await _press_key(KEY_ENTER)
	var exit_confirmation: Control = navigator.current_screen()
	_check(_subscreen_has_focus(exit_confirmation, main) and exit_confirmation != credits
		and exit_confirmation != settings and navigator.depth() == 2,
		"Enter opens the Exit confirmation with focus inside the screen")
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == main and navigator.depth() == 1 and buttons[5].has_focus(),
		"Escape cancels Exit and restores focus to its main menu action")

	await _press_key(KEY_UP)
	await _press_key(KEY_UP)
	await _press_key(KEY_ENTER)
	await _press_key(KEY_RIGHT)
	await _press_key(KEY_ESCAPE)
	_check(navigator.depth() == 3, "Changed settings require confirmation")
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == settings, "Back keeps editing the draft")
	await _press_key(KEY_LEFT)
	await _press_key(KEY_ESCAPE)
	_check(navigator.current_screen() == main, "Restoring the original value removes the prompt")
	await _press_key(KEY_UP)
	await _press_key(KEY_ENTER)
	for i in 12:
		await process_frame
		if current_scene != null and current_scene != menu:
			break
	_check(current_scene != null and current_scene.scene_file_path == "res://game/World.tscn",
		"Launch transfers input to World")
	quit(0 if failures == 0 else 1)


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
