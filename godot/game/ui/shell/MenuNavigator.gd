extends Control
## Stack for caller-owned screen Controls. Add screens as hidden direct children.
## The input owner routes back actions here and consumes handled events.

signal screen_changed(screen: Control)

class ScreenEntry:
	var screen: Control
	var initial_focus: WeakRef
	var last_focus: WeakRef

var _stack: Array[ScreenEntry] = []
var _last_back_frame := -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	if not _stack.is_empty():
		_focus_screen(_stack.back())


func push_screen(screen: Control, initial_focus: Control = null) -> bool:
	if not is_instance_valid(screen) or screen.is_queued_for_deletion() or screen.get_parent() != self:
		return false
	for entry in _stack:
		if entry.screen == screen:
			return false
	if not _stack.is_empty():
		var previous: ScreenEntry = _stack.back()
		if is_inside_tree():
			var owner := get_viewport().gui_get_focus_owner()
			if _is_focus_in_screen(previous.screen, owner):
				previous.last_focus = weakref(owner)
		previous.screen.hide()
	var entry := ScreenEntry.new()
	entry.screen = screen
	if is_instance_valid(initial_focus):
		entry.initial_focus = weakref(initial_focus)
	_stack.push_back(entry)
	screen.tree_exiting.connect(_on_screen_exiting.bind(entry), CONNECT_ONE_SHOT)
	_show_screen(entry)
	return true


func pop_screen() -> bool:
	if _stack.size() <= 1:
		return false
	var outgoing: ScreenEntry = _stack.pop_back()
	outgoing.screen.tree_exiting.disconnect(_on_screen_exiting.bind(outgoing))
	outgoing.screen.hide()
	_show_screen(_stack.back())
	return true


## A repeated back in the same frame is also handled, even if the first
## back reached the root. A fresh back at the root belongs to the caller.
func request_back() -> bool:
	var frame := Engine.get_process_frames()
	if frame == _last_back_frame:
		return true
	if _stack.size() <= 1:
		return false
	_last_back_frame = frame
	return pop_screen()


func clear() -> void:
	if _stack.is_empty():
		return
	var outgoing := _stack
	_stack = []
	for entry in outgoing:
		entry.screen.tree_exiting.disconnect(_on_screen_exiting.bind(entry))
		entry.screen.hide()
	screen_changed.emit(null)


func current_screen() -> Control:
	if _stack.is_empty():
		return null
	return _stack.back().screen


func depth() -> int:
	return _stack.size()


func _show_screen(entry: ScreenEntry) -> void:
	entry.screen.show()
	_focus_screen(entry)
	screen_changed.emit(entry.screen)


func _focus_screen(entry: ScreenEntry) -> void:
	if not entry.screen.is_visible_in_tree():
		return
	var target := _get_focus_target(entry.last_focus)
	if not _is_focus_in_screen(entry.screen, target):
		target = _get_focus_target(entry.initial_focus)
	if not _is_focus_in_screen(entry.screen, target):
		target = _first_focusable(entry.screen, entry.screen)
	if target != null:
		target.grab_focus()


func _get_focus_target(reference: WeakRef) -> Control:
	if reference == null:
		return null
	return reference.get_ref() as Control


func _is_focus_in_screen(screen: Control, target: Control) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if not target.is_visible_in_tree() or target.get_viewport() != screen.get_viewport():
		return false
	if target.focus_mode == Control.FOCUS_NONE or (target is BaseButton and target.disabled):
		return false
	return target == screen or screen.is_ancestor_of(target)


func _first_focusable(screen: Control, node: Node) -> Control:
	if node is Control:
		if not node.is_visible_in_tree():
			return null
		if node.focus_mode == Control.FOCUS_ALL and _is_focus_in_screen(screen, node):
			return node
	for child in node.get_children():
		var target := _first_focusable(screen, child)
		if target != null:
			return target
	return null


func _on_screen_exiting(entry: ScreenEntry) -> void:
	var was_current: bool = _stack.back() == entry
	_stack.erase(entry)
	if not was_current or is_queued_for_deletion():
		return
	if _stack.is_empty():
		screen_changed.emit(null)
	else:
		_show_screen(_stack.back())
